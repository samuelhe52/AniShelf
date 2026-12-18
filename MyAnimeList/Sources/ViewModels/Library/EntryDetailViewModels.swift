//
//  EntryDetailViewModels.swift
//  MyAnimeList
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/5/6.
//

import DataProvider
import Foundation
import Observation
import SwiftData
import SwiftUI
import TMDb

typealias EntryDetailInfoLoader =
    @Sendable (AnimeType, Int, Language) async throws -> AnimeEntryDetailDTO

@MainActor
@Observable
final class EntryDetailViewModel {
    private static let maxDisplayedStaffCount = 36
    private static let prioritizedStaffRoleBuckets: [[String]] = [
        [
            "Director",
            "Series Director",
            "Co-Director",
            "Assistant Director",
            "Directing",
            "Action Director",
            "Storyboard Artist",
            "Storyboard Assistant",
            "Additional Storyboarding"
        ],
        ["Original Story", "Novel", "Comic Book", "Original Concept"],
        ["Series Composition", "Screenplay", "Writer", "Writing"],
        [
            "Character Designer",
            "Original Series Design",
            "Mechanical Designer",
            "Creature Design",
            "Prop Designer",
            "Settings",
            "Art Designer"
        ],
        [
            "Supervising Animation Director",
            "Animation Director",
            "Lead Animator",
            "Key Animation",
            "Opening/Ending Animation"
        ],
        [
            "Supervising Art Director",
            "Art Direction",
            "Assistant Art Director",
            "Art",
            "Background Designer",
            "Color Designer",
            "Concept Artist",
            "Conceptual Design",
            "Production Design",
            "Graphic Designer",
            "Title Designer",
            "Painter"
        ],
        [
            "Director of Photography",
            "Assistant Director of Photography",
            "Camera",
            "Compositing Lead",
            "Compositing Artist",
            "Compositor",
            "Visual Effects",
            "Special Effects",
            "Effects Supervisor",
            "CGI Director",
            "CGI Supervisor",
            "CG Supervisor",
            "CG Artist",
            "3D Director",
            "3D Supervisor",
            "3D Animator",
            "3D Artist",
            "Modeling"
        ],
        [
            "Sound Director",
            "Music",
            "Original Music Composer",
            "Music Director",
            "Music Producer",
            "Music Supervisor",
            "Theme Song Performance",
            "Songs",
            "Musician",
            "Sound",
            "Sound Effects",
            "Sound Mixer",
            "Sound Recordist",
            "Sound Assistant",
            "Foley",
            "Foley Artist"
        ],
        [
            "Producer",
            "Executive Producer",
            "Supervising Producer",
            "Line Producer",
            "Production Supervisor",
            "Production Manager",
            "Co-Producer",
            "Associate Producer",
            "Co-Executive Producer",
            "Development Producer",
            "Production",
            "Production Assistant",
            "Assistant Production Manager"
        ]
    ]
    private static let prioritizedStaffRoleRanks: [String: Int] = {
        var ranks: [String: Int] = [:]
        for (bucketIndex, roles) in prioritizedStaffRoleBuckets.enumerated() {
            for role in roles where ranks[role] == nil {
                ranks[role] = bucketIndex
            }
        }
        return ranks
    }()
    private static let prioritizedStaffRoleOrdersByBucket: [[String: Int]] =
        prioritizedStaffRoleBuckets.map { roles in
            Dictionary(uniqueKeysWithValues: roles.enumerated().map { ($0.element, $0.offset) })
        }
    private static let unprioritizedStaffBucketIndex = prioritizedStaffRoleBuckets.count

    private struct DisplayedStaffRow {
        var id: Int
        var name: String
        var role: String
        var originalIndex: Int
        var bucketIndex: Int
        var profileImage: TMDbImage?
    }

    private struct IndexedStaffJob {
        var title: String
        var originalIndex: Int
    }

    private let repository: LibraryRepository
    private let infoFetcher: InfoFetcher
    private let detailInfoLoader: @Sendable (AnimeType, Int, Language) async throws -> EntryDetailResponse

