//
//  EntryDetailViewModels.swift
//  MyAnimeList
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/5/6.
//

import DataProvider
import Foundation
import Observation
import SwiftUI
import TMDb

typealias EntryDetailInfoLoader =
    @Sendable (AnimeType, Int, Language) async throws -> AnimeEntryDetailDTO
typealias EntryDetailPersistenceSaver = @MainActor () throws -> Void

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
    private let detailInfoLoader: EntryDetailInfoLoader
    private let detailPersistenceSaver: EntryDetailPersistenceSaver

    private(set) var isLoading = false
    private(set) var loadError: String?
    private(set) var heroImage: TMDbImage?
    private(set) var logoImage: TMDbImage?
    private(set) var primaryLinkURL: URL?
    private(set) var displayTitle = ""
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
    /// The request last fetched from the network, which also settles whether a logo exists.
    private var fetchedRequestKey: String?
    /// The request the current generation loads; only a different request starts a new one.
    private var loadingRequestKey: String?
    private var loadGeneration = 0
    private var activeLoadCount = 0

    private static func requestKey(for entry: AnimeEntry, language: Language) -> String {
        "\(entry.tmdbID)-\(language.rawValue)"
    }

    init(
        repository: LibraryRepository,
        infoFetcher: InfoFetcher = .init(),
        detailInfoLoader: EntryDetailInfoLoader? = nil,
        detailPersistenceSaver: EntryDetailPersistenceSaver? = nil
    ) {
        self.repository = repository
        self.infoFetcher = infoFetcher
        self.detailInfoLoader = detailInfoLoader ?? Self.defaultDetailInfoLoader(infoFetcher)
        self.detailPersistenceSaver =
            detailPersistenceSaver
            ?? repository.save
    }

    private static func defaultDetailInfoLoader(_ infoFetcher: InfoFetcher) -> EntryDetailInfoLoader {
        #if DEBUG || LIBRARY_FIXTURES
            // Fixture entries have no TMDb records (docs-ai 026).
            if LibraryFixture.active != nil {
                return { _, tmdbID, language in
                    try LibraryFixture.detail(tmdbID: tmdbID, language: language)
                }
            }
        #endif
        return { entryType, tmdbID, language in
            try await infoFetcher.detailInfo(entryType: entryType, tmdbID: tmdbID, language: language)
        }
    }

    /// Shows what the library already stores for `entry`, synchronously, so a new detail
    /// renders complete on its first frame instead of filling in after `load` starts.
    func prepare(for entry: AnimeEntry, language: Language) {
        let requestKey = Self.requestKey(for: entry, language: language)
        guard preparedRequestKey != requestKey else { return }
        preparedRequestKey = requestKey
        loadedRequestKey = nil
        appliedDetailContent = nil

        displayTitle = entry.displayName
        subtitleText = nil
        metadataLineItems = []
        overviewText = entry.displayOverview ?? String(localized: EntryDetailL10n.noOverviewAvailable)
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

    /// Fetches unless the stored detail is current.
    ///
    /// A header that shows the title logo passes `includesTitleLogo`, so a stored detail
    /// predating logos is fetched once.
    func load(for entry: AnimeEntry, language: Language, includesTitleLogo: Bool = false) async {
        guard !Task.isCancelled else { return }

        let requestKey = Self.requestKey(for: entry, language: language)
        // A no-op when the session already prepared this entry and language.
        prepare(for: entry, language: language)
        let needsLogo = includesTitleLogo && logoImage == nil && fetchedRequestKey != requestKey
        guard loadedRequestKey != requestKey || needsLogo else { return }

        // Only a different request supersedes an in-flight load. SwiftUI can start a second
        // load for the same request from a view it then discards, as when the inspector
        // restores its selection at launch; whichever load finishes uncancelled applies.
        if loadingRequestKey != requestKey {
            loadGeneration += 1
            loadingRequestKey = requestKey
            activeLoadCount = 0
        }
        let generation = loadGeneration
        activeLoadCount += 1
        loadError = nil
        isLoading = true
        defer {
            if loadGeneration == generation {
                activeLoadCount -= 1
                isLoading = activeLoadCount > 0
            }
        }

        do {
            let detailDTO = try await detailInfoLoader(entry.type, entry.tmdbID, language)
            guard loadGeneration == generation, !Task.isCancelled else { return }

            let fetchedContent = LibraryMetadataRefreshDetailComparator.content(of: detailDTO)
            let detail = try replaceAndPersistDetail(
                for: entry,
                with: detailDTO,
                fetchedContent: fetchedContent
            )
            // Skip reapplying, and its refresh animation, only when this display already
            // shows the response. The stored detail can match because another model saved it.
            if loadedRequestKey != requestKey || appliedDetailContent != fetchedContent {
                apply(detail: detail, entry: entry, language: language)
                fetchedDetailRevision += 1
            }
            loadedRequestKey = requestKey
            fetchedRequestKey = requestKey
        } catch {
            guard loadGeneration == generation, !Task.isCancelled, !Self.isCancellation(error) else { return }
            loadError = error.localizedDescription
        }
    }

    private func replaceAndPersistDetail(
        for entry: AnimeEntry,
        with detailDTO: AnimeEntryDetailDTO,
        fetchedContent: LibraryMetadataRefreshDetailComparator.Content
    ) throws -> AnimeEntryDetail {
        // A header can fetch again to look for a missing logo. An unchanged response must
        // not rewrite the SwiftData graph and invalidate every library row's snapshot.
        if let detail = entry.detail,
            LibraryMetadataRefreshDetailComparator.content(of: detail) == fetchedContent
        {
            return detail
        }
        let previousDetailSnapshot = entry.detail?.snapshotDTO()
        let detail = entry.replaceDetail(from: detailDTO)

        do {
            try detailPersistenceSaver()
            return detail
        } catch {
            if let previousDetailSnapshot {
                detail.apply(dto: previousDetailSnapshot)
            } else {
                entry.detail = nil
                detail.modelContext?.delete(detail)
            }
            throw error
        }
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

    private func apply(detail: AnimeEntryDetail, entry: AnimeEntry, language: Language) {
        appliedDetailContent = LibraryMetadataRefreshDetailComparator.content(of: detail)
        displayTitle = detail.title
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
        seasonCards = Self.orderedSeasonSummaries(detail.seasons).map {
            EntryDetailSeasonCard(
                id: $0.id,
                seasonNumber: $0.seasonNumber,
                title: $0.title,
                subtitle: Self.seasonLabelText($0.seasonNumber),
                posterImage: $0.posterImage
            )
        }
        collapseSeriesSeasonsByDefault =
            entry.type == .series
            && EntryDetailSeasonExpansionPolicy.shouldCollapseSeriesSeasonsByDefault(
                episodeCount: detail.episodeCount,
                seasonCount: detail.seasonCount,
                seasonCardCount: seasonCards.count
            )
        episodeCards = detail.orderedEpisodes.map {
            EntryDetailEpisodeCard(
                id: $0.id,
                episodeNumber: $0.episodeNumber,
                title: "\($0.episodeNumber). \($0.title)",
                subtitle: $0.airDate?.formatted(date: .abbreviated, time: .omitted)
                    ?? String(localized: EntryDetailL10n.episode),
                stillImage: $0.stillImage,
                name: $0.title,
                overview: nil,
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

    private(set) var titleText = ""
    private(set) var overviewText = String(localized: EntryDetailL10n.loading)
    private(set) var titleLanguageCode: String?
    private(set) var overviewLanguageCode: String?
    private(set) var stillImage: TMDbImage?
    private(set) var staffRows: [EpisodePreviewStaffRow] = []
    private(set) var guestRows: [EpisodePreviewGuestRow] = []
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

    func load(
        card: EntryDetailEpisodeCard,
        context: EpisodePreviewContext,
        originalLanguage: Language? = nil
    ) async {
        guard !Task.isCancelled else { return }

        let requestKey =
            "\(context.seriesTMDbID)-\(context.seasonNumber)-\(card.episodeNumber)-\(context.language.rawValue)-\(originalLanguage?.rawValue ?? "nil")"
        guard completedRequestKey != requestKey else { return }

        loadGeneration += 1
        let generation = loadGeneration
        completedRequestKey = nil
        titleText = card.name.isEmpty ? card.title : card.name
        overviewText = String(localized: EntryDetailL10n.loading)
        titleLanguageCode = context.language.rawValue
        overviewLanguageCode = context.language.rawValue
        stillImage = card.stillImage
        staffRows = []
        guestRows = []
        isLoading = true

        do {
            let detail = try await fetchEpisodeDetail(context, card.episodeNumber)
            guard loadGeneration == generation else { return }
            guard !Task.isCancelled else {
                isLoading = false
                return
            }

            let localizedTitle = detail.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let localizedOverview = detail.overview?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            var mergedTitle = localizedTitle
            var mergedOverview = localizedOverview
            var mergedTitleLanguage = context.language.rawValue
            var mergedOverviewLanguage = context.language.rawValue
            var originalDetail: TVEpisode?

            if let originalLanguage, originalLanguage != context.language {
                let originalContext = EpisodePreviewContext(
                    seriesTMDbID: context.seriesTMDbID,
                    seasonNumber: context.seasonNumber,
                    language: originalLanguage
                )
                originalDetail = try? await fetchEpisodeDetail(originalContext, card.episodeNumber)
            }

            if let originalDetail {
                let originalTitle =
                    originalDetail.name.trimmingCharacters(in: .whitespacesAndNewlines)
                let originalOverview =
                    originalDetail.overview?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

                let localizedTitleUsable =
                    !localizedTitle.isEmpty
                    && !AiringTimelineContent.isGenericEpisodeTitle(localizedTitle)
                let originalTitleUsable =
                    !originalTitle.isEmpty
                    && !AiringTimelineContent.isGenericEpisodeTitle(originalTitle)
                if !localizedTitleUsable, originalTitleUsable {
                    mergedTitle = originalTitle
                    mergedTitleLanguage = originalLanguage?.rawValue ?? context.language.rawValue
                } else if AiringTimelineContent.isGenericEpisodeTitle(localizedTitle) {
                    // A localized generic label is not content that needs translation.
                    mergedTitleLanguage = context.language.rawValue
                } else if !localizedTitle.isEmpty, localizedTitle != originalTitle {
                    mergedTitleLanguage = context.language.rawValue
                } else {
                    mergedTitleLanguage = originalLanguage?.rawValue ?? context.language.rawValue
                }

                if localizedOverview.isEmpty, !originalOverview.isEmpty {
                    mergedOverview = originalOverview
                    mergedOverviewLanguage = originalLanguage?.rawValue ?? context.language.rawValue
                } else if !localizedOverview.isEmpty, localizedOverview != originalOverview {
                    mergedOverviewLanguage = context.language.rawValue
                } else {
                    mergedOverviewLanguage = originalLanguage?.rawValue ?? context.language.rawValue
                }
            }

            let resolvedTitle = mergedTitle.isEmpty
                ? (card.name.isEmpty ? card.title : card.name)
                : mergedTitle
            let resolvedOverviewText = mergedOverview.isEmpty
                ? String(localized: EntryDetailL10n.noOverviewAvailable)
                : mergedOverview
            let stillSource = detail.stillPath ?? originalDetail?.stillPath
            let resolvedStillImage: TMDbImage?
            if let stillURL = stillSource {
                if stillURL.scheme == nil || stillURL.host == nil {
                    resolvedStillImage =
                        TMDbImage(path: stillURL.path, variant: .episodeStill) ?? card.stillImage
                } else {
                    resolvedStillImage =
                        TMDbImage(fallbackURL: stillURL, variant: .episodeStill) ?? card.stillImage
                }
            } else {
                resolvedStillImage = card.stillImage
            }
            let resolvedStaffRows = Self.makeEpisodePreviewStaffRows(
                from: detail.crew ?? originalDetail?.crew ?? [],
                language: context.language
            )
            let resolvedGuestRows = Self.makeEpisodePreviewGuestRows(
                from: detail.guestStars ?? originalDetail?.guestStars ?? []
            )
            withAnimation(detailLoadAnimation) {
                titleText = resolvedTitle
                overviewText = resolvedOverviewText
                titleLanguageCode = mergedTitleLanguage
                overviewLanguageCode = mergedOverviewLanguage
                stillImage = resolvedStillImage
                staffRows = resolvedStaffRows
                guestRows = resolvedGuestRows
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
                titleText = card.name.isEmpty ? card.title : card.name
                overviewText = String(localized: EntryDetailL10n.noOverviewAvailable)
                titleLanguageCode = context.language.rawValue
                overviewLanguageCode = context.language.rawValue
                stillImage = card.stillImage
                staffRows = []
                guestRows = []
            }
            isLoading = false
        }
    }

    private static func isCancellation(_ error: Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }

    private static func makeEpisodePreviewGuestRows(
        from cast: [CastMember]
    ) -> [EpisodePreviewGuestRow] {
        var seen: Set<Int> = []
        return cast.compactMap { member in
            let name = member.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, seen.insert(member.id).inserted else { return nil }
            let character = member.character.trimmingCharacters(in: .whitespacesAndNewlines)
            return EpisodePreviewGuestRow(
                id: member.id,
                name: name,
                character: character.isEmpty ? nil : character
            )
        }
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
