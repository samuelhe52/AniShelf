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
        private weak var library: LibraryStore?
        private var installedKinds = Set<WidgetSnapshotKind>()
        private var task: Task<Void, Never>?
        private var isForeground = false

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

        func publishAfterBackgroundSyncSave(_ library: LibraryStore) async {
            guard !isForeground else { return }
            await publish(library: library, preparesArtwork: false)
        }

        private func schedulePublish(library: LibraryStore, debounce: Bool) {
            task?.cancel()
            task = Task(priority: .utility) { [weak library] in
                if debounce { try? await Task.sleep(for: .milliseconds(400)) }
                guard !Task.isCancelled, let library else { return }
                await publish(library: library, preparesArtwork: true)
            }
        }

        private func publish(library: LibraryStore, preparesArtwork: Bool) async {
            guard let installed = try? await WidgetCenter.shared.currentConfigurations(), !Task.isCancelled else {
                return
            }
            let installations = WidgetInstallations(installed)
            let libraryKinds = installations.kinds.intersection([.continueWatching, .fromYourShelf])
            installedKinds = libraryKinds
            await WidgetPublisher.shared.updateInstallations(installations)
            guard !Task.isCancelled, !libraryKinds.isEmpty, let files = WidgetSnapshotFiles.shared else { return }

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
                if libraryKinds.contains(.fromYourShelf) {
                    let (snapshot, sources) = fromYourShelf(
                        from: visible, categories: library.categories, filters: installations.shelfFilters.union([.all])
                    )
                    snapshots.shelf = snapshot
                    if canPrepareArtwork { artwork.formUnion(sources) }
                }
                await WidgetPublisher.shared.publish(snapshots, sources: artwork, files: files)
            } catch {
                logger.error("Could not read library for widgets: \(error, privacy: .public)")
            }
        }

        static func continueWatching(from entries: [AnimeEntry], tracksProgress: Bool)
            -> (ContinueWatchingSnapshot, Set<TMDbImage>)
        {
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
                if let source { sources.insert(source) }
                return ContinueWatchingSnapshot.Row(
                    id: entry.libraryIdentity.rawID,
                    title: entry.displayName,
                    seasonNumber: entry.seasonNumber,
                    progress: tracksProgress ? progress(for: entry) : nil,
                    thumbnail: source.map { WidgetPosterSize.thumbnail.filename(for: $0.url) },
                    poster: index == 0 ? source.map { WidgetPosterSize.poster.filename(for: $0.url) } : nil
                )
            }
            return (ContinueWatchingSnapshot(rows: rows), sources)
        }

        private static func progress(for entry: AnimeEntry) -> ContinueWatchingSnapshot.Progress? {
            let latest =
                entry.latestEpisodeProgressSummary
                ?? entry.episodeProgressSeasonOptions.first.map { entry.episodeProgressSummary(forSeason: $0) }
            guard let latest else { return nil }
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

        private func fromYourShelf(
            from entries: [AnimeEntry], categories: [LibraryCategory], filters: Set<ShelfWidgetFilter>
        ) -> (FromYourShelfSnapshot, Set<TMDbImage>) {
            let categoryIDs = Set(categories.map(\.id))
            // A stable shuffle keeps the pool unchanged across unrelated saves and app launches.
            let ranked = entries.map { entry in
                let id = entry.libraryIdentity.rawID
                let rank = Data(SHA256.hash(data: Data(id.utf8)))
                let pick = FromYourShelfSnapshot.Pick(
                    id: id, title: entry.displayName, seasonNumber: entry.seasonNumber,
                    status: shelfStatus(entry.watchStatus),
                    favorite: entry.favorite, categoryIDs: categoryIDs.intersection(entry.categoryIDs).sorted()
                )
                return (rank: rank, pick: pick, entry: entry)
            }.sorted { $0.rank.lexicographicallyPrecedes($1.rank) }
            let ordered = filters.sorted {
                if $0.categoryID != $1.categoryID { return ($0.categoryID ?? "") < ($1.categoryID ?? "") }
                return $0.status.rawValue < $1.status.rawValue
            }
            var sources: Set<TMDbImage> = []
            let pools = ordered.map { filter in
                let picks = ranked.lazy.filter { filter.includes($0.pick) }.prefix(24).map { item in
                    var pick = item.pick
                    if let source = item.entry.posterImage(.posterThumbnail) {
                        sources.insert(source)
                        pick.poster = WidgetPosterSize.poster.filename(for: source.url)
                    }
                    return pick
                }
                return FromYourShelfSnapshot.Pool(filter: filter, picks: Array(picks))
            }
            let snapshot = FromYourShelfSnapshot(
                categories: categories.map { .init(id: $0.id, name: $0.name) },
                pools: pools
            )
            return (snapshot, sources)
        }

        private func shelfStatus(_ status: AnimeEntry.WatchStatus) -> ShelfWidgetStatus {
            switch status {
            case .planToWatch: .planToWatch
            case .watching: .watching
            case .watched: .watched
            case .dropped: .dropped
            }
        }
    }
#endif