    private(set) var isLoading = false
    private(set) var loadError: String?
    private(set) var heroImage: TMDbImage?
    private(set) var logoImage: TMDbImage?
    private(set) var primaryLinkURL: URL?
    private var fallbackTitle = ""
    @ObservationIgnored private weak var seasonEntry: AnimeEntry?
    @ObservationIgnored private var seasonWasManaged = false

    /// All open seasons follow their shared series, even if only a sibling was refreshed.
    var displayTitle: String {
        guard let seasonEntry, !seasonEntry.isDeleted,
            !seasonWasManaged || seasonEntry.modelContext != nil,
            let parent = seasonEntry.parentSeriesEntry, !parent.isDeleted,
            !seasonWasManaged || parent.modelContext != nil
        else { return fallbackTitle }
        return parent.name
    }

    private(set) var subtitleText: String?
    private(set) var metadataLineItems: [String] = []
    private(set) var overviewText = String(localized: EntryDetailL10n.noOverviewAvailable)
    private(set) var genreNames: [String] = []
    private(set) var statCards: [EntryDetailStatCard] = []
    private(set) var productionCompanies: [EntryDetailProductionCompanyCard] = []
    private(set) var characterCards: [EntryDetailPersonCard] = []
    private(set) var staffCards: [EntryDetailPersonCard] = []
    private(set) var seasonCards: [EntryDetailSeasonCard] = []
    private(set) var episodeCards: [EntryDetailEpisodeCard] = []
    private(set) var collapseSeriesSeasonsByDefault = false
    private(set) var characterSectionTitle: LocalizedStringResource =
        EntryDetailL10n.characters

    /// Changes each time a fetched detail replaces the shown one, so the view can animate
    /// refreshes without animating a switch to another entry.
    private(set) var fetchedDetailRevision = 0
    private var loadedRequestKey: String?
    /// The detail metadata the display last applied.
    ///
    /// The shared stored detail is not a
    /// proxy for it: another model can save a newer response for the same entry.
    private var appliedDetailContent: LibraryMetadataRefreshDetailComparator.Content?
    /// The request whose stored values are showing; `loadedRequestKey` is set once they are
    /// also current.
    private var preparedRequestKey: String?
    /// A different request or a manual refresh supersedes the current generation.
    private var loadGeneration = 0
    private var activeLoadCount = 0

    private static func requestKey(for entry: AnimeEntry, language: Language) -> String {
        "\(entry.tmdbID)-\(language.rawValue)"
    }

    init(
        repository: LibraryRepository,
        infoFetcher: InfoFetcher = .init(),
        detailInfoLoader: EntryDetailInfoLoader? = nil
    ) {
        self.repository = repository
        self.infoFetcher = infoFetcher
        if let detailInfoLoader {
            self.detailInfoLoader = { type, id, language in
                EntryDetailResponse(detail: try await detailInfoLoader(type, id, language))
            }
            return
        }
        #if DEBUG || LIBRARY_FIXTURES
            if LibraryFixture.active != nil {
                self.detailInfoLoader = { _, tmdbID, language in
                    EntryDetailResponse(detail: try LibraryFixture.detail(tmdbID: tmdbID, language: language))
                }
                return
            }
        #endif
        self.detailInfoLoader = { entryType, tmdbID, language in
            try await infoFetcher.detailInfo(entryType: entryType, tmdbID: tmdbID, language: language)
        }
    }

