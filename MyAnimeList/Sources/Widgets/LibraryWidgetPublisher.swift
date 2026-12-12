//
//  LibraryWidgetPublisher.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

#if os(iOS)
    import CryptoKit
    import DataProvider
    import OSLog
    import SwiftData
    import WidgetKit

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
        private var installedKinds = Set<WidgetSnapshotKind>()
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
                installedKinds = []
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
            guard isForeground, self.library === library, !installedKinds.isEmpty else { return }
            schedulePublish(library: library, debounce: true)
        }

        func progressTrackingDidChange(_ library: LibraryStore) {
            guard installedKinds.contains(.continueWatching) else { return }
            libraryDidChange(library)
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
            let libraryKinds = installations.kinds.intersection([.continueWatching, .fromYourShelf])
            installedKinds = libraryKinds
            let files = snapshotFiles()
            await publisher.updateInstallations(installations, files: files)
            guard !Task.isCancelled, !libraryKinds.isEmpty, let files else { return }

            let storeID = ObjectIdentifier(library)
            if onlyIfUnpublished {
                // A cancelled sync may have committed the import in an earlier pass.
                let revision = WidgetPublisher.LibraryRevision(store: storeID, number: library.widgetDataRevision)
                guard await publisher.hasUnpublishedLibraryRevision(revision), !Task.isCancelled else { return }
            }
            let revision = WidgetPublisher.LibraryRevision(store: storeID, number: library.widgetDataRevision)
            do {
                // A background context can save changes to an already-registered entry or child.
                // Project from committed state, including changes to progress made by sync.
                let context = ModelContext(library.dataProvider.sharedModelContainer)
                context.autosaveEnabled = false
                let entries = try library.repository.visibleLibraryEntries(in: context)
                let visible = Dictionary(grouping: entries, by: \.libraryIdentity).values.compactMap {
                    AnimeEntryDuplicateResolver.preferredEntry(from: $0)
                }

                var snapshots = WidgetSnapshots()
                var artwork = Set<TMDbImage>()
                // A queued foreground save can reach this point after the scene resigned.
                let canPrepareArtwork = preparesArtwork && isForeground
                if libraryKinds.contains(.continueWatching) {
                    let (snapshot, sources) = Self.continueWatching(
                        from: visible, tracksProgress: library.tracksEpisodeProgress
                    )
                    snapshots.continueWatching = snapshot
                    if canPrepareArtwork { artwork.formUnion(sources) }
                }
                let shelf: ShelfWidgetProjection? =
                    if libraryKinds.contains(.fromYourShelf) {
                        ShelfWidgetProjection(entries: visible, categories: library.categories)
                    } else {
                        nil
                    }
                await publisher.publish(
                    snapshots, sources: artwork, files: files,
                    library: .init(
                        revision: revision, shelf: shelf, preparesArtwork: canPrepareArtwork,
                        onlyIfUnpublished: onlyIfUnpublished
                    )
                )
            } catch {
                logger.error("Could not read library for widgets: \(error, privacy: .public)")
            }
        }

        static func continueWatching(
            from entries: [AnimeEntry], tracksProgress: Bool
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
                let source = entry.posterImage(.posterThumbnail)
                let backdrop = index == 0 ? entry.backdropImage : nil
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

        private static func currentProgress(for entry: AnimeEntry) -> AnimeEntryEpisodeProgressSummary? {
            entry.latestEpisodeProgressSummary
                ?? entry.episodeProgressSeasonOptions.first.map { entry.episodeProgressSummary(forSeason: $0) }
        }

        private static func progress(for entry: AnimeEntry) -> ContinueWatchingSnapshot.Progress? {
            guard let latest = currentProgress(for: entry) else { return nil }
            return .init(
                seasonNumber: entry.seasonNumber == nil ? latest.seasonNumber : nil,
                watched: latest.watchedThroughEpisode,
                total: latest.episodeCount,
                unwatchedAirDays: unwatchedAirDays(for: entry, progress: latest)
            )
        }

        private static func unwatchedAirDays(for entry: AnimeEntry, progress: AnimeEntryEpisodeProgressSummary)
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
            let rank: Data
            let pick: FromYourShelfSnapshot.Pick
            let posterPath: String?
            let backdropPath: String?
        }

        private let categories: [FromYourShelfSnapshot.Category]
        private let ranked: [Candidate]

        @MainActor
        init(
            entries: [AnimeEntry], categories: [LibraryCategory],
            releaseTimeZone: TimeZone = .autoupdatingCurrent,
            appLocalization: String = Bundle.main.preferredLocalizations.first ?? "en"
        ) {
            let categoryIDs = Set(categories.map(\.id))
            let languageCode = Locale.Language(identifier: appLocalization).languageCode?.identifier
            let translationKey = languageCode.flatMap(Language.init(rawValue:))?.rawValueWithRegion ?? appLocalization
            // TMDb decodes date-only metadata at Gregorian midnight in the current time zone.
            var releaseCalendar = Calendar(identifier: .gregorian)
            releaseCalendar.timeZone = releaseTimeZone
            self.categories = categories.map { .init(id: $0.id, name: $0.name) }
            ranked = entries.map { entry in
                let id = entry.libraryIdentity.rawID
                let pick = FromYourShelfSnapshot.Pick(
                    id: id, title: entry.displayName, seasonNumber: entry.seasonNumber,
                    status: Self.shelfStatus(entry.watchStatus),
                    favorite: entry.favorite, categoryIDs: categoryIDs.intersection(entry.categoryIDs).sorted(),
                    releaseYear: entry.onAirDate.map { releaseCalendar.component(.year, from: $0) },
                    synopsis: Self.synopsis(from: entry.overviewTranslations[translationKey])
                        ?? Self.synopsis(from: entry.overview)
                )
                return Candidate(
                    rank: Self.rank(id), pick: pick, posterPath: entry.selectedPosterPath,
                    backdropPath: entry.backdropPath
                )
            }.sorted { $0.rank.lexicographicallyPrecedes($1.rank) }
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
            filters: Set<ShelfWidgetFilter>, previous: FromYourShelfSnapshot?, now: Date, preparesArtwork: Bool
        ) -> (FromYourShelfSnapshot, Set<TMDbImage>) {
            let hour = FromYourShelfSnapshot.rotationHour(at: now)
            let pageSize = FromYourShelfSnapshot.poolLimit
            let previousPools = previous?.pools ?? []
            let ordered = filters.sorted {
                if $0.categoryID != $1.categoryID { return ($0.categoryID ?? "") < ($1.categoryID ?? "") }
                return $0.status.rawValue < $1.status.rawValue
            }
            var sources: Set<TMDbImage> = []
            let pools = ordered.map { filter in
                let matches = ranked.filter { filter.includes($0.pick) }
                let previousPool = previousPools.first { $0.filter == filter }
                var start = 0
                var firstHour: Int?
                var pageStartID: String?
                if matches.count > pageSize {
                    // Use the actual last page, even if the app missed several daily rotations.
                    firstHour = previousPool?.firstHour ?? hour
                    pageStartID = previousPool?.pageStartID ?? previousPool?.picks.first?.id
                    if let cursor = pageStartID {
                        let rank = Self.rank(cursor)
                        start = matches.firstIndex { !$0.rank.lexicographicallyPrecedes(rank) } ?? 0
                    }
                    if preparesArtwork, let previousHour = previousPool?.firstHour, hour - previousHour >= pageSize {
                        start = (start + pageSize) % matches.count
                        firstHour = hour
                        pageStartID = matches[start].pick.id
                    }
                    pageStartID = pageStartID ?? matches[start].pick.id
                }
                let window = (0..<min(matches.count, pageSize)).map { matches[(start + $0) % matches.count] }
                let page: [Candidate]
                if !preparesArtwork, let previousPool, firstHour != nil {
                    // Keep still-matching titles and refill only seats vacated by library changes.
                    let matchesByID = Dictionary(uniqueKeysWithValues: matches.map { ($0.pick.id, $0) })
                    let retained = previousPool.picks.compactMap { matchesByID[$0.id] }
                    let retainedIDs = Set(retained.map(\.pick.id))
                    page =
                        retained + window.filter { !retainedIDs.contains($0.pick.id) }.prefix(pageSize - retained.count)
                } else {
                    page = window
                }
                let picks = page.map { item in
                    var pick = item.pick
                    if let source = TMDbImage(path: item.posterPath, variant: .posterThumbnail) {
                        if preparesArtwork { sources.insert(source) }
                        pick.poster = WidgetPosterSize.poster.filename(for: source.url)
                    }
                    if let source = TMDbImage(path: item.backdropPath, variant: .backdrop) {
                        if preparesArtwork { sources.insert(source) }
                        pick.backdrop = WidgetPosterSize.backdrop.filename(for: source.url)
                    }
                    return pick
                }
                return FromYourShelfSnapshot.Pool(
                    filter: filter, picks: picks, firstHour: firstHour, pageStartID: pageStartID,
                    rolloverRetryStartedAt: firstHour == previousPool?.firstHour
                        ? previousPool?.rolloverRetryStartedAt : nil
                )
            }
            return (FromYourShelfSnapshot(categories: categories, pools: pools), sources)
        }

        private static func rank(_ id: String) -> Data {
            Data(SHA256.hash(data: Data(id.utf8)))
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
