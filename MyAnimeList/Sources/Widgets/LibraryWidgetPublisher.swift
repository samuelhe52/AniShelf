//
//  LibraryWidgetPublisher.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

#if os(iOS)
    import DataProvider
    import OSLog
    import SwiftData
    import WidgetKit

    /// Projects committed library data without passing models or their context between actors.
    actor WidgetLibraryReader {
        struct Input: Equatable, Sendable {
            let revision: WidgetPublisher.LibraryRevision
            let categories: [LibraryCategory]
            let tracksProgress: Bool
            let installed: Set<WidgetSnapshotKind>
            let timeZone: TimeZone

            @MainActor init(library: LibraryStore, installed: Set<WidgetSnapshotKind>) {
                revision = .init(store: ObjectIdentifier(library), number: library.widgetDataRevision)
                categories = library.categories
                tracksProgress = library.tracksEpisodeProgress
                self.installed = installed
                timeZone = .current
            }
        }

        struct Output: Sendable {
            let watching: ContinueWatchingSnapshot
            let sources: Set<TMDbImage>
            let shelf: ShelfWidgetProjection
        }

        private var cached: (Input, Output)?

        func read(_ input: Input, from container: ModelContainer) throws -> Output {
            try Task.checkCancellation()
            if let cached, cached.0 == input { return cached.1 }
            cached = nil
            let context = ModelContext(container)
            context.autosaveEnabled = false
            let entries = try LibraryRepository.visibleLibraryEntries(in: context)
            let visible = Dictionary(grouping: entries, by: \.libraryIdentity).values.compactMap {
                AnimeEntryDuplicateResolver.preferredEntry(from: $0)
            }
            try Task.checkCancellation()
            let (watching, sources) = LibraryWidgetPublisher.continueWatching(
                from: visible, tracksProgress: input.tracksProgress,
                includesArtwork: input.installed.contains(.continueWatching)
            )
            let shelf = ShelfWidgetProjection(
                entries: visible, categories: input.categories, releaseTimeZone: input.timeZone,
                includesDetails: input.installed.contains(.fromYourShelf)
            )
            let result = Output(watching: watching, sources: sources, shelf: shelf)
            if !input.installed.isEmpty { cached = (input, result) }
            return result
        }
    }

    @MainActor
    final class LibraryWidgetPublisher {
        static let shared = LibraryWidgetPublisher()

        enum Activity {
            case unavailable
            case inactive
            case active
        }

        private let logger = Logger(subsystem: .bundleIdentifier, category: "WidgetSnapshot")
        private let publisher: WidgetPublisher
        private let snapshotFiles: () -> WidgetSnapshotFiles?
        private let currentInstallations: () async throws -> WidgetInstallations
        private weak var library: LibraryStore?
        private let reader = WidgetLibraryReader()
        private var task: Task<Void, Never>?
        private var isForeground = false

        init(
            publisher: WidgetPublisher = .shared,
            snapshotFiles: @escaping () -> WidgetSnapshotFiles? = { WidgetSnapshotFiles.shared },
            currentInstallations: @escaping () async throws -> WidgetInstallations = {
                try await WidgetInstallations(WidgetCenter.shared.currentConfigurations())
            }
        ) {
            self.publisher = publisher
            self.snapshotFiles = snapshotFiles
            self.currentInstallations = currentInstallations
        }

        func setActivity(_ activity: Activity, library: LibraryStore) {
            switch activity {
            case .unavailable:
                guard self.library === library else { return }
                isForeground = false
                task?.cancel()
                self.library = nil
            case .inactive:
                isForeground = false
            case .active:
                isForeground = true
                self.library = library
                schedulePublish(library: library, debounce: false)
            }
        }

        func libraryDidChange(_ library: LibraryStore) {
            guard isForeground, self.library === library else { return }
            schedulePublish(library: library, debounce: true)
        }

        func publishAfterSync(_ library: LibraryStore, allowsForeground: Bool = false) async {
            guard !Task.isCancelled, allowsForeground || !isForeground, !library.dataProvider.inMemory else { return }
            await publish(library: library, preparesArtwork: false, onlyIfUnpublished: true)
        }

        private func schedulePublish(library: LibraryStore, debounce: Bool) {
            task?.cancel()
            task = Task(priority: .utility) { [weak library] in
                if debounce { try? await Task.sleep(for: .milliseconds(400)) }
                guard !Task.isCancelled, let library else { return }
                await publish(library: library, preparesArtwork: true)
            }
        }

        private func publish(
            library: LibraryStore, preparesArtwork: Bool, onlyIfUnpublished: Bool = false
        ) async {
            guard let installations = try? await currentInstallations(), !Task.isCancelled else {
                return
            }
            let libraryKinds = Set(installations.kinds.map(\.snapshotKind)).intersection([
                .continueWatching, .fromYourShelf
            ])
            let files = snapshotFiles()
            await publisher.updateInstallations(installations, files: files)
            guard !Task.isCancelled, let files else { return }

            let container = library.dataProvider.sharedModelContainer
            let input = WidgetLibraryReader.Input(library: library, installed: libraryKinds)
            // Keep a small first-install snapshot. Without readers there is no artwork to retry.
            let dataOnly = onlyIfUnpublished || libraryKinds.isEmpty
            if dataOnly {
                guard await publisher.hasUnpublishedLibraryRevision(input.revision, files: files), !Task.isCancelled
                else { return }
            }
            do {
                let projection = try await reader.read(input, from: container)
                guard !Task.isCancelled, input == WidgetLibraryReader.Input(library: library, installed: libraryKinds)
                else { return }
                let canPrepareArtwork = preparesArtwork && isForeground
                await publisher.publish(
                    .init(continueWatching: projection.watching), sources: canPrepareArtwork ? projection.sources : [],
                    files: files,
                    library: .init(
                        revision: input.revision, shelf: projection.shelf, preparesArtwork: canPrepareArtwork,
                        onlyIfUnpublished: dataOnly
                    )
                )
            } catch is CancellationError {
                return
            } catch {
                logger.error("Could not read library for widgets: \(error, privacy: .public)")
            }
        }

        nonisolated static func continueWatching(
            from entries: [AnimeEntry], tracksProgress: Bool, includesArtwork: Bool = true
        ) -> (ContinueWatchingSnapshot, Set<TMDbImage>) {
            let watching = entries.filter { $0.watchStatus == .watching }.sorted {
                let left = $0.trackingUpdatedAt ?? .distantPast
                let right = $1.trackingUpdatedAt ?? .distantPast
                if left != right { return left > right }
                if $0.dateSaved != $1.dateSaved { return $0.dateSaved > $1.dateSaved }
                return $0.libraryIdentity.rawID < $1.libraryIdentity.rawID
            }
            var sources: Set<TMDbImage> = []
            let rows = watching.prefix(6).enumerated().map { index, entry in
                let source = includesArtwork ? entry.posterImage(.posterThumbnail) : nil
                let backdrop = includesArtwork && index == 0 ? entry.backdropImage : nil
                if let source { sources.insert(source) }
                if let backdrop { sources.insert(backdrop) }
                return ContinueWatchingSnapshot.Row(
                    id: entry.libraryIdentity.rawID,
                    title: entry.displayName,
                    seasonNumber: entry.seasonNumber,
                    progress: tracksProgress ? progress(for: entry) : nil,
                    thumbnail: source.map { WidgetPosterSize.thumbnail.filename(for: $0.url) },
                    poster: index == 0 ? source.map { WidgetPosterSize.poster.filename(for: $0.url) } : nil,
                    backdrop: backdrop.map { WidgetPosterSize.backdrop.filename(for: $0.url) }
                )
            }
            return (ContinueWatchingSnapshot(rows: rows), sources)
        }

        private nonisolated static func currentProgress(for entry: AnimeEntry) -> AnimeEntryEpisodeProgressSummary? {
            entry.latestEpisodeProgressSummary
                ?? entry.episodeProgressSeasonOptions.first.map { entry.episodeProgressSummary(forSeason: $0) }
        }

        private nonisolated static func progress(for entry: AnimeEntry) -> ContinueWatchingSnapshot.Progress? {
            guard let latest = currentProgress(for: entry) else { return nil }
            return .init(
                seasonNumber: entry.seasonNumber == nil ? latest.seasonNumber : nil,
                watched: latest.watchedThroughEpisode,
                total: latest.episodeCount,
                unwatchedAirDays: unwatchedAirDays(for: entry, progress: latest)
            )
        }

        private nonisolated static func unwatchedAirDays(
            for entry: AnimeEntry, progress: AnimeEntryEpisodeProgressSummary
        )
            -> [DateComponents]?
        {
            guard let total = progress.episodeCount, progress.watchedThroughEpisode < total else { return nil }
            let season: AnimeEntry
            if case .season = entry.type {
                season = entry
            } else {
                guard let child = entry.childSeasonEntries.first(where: { $0.seasonNumber == progress.seasonNumber })
                else { return nil }
                season = child
            }
            let dates =
                season.detail?.episodes.compactMap { episode -> (Int, Date)? in
                    guard episode.episodeNumber > progress.watchedThroughEpisode, episode.episodeNumber <= total,
                        let date = episode.airDate
                    else { return nil }
                    return (episode.episodeNumber, date)
                } ?? []
            // Only publish air days when every unwatched episode has one unambiguous date.
            guard Set(dates.map(\.0)).count == total - progress.watchedThroughEpisode,
                dates.count == total - progress.watchedThroughEpisode
            else { return nil }
            let calendar = ContinueWatchingSnapshot.calendar
            return dates.sorted { $0.0 < $1.0 }.map { calendar.dateComponents([.year, .month, .day], from: $0.1) }
        }
    }

    struct ShelfWidgetProjection: Sendable {
        private struct Candidate: Sendable {
            let pick: FromYourShelfSnapshot.Pick
            let posterPath: String?
            let backdropPath: String?
        }

        private let categories: [FromYourShelfSnapshot.Category]
        private let candidates: [Candidate]

        init(
            entries: [AnimeEntry], categories: [LibraryCategory],
            releaseTimeZone: TimeZone = .autoupdatingCurrent,
            appLocalization: String = Bundle.main.preferredLocalizations.first ?? "en",
            includesDetails: Bool = true
        ) {
            let categoryIDs = Set(categories.map(\.id))
            let languageCode = Locale.Language(identifier: appLocalization).languageCode?.identifier
            let translationKey = languageCode.flatMap(Language.init(rawValue:))?.rawValueWithRegion ?? appLocalization
            // TMDb decodes date-only metadata at Gregorian midnight in the current time zone.
            var releaseCalendar = Calendar(identifier: .gregorian)
            releaseCalendar.timeZone = releaseTimeZone
            self.categories = categories.map { .init(id: $0.id, name: $0.name) }
            // The extension shuffles indices. Keep the input stable across fetches and saves.
            candidates = entries.map { entry in
                let id = entry.libraryIdentity.rawID
                let memorable = entry.favorite || entry.entryScore?.value == 5
                let pick = FromYourShelfSnapshot.Pick(
                    id: id, title: entry.displayName, seasonNumber: entry.seasonNumber,
                    status: Self.shelfStatus(entry.watchStatus),
                    favorite: entry.favorite, categoryIDs: categoryIDs.intersection(entry.categoryIDs).sorted(),
                    releaseYear: entry.onAirDate.map { releaseCalendar.component(.year, from: $0) },
                    synopsis: includesDetails
                        ? Self.synopsis(from: entry.overviewTranslations[translationKey])
                            ?? Self.synopsis(from: entry.overview) : nil,
                    isMovie: entry.type == .movie,
                    dateStarted: memorable ? entry.dateStarted : nil,
                    dateFinished: memorable ? entry.dateFinished : nil
                )
                return Candidate(
                    pick: pick, posterPath: includesDetails ? entry.selectedPosterPath : nil,
                    backdropPath: includesDetails ? entry.backdropPath : nil)
            }.sorted { $0.pick.id < $1.pick.id }
        }

        private static func synopsis(from overview: String?) -> String? {
            guard let text = overview?.split(whereSeparator: \.isWhitespace).joined(separator: " "), !text.isEmpty
            else { return nil }
            let limit = 400
            let prefix = text.prefix(limit)
            guard prefix.endIndex < text.endIndex else { return text }
            return prefix.dropLast().trimmingCharacters(in: .whitespaces) + "…"
        }

        func snapshot(
            filters: Set<ShelfWidgetFilter>, rotationStart: Date, preparesArtwork: Bool
        ) -> (FromYourShelfSnapshot, Set<TMDbImage>) {
            var sources: Set<TMDbImage> = []
            let all = filters.contains(.all)
            let picks = candidates.map { item in
                var pick = item.pick
                // Keep metadata for immediate filter edits, but only export art for installed selections.
                guard all || filters.contains(where: { $0.includes(pick) }) else { return pick }
                if let source = TMDbImage(path: item.backdropPath, variant: .backdrop) {
                    if preparesArtwork { sources.insert(source) }
                    pick.backdrop = WidgetPosterSize.backdrop.filename(for: source.url)
                }
                if let source = TMDbImage(path: item.posterPath, variant: .posterThumbnail) {
                    if preparesArtwork { sources.insert(source) }
                    pick.poster = WidgetPosterSize.poster.filename(for: source.url)
                }
                return pick
            }
            return (FromYourShelfSnapshot(categories: categories, picks: picks, rotationStart: rotationStart), sources)
        }

        private static func shelfStatus(_ status: AnimeEntry.WatchStatus) -> ShelfWidgetStatus {
            switch status {
            case .planToWatch: .planToWatch
            case .watching: .watching
            case .watched: .watched
            case .dropped: .dropped
            }
        }
    }
#endif