    /// Shows what the library already stores for `entry`, synchronously, so a new detail
    /// renders complete on its first frame instead of filling in after `load` starts.
    func prepare(for entry: AnimeEntry, language: Language) {
        let requestKey = Self.requestKey(for: entry, language: language)
        guard preparedRequestKey != requestKey else { return }
        beginLoadGeneration()
        isLoading = false
        preparedRequestKey = requestKey
        loadedRequestKey = nil
        appliedDetailContent = nil

        seasonEntry = entry.isSeason ? entry : nil
        seasonWasManaged = seasonEntry?.modelContext != nil
        // Retain the last readable text until the new language arrives, including on failure.
        fallbackTitle = entry.detail?.title ?? entry.name
        subtitleText = entry.detail?.subtitle
        metadataLineItems = []
        overviewText =
            entry.detail?.overview ?? entry.displayOverview ?? String(localized: EntryDetailL10n.noOverviewAvailable)
        genreNames = []
        statCards = []
        productionCompanies = []
        characterCards = []
        staffCards = []
        seasonCards = []
        episodeCards = []
        collapseSeriesSeasonsByDefault = false
        characterSectionTitle = EntryDetailL10n.characters
        primaryLinkURL = entry.linkToDetails
        heroImage = entry.backdropImage ?? entry.posterImage(.posterFull)
        logoImage = nil
        loadError = nil
        if let detail = entry.detail, detail.language == language.rawValue {
            apply(detail: detail, entry: entry, language: language)
            loadedRequestKey = requestKey
            isLoading = false
        }
    }

    func load(for entry: AnimeEntry, language: Language) async {
        guard !Task.isCancelled else { return }
        let requestKey = Self.requestKey(for: entry, language: language)
        prepare(for: entry, language: language)
        guard loadedRequestKey != requestKey else { return }

        let context = entry.modelContext
        let id = entry.id
        let identity = entry.libraryIdentity
        let parentID = entry.parentSeriesEntry?.id
        let generation = loadGeneration
        let started = ContinuousClock.now
        activeLoadCount += 1
        loadError = nil
        isLoading = true
        defer {
            if loadGeneration == generation {
                activeLoadCount -= 1
                isLoading = activeLoadCount > 0
            }
        }

        func isCurrentTarget() -> Bool {
            loadGeneration == generation && !Task.isCancelled && entry.modelContext === context
                && !entry.isDeleted && entry.id == id && entry.libraryIdentity == identity
                && entry.parentSeriesEntry?.id == parentID
        }

        do {
            let response = try await detailInfoLoader(entry.type, entry.tmdbID, language)
            guard isCurrentTarget(), response.detail.language == language.rawValue
            else { return }

            let detail: AnimeEntryDetail
            if let context {
                let writer = LibraryMetadataRefreshWriter(modelContainer: context.container)
                detail = try writer.applyDetailLoad(
                    to: entry, response: response, language: language, save: repository.saveLoadedDetail
                )
                repository.recordMetadataWrite(id, at: started)
                if let parentID { repository.recordMetadataWrite(parentID, at: started) }
            } else {
                // Detached preview entries have no store to write to.
                detail = entry.replaceDetail(from: response.detail)
            }
            let fetchedContent = LibraryMetadataRefreshDetailComparator.content(of: detail)
            // Skip reapplying, and its refresh animation, only when this display already
            // shows the response. The stored detail can match because another model saved it.
            if loadedRequestKey != requestKey || appliedDetailContent != fetchedContent {
                apply(detail: detail, entry: entry, language: language)
                fetchedDetailRevision += 1
            }
            loadedRequestKey = requestKey
        } catch EntryMetadataRefreshError.targetChanged {
            return
        } catch {
            guard isCurrentTarget(), !Self.isCancellation(error) else { return }
            loadError = error.localizedDescription
        }
    }

    private func beginLoadGeneration() {
        loadGeneration += 1
        activeLoadCount = 0
    }

    func applyManualRefresh(_ detail: AnimeEntryDetail, for entry: AnimeEntry, language: Language) {
        let requestKey = Self.requestKey(for: entry, language: language)
        // A late load may still be suspended, even after its task was cancelled.
        beginLoadGeneration()
        isLoading = false
        loadError = nil
        preparedRequestKey = requestKey
        loadedRequestKey = requestKey
        apply(detail: detail, entry: entry, language: language, isManualRefresh: true)
        fetchedDetailRevision += 1
    }

    func refreshDisplayedDetail(for entry: AnimeEntry, language: Language) {
        guard let detail = entry.detail, detail.language == language.rawValue else { return }
        apply(detail: detail, entry: entry, language: language)
    }

