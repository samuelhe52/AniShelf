//
//  UpNextWidgetPublisher.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

#if os(iOS)
    import DataProvider
    import Observation
    import WidgetKit

    @MainActor
    final class UpNextWidgetPublisher {
        static let shared = UpNextWidgetPublisher()

        struct Projection: Equatable {
            let snapshot: UpNextWidgetSnapshot
            let sources: Set<TMDbImage>
        }

        private var pending: Projection?
        private var task: Task<Void, Never>?
        private var foregroundObservation: Task<Void, Never>?
        private var foregroundTask: Task<Void, Never>?
        private var isForeground = false
        private var hasInstalledWidget = false

        func setForeground(_ active: Bool, library: LibraryStore) {
            guard isForeground != active else { return }
            isForeground = active
            foregroundObservation?.cancel()
            foregroundTask?.cancel()
            // Home Screen edits can change the installed widgets before the app becomes active again.
            updateInstallation(false)
            guard active else { return }
            foregroundObservation = Task {
                guard await refreshInstallation() else { return }
                let queries = Observations {
                    // Background saves can merge status changes without notifying the individual models.
                    _ = library.backgroundWriteRevision
                    // Nil while Broadcast Airtimes is off.
                    return AiringTimelineStore.shared.isEnabled
                        ? library.airingTimelineQuery(entries: library.airingTimelineEntries) : nil
                }
                var previous: AiringTimelineQuery??
                for await query in queries where query != previous {
                    guard !Task.isCancelled else { return }
                    scheduleRefresh(query: query, fetcher: library.infoFetcher, recheckInstallation: previous != nil)
                    previous = query
                }
            }
        }

        private func refreshInstallation() async -> Bool {
            let widgets = try? await WidgetCenter.shared.currentConfigurations()
            guard isForeground, !Task.isCancelled else { return false }
            guard let widgets else {
                updateInstallation(false)
                return false
            }
            let installations = WidgetInstallations(widgets)
            let installed = installations.kinds.contains(.upNext)
            updateInstallation(installed)
            await WidgetPublisher.shared.updateInstallations(installations)
            return installed && isForeground && !Task.isCancelled
        }

        private func updateInstallation(_ installed: Bool) {
            hasInstalledWidget = installed
            if !installed {
                task?.cancel()
                pending = nil
            }
        }

        private func scheduleRefresh(query: AiringTimelineQuery?, fetcher: InfoFetcher, recheckInstallation: Bool) {
            foregroundTask?.cancel()
            foregroundTask = Task {
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled else { return }
                if recheckInstallation {
                    guard await refreshInstallation() else { return }
                }
                guard hasInstalledWidget else { return }
                guard let query else {
                    publishAirtimesOff()
                    return
                }
                guard let last = query.calendar.date(byAdding: .day, value: 7, to: query.today) else { return }
                await AiringTimelineStore.shared.open(query: query, fetcher: fetcher, loadingDays: query.today...last)
            }
        }

        /// Replaces the schedule with the widget's off state, so it shows no airings it can no longer update.
        private func publishAirtimesOff() {
            guard let files = WidgetSnapshotFiles.shared else { return }
            let projection = Projection(
                snapshot: .init(hasTrackedShows: false, rows: [], airtimesOff: true), sources: [])
            guard projection != pending else { return }
            task?.cancel()
            pending = projection
            task = Task(priority: .utility) {
                await WidgetPublisher.shared.publish(.init(upNext: projection.snapshot), sources: [], files: files)
                guard !Task.isCancelled else { return }
                pending = nil
            }
        }

        func publish(content: AiringTimelineContent, query: AiringTimelineQuery, library: LibraryStore) {
            guard hasInstalledWidget, let files = WidgetSnapshotFiles.shared else { return }
            guard let projection = Self.project(content: content, query: query, entries: library.airingTimelineEntries)
            else { return }
            guard projection != pending else { return }
            task?.cancel()
            pending = projection
            task = Task(priority: .utility) {
                await WidgetPublisher.shared.publish(
                    .init(upNext: projection.snapshot), sources: projection.sources, files: files
                )
                guard !Task.isCancelled else { return }
                pending = nil
            }
        }

        static func project(
            content: AiringTimelineContent, query: AiringTimelineQuery, entries: [LibraryEntryIdentity: AnimeEntry],
            now: Date = .now
        ) -> Projection? {
            guard let end = query.calendar.date(byAdding: .day, value: 14, to: query.today) else { return nil }

            var sources: Set<TMDbImage> = []
            var rows: [UpNextWidgetRow] = []
            for day in content.days where day.date >= query.today && day.date < end {
                for row in day.rows where !row.kind.isAired(at: now) {
                    guard let entry = entries[row.entryID] else { continue }
                    let source = entry.posterImage(.posterThumbnail)
                    let backdrop = entry.backdropImage
                    if let source { sources.insert(source) }
                    if let backdrop { sources.insert(backdrop) }
                    rows.append(
                        UpNextWidgetRow(
                            episode: .init(
                                entryID: row.entryID.rawID, seriesID: row.seriesID,
                                seasonNumber: row.id.seasonNumber, episodeNumber: row.id.episodeNumber
                            ),
                            title: entry.displayName,
                            episodeTitle: row.episode?.meaningfulName,
                            day: query.calendar.dateComponents([.year, .month, .day], from: row.day),
                            airtime: row.kind.exactTime,
                            thumbnail: source.map { WidgetPosterSize.thumbnail.filename(for: $0.url) },
                            poster: source.map { WidgetPosterSize.poster.filename(for: $0.url) },
                            backdrop: backdrop.map { WidgetPosterSize.backdrop.filename(for: $0.url) }
                        )
                    )
                    if rows.count == 40 { break }
                }
                if rows.count == 40 { break }
            }

            return Projection(
                snapshot: .init(hasTrackedShows: !query.candidates.isEmpty, rows: rows), sources: sources
            )
        }
    }

#endif