    func hasSiblingSeasonEntry(for entry: AnimeEntry) -> Bool {
        guard case .season(_, let parentSeriesID) = entry.type else { return false }

        do {
            let visibleSiblingExists = try repository.visibleLibraryEntries().contains { candidate in
                guard candidate.id != entry.id else { return false }
                guard case .season(_, let candidateParentSeriesID) = candidate.type else {
                    return false
                }
                return candidateParentSeriesID == parentSeriesID
            }

            if visibleSiblingExists {
                return true
            }
        } catch {
            libraryStoreLogger.warning(
                "Failed to check sibling season entries for \(entry.tmdbID, privacy: .public): \(error.localizedDescription)"
            )
        }

        return entry.parentSeriesEntry?.childSeasonEntries.contains(where: { $0.id != entry.id })
            ?? false
    }

    func seasonNumberOptions(for entry: AnimeEntry, language: Language) async throws -> [Int] {
        let series = try await infoFetcher.tvSeries(
            entry.tmdbID,
            language: language
        )
        return series.seasons?.map(\.seasonNumber).sorted() ?? []
    }

    func convertSeasonToSeries(
        _ entry: AnimeEntry,
        language: Language,
        posterLanguage: PosterLanguagePreference
    ) async throws {
        let converter = LibraryEntryConverter(repository: repository)
        try await converter.convertSeasonToSeries(
            entry,
            language: language,
            posterLanguage: posterLanguage,
            fetcher: infoFetcher
        )
    }

    func convertSeriesToSeason(
        _ entry: AnimeEntry,
        seasonNumber: Int,
        language: Language,
        posterLanguage: PosterLanguagePreference
    ) async throws {
        let converter = LibraryEntryConverter(repository: repository)
        try await converter.convertSeriesToSeason(
            entry,
            seasonNumber: seasonNumber,
            language: language,
            posterLanguage: posterLanguage,
            fetcher: infoFetcher
        )
    }

    private func apply(
        detail: AnimeEntryDetail, entry: AnimeEntry, language: Language, isManualRefresh: Bool = false
    ) {
        appliedDetailContent = LibraryMetadataRefreshDetailComparator.content(of: detail)
        fallbackTitle = detail.title
        subtitleText = detail.subtitle
        overviewText =
            detail.overview ?? entry.displayOverview
            ?? String(localized: EntryDetailL10n.noOverviewAvailable)
        genreNames = Self.localizedGenreNames(detail.genreIDs, language: language)
        heroImage = entry.backdropImage ?? entry.posterImage(.posterFull)
        logoImage = detail.logoImage
        primaryLinkURL = detail.primaryLinkURL ?? entry.linkToDetails
        characterSectionTitle = EntryDetailL10n.characters
        productionCompanies = detail.orderedProductionCompanies.map {
            EntryDetailProductionCompanyCard(
                id: $0.id,
                name: $0.name,
                logoImage: $0.logoImage
            )
        }
        let primaryProductionCompany = productionCompanies.first

        metadataLineItems =
            switch entry.type {
            case .movie:
                [
                    detail.airDate?.formatted(date: .abbreviated, time: .omitted),
                    detail.runtimeMinutes.map(Self.minutesText),
                    detail.status.map { Self.localizedStatus($0, language: language) }
                ].compactMap(\.self)
            case .series:
                [
                    detail.airDate?.formatted(date: .abbreviated, time: .omitted),
                    detail.status.map { Self.localizedStatus($0, language: language) },
                    detail.seasonCount.map(Self.seasonCountText)
                ].compactMap(\.self)
            case .season:
                [
                    detail.airDate?.formatted(date: .abbreviated, time: .omitted),
                    detail.episodeCount.map(Self.episodeCountText),
                    detail.status.map { Self.localizedStatus($0, language: language) }
                ].compactMap(\.self)
            }

        statCards = [
            detail.voteAverage.map {
                EntryDetailStatCard(
                    kind: .tmdbScore,
                    title: EntryDetailL10n.tmdbScore,
                    value: String(format: "%.1f", $0)
                )
            },
            entry.type == .movie
                ? nil
                : detail.episodeCount.map {
                    EntryDetailStatCard(
                        kind: .episodes,
                        title: EntryDetailL10n.episodes,
                        value: "\($0)"
                    )
                },
            detail.runtimeMinutes.map {
                EntryDetailStatCard(
                    kind: .runtime,
                    title: entry.type == .movie
                        ? EntryDetailL10n.runtime : EntryDetailL10n.averageRuntime,
                    value: Self.minutesText($0)
                )
            },
            primaryProductionCompany.map {
                EntryDetailStatCard(
                    kind: .production,
                    title: EntryDetailL10n.production,
                    value: $0.name
                )
            }
        ].compactMap(\.self)

        characterCards = detail.orderedCharacters.map {
            EntryDetailPersonCard(
                id: $0.id,
                primaryText: $0.characterName,
                secondaryText: $0.actorName,
                profileImage: $0.profileImage
            )
        }
        staffCards = Self.displayedStaffCards(from: detail.orderedStaff, language: language)
        // Only an explicit refresh invalidates expanded lists. In particular, an automatic
        // count correction must not start a second round of episode requests.
        let previousSeasons = Dictionary(uniqueKeysWithValues: seasonCards.lazy.map { ($0.id, $0) })
        seasonCards = Self.orderedSeasonSummaries(detail.seasons).map {
            var card = EntryDetailSeasonCard(
                id: $0.id,
                seasonNumber: $0.seasonNumber,
                title: $0.title,
                subtitle: Self.seasonLabelText($0.seasonNumber),
                posterImage: $0.posterImage,
                episodeCount: $0.episodeCount
            )
            if let previous = previousSeasons[card.id] {
                card.episodeListRevision = previous.episodeListRevision
                if isManualRefresh && card != previous { card.episodeListRevision += 1 }
            }
            return card
        }
        // The default participates in each disclosure's view identity. Keep the user's
        // expansion state when a refreshed total crosses the large-series threshold.
        if previousSeasons.isEmpty {
            collapseSeriesSeasonsByDefault =
                entry.type == .series
                && EntryDetailSeasonExpansionPolicy.shouldCollapseSeriesSeasonsByDefault(
                    episodeCount: detail.episodeCount,
                    seasonCount: detail.seasonCount,
                    seasonCardCount: seasonCards.count
                )
        }
        episodeCards = detail.orderedEpisodes.map {
            EntryDetailEpisodeCard(
                id: $0.id,
                episodeNumber: $0.episodeNumber,
                title: "\($0.episodeNumber). \($0.title)",
                subtitle: $0.airDate?.formatted(date: .abbreviated, time: .omitted)
                    ?? String(localized: EntryDetailL10n.episode),
                stillImage: $0.stillImage,
                name: $0.title,
                airDate: $0.airDate
            )
        }
    }

    private static func isCancellation(_ error: Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }

    private static func displayedStaffCards(
        from staff: [AnimeEntryStaff],
        language: Language
    ) -> [EntryDetailPersonCard] {
        displayedStaffRows(from: staff)
            .sorted { lhs, rhs in
                if lhs.bucketIndex == rhs.bucketIndex {
                    return lhs.originalIndex < rhs.originalIndex
                }
                return lhs.bucketIndex < rhs.bucketIndex
            }
            .prefix(maxDisplayedStaffCount)
            .map {
                EntryDetailPersonCard(
                    id: $0.id,
                    primaryText: $0.name,
                    secondaryText: localizedStaffRole($0.role, language: language),
                    profileImage: $0.profileImage
                )
            }
    }

    private static func displayedStaffRows(from staff: [AnimeEntryStaff]) -> [DisplayedStaffRow] {
        staff.enumerated().flatMap { index, staffMember in
            displayedStaffRows(for: staffMember, originalIndex: index)
        }
    }

    private static func displayedStaffRows(
        for staffMember: AnimeEntryStaff,
        originalIndex: Int
    ) -> [DisplayedStaffRow] {
        let bucketedRows = bucketedDisplayedStaffRows(
            for: staffMember,
            originalIndex: originalIndex
        )
        guard bucketedRows.isEmpty else { return bucketedRows }

        return [
            DisplayedStaffRow(
                id: staffMember.id,
                name: staffMember.name,
                role:
                    normalizedNonEmpty(staffMember.role)
                    ?? normalizedNonEmpty(staffMember.department)
                    ?? "Staff",
                originalIndex: originalIndex,
                bucketIndex: staffPriority(
                    role: staffMember.role,
                    department: staffMember.department
                ),
                profileImage: staffMember.profileImage
            )
        ]
    }

    private static func bucketedDisplayedStaffRows(
        for staffMember: AnimeEntryStaff,
        originalIndex: Int
    ) -> [DisplayedStaffRow] {
        let jobs = staffMember.orderedJobs.enumerated().compactMap { offset, job -> IndexedStaffJob? in
            guard let title = normalizedNonEmpty(job.job) else { return nil }
            return IndexedStaffJob(title: title, originalIndex: offset)
        }
        guard !jobs.isEmpty else { return [] }

        var jobsByBucket: [Int: [IndexedStaffJob]] = [:]
        for job in jobs {
            jobsByBucket[staffBucketIndex(for: job.title), default: []].append(job)
        }

        return jobsByBucket.keys.sorted().map { bucketIndex in
            DisplayedStaffRow(
                id: staffDisplayIdentifier(personID: staffMember.id, bucketIndex: bucketIndex),
                name: staffMember.name,
                role: bucketDisplayRole(
                    jobsByBucket[bucketIndex] ?? [],
                    bucketIndex: bucketIndex,
                    department: staffMember.department
                ),
                originalIndex: originalIndex,
                bucketIndex: bucketIndex,
                profileImage: staffMember.profileImage
            )
        }
    }

    private static func staffPriority(role: String, department: String?) -> Int {
        staffRoleComponents(role: role, department: department)
            .map(staffBucketIndex(for:))
            .min()
            ?? unprioritizedStaffBucketIndex
    }

    private static func staffBucketIndex(for roleComponent: String) -> Int {
        prioritizedStaffRoleRanks[roleComponent] ?? unprioritizedStaffBucketIndex
    }

    private static func bucketDisplayRole(
        _ jobs: [IndexedStaffJob],
        bucketIndex: Int,
        department: String?
    ) -> String {
        let orderedTitles = jobs.sorted { lhs, rhs in
            let lhsPriority = staffRolePriority(for: lhs.title, in: bucketIndex)
            let rhsPriority = staffRolePriority(for: rhs.title, in: bucketIndex)
            if lhsPriority == rhsPriority {
                return lhs.originalIndex < rhs.originalIndex
            }
            return lhsPriority < rhsPriority
        }.prefix(2).map(\.title)

        return
            normalizedNonEmpty(orderedTitles.joined(separator: " / "))
            ?? normalizedNonEmpty(department)
            ?? "Staff"
    }

    private static func staffDisplayIdentifier(personID: Int, bucketIndex: Int) -> Int {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in "\(personID)-\(bucketIndex)".utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return Int(truncatingIfNeeded: hash)
    }

    private static func staffRolePriority(for roleComponent: String, in bucketIndex: Int) -> Int {
        guard bucketIndex < prioritizedStaffRoleOrdersByBucket.count else { return .max }
        return prioritizedStaffRoleOrdersByBucket[bucketIndex][roleComponent] ?? .max
    }

    private static func normalizedNonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty
        else {
            return nil
        }
        return trimmed
    }

    private static func staffRoleComponents(role: String, department: String?) -> [String] {
        var components =
            role
            .components(separatedBy: " / ")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if let department {
            let normalizedDepartment = department.trimmingCharacters(in: .whitespacesAndNewlines)
            if !normalizedDepartment.isEmpty && !components.contains(normalizedDepartment) {
                components.append(normalizedDepartment)
            }
        }

        return components
    }
}

@MainActor
@Observable
final class EpisodePreviewViewModel {
    private static let prioritizedEpisodeStaffRoles = [
        "Director",
        "Writer",
        "Storyboard Artist",
        "Animation Director",
        "Supervising Animation Director"
    ]
    private let detailLoadAnimation: Animation = .easeInOut(duration: 0.3)
    private let fetchEpisodeDetail: @Sendable (EpisodePreviewContext, Int) async throws -> TVEpisode

    private(set) var overviewText = String(localized: EntryDetailL10n.loading)
    private(set) var staffRows: [EpisodePreviewStaffRow] = []
    private(set) var isLoading = false

    private var completedRequestKey: String?
    private var loadGeneration = 0

    init(
        fetchEpisodeDetail: @escaping @Sendable (EpisodePreviewContext, Int) async throws -> TVEpisode = {
            context,
            episodeNumber in
            try await InfoFetcher().episodePreviewInfo(
                parentSeriesID: context.seriesTMDbID,
                seasonNumber: context.seasonNumber,
                episodeNumber: episodeNumber,
                language: context.language
            )
        }
    ) {
        self.fetchEpisodeDetail = fetchEpisodeDetail
    }

    func load(card: EntryDetailEpisodeCard, context: EpisodePreviewContext) async {
        guard !Task.isCancelled else { return }

        let requestKey =
            "\(context.seriesTMDbID)-\(context.seasonNumber)-\(card.episodeNumber)-\(context.language.rawValue)"
        guard completedRequestKey != requestKey else { return }

        loadGeneration += 1
        let generation = loadGeneration
        completedRequestKey = nil
        overviewText = String(localized: EntryDetailL10n.loading)
        staffRows = []
        isLoading = true

        do {
            let detail = try await fetchEpisodeDetail(context, card.episodeNumber)
            guard loadGeneration == generation else { return }
            guard !Task.isCancelled else {
                isLoading = false
                return
            }

            let resolvedOverviewText =
                detail.overview?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                ? detail.overview!
                : String(localized: EntryDetailL10n.noOverviewAvailable)
            let resolvedStaffRows = Self.makeEpisodePreviewStaffRows(
                from: detail.crew ?? [],
                language: context.language
            )
            withAnimation(detailLoadAnimation) {
                overviewText = resolvedOverviewText
                staffRows = resolvedStaffRows
            }
            completedRequestKey = requestKey
            isLoading = false
        } catch {
            guard loadGeneration == generation else { return }
            if Task.isCancelled || Self.isCancellation(error) {
                isLoading = false
                return
            }
            withAnimation(detailLoadAnimation) {
                overviewText = String(localized: EntryDetailL10n.noOverviewAvailable)
                staffRows = []
            }
            isLoading = false
        }
    }

    private static func isCancellation(_ error: Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }

    private static func makeEpisodePreviewStaffRows(
        from crew: [CrewMember],
        language: Language
    ) -> [EpisodePreviewStaffRow] {
        prioritizedEpisodeStaffRoles.compactMap { role in
            let members = crew.filter { $0.job == role }
            guard !members.isEmpty else { return nil }

            let names = uniqueOrderedCrewNames(from: members)
            guard !names.isEmpty else { return nil }

            return EpisodePreviewStaffRow(
                role: EntryDetailViewModel.localizedStaffRole(role, language: language),
                names: collapsedCrewNames(names)
            )
        }
    }

    private static func uniqueOrderedCrewNames(from crew: [CrewMember]) -> [String] {
        var seenIdentifiers: Set<String> = []
        var names: [String] = []

        for member in crew {
            let identifier = "\(member.id)-\(member.name)"
            guard seenIdentifiers.insert(identifier).inserted else { continue }
            names.append(member.name)
        }

        return names
    }

    private static func collapsedCrewNames(_ names: [String]) -> String {
        guard names.count > 3 else {
            return names.joined(separator: ", ")
        }

        return "\(names[0]), \(names[1]), \(names[2]) +\(names.count - 3)"
    }
}
