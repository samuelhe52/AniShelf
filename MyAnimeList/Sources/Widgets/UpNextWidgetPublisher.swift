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
        private var installedKinds = Set<WidgetSnapshotKind>()

        func setForeground(_ active: Bool, library: LibraryStore) {
            guard isForeground != active else { return }
            isForeground = active
            foregroundObservation?.cancel()
            foregroundTask?.cancel()
            // Home Screen edits can change the installed widgets before the app becomes active again.
            updateInstallation([])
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
                updateInstallation([])
                return false
            }
            let installations = WidgetInstallations(widgets)
            updateInstallation(installations.scheduleKinds)
            await WidgetPublisher.shared.updateInstallations(installations)
            return !installedKinds.isEmpty && isForeground && !Task.isCancelled
        }

        private func updateInstallation(_ kinds: Set<WidgetSnapshotKind>) {
            guard installedKinds != kinds else { return }
            installedKinds = kinds
            task?.cancel()
            pending = nil
        }

        private func scheduleRefresh(query: AiringTimelineQuery?, fetcher: InfoFetcher, recheckInstallation: Bool) {
            foregroundTask?.cancel()
            foregroundTask = Task {
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled else { return }
                if recheckInstallation {
                    guard await refreshInstallation() else { return }
                }
                guard !installedKinds.isEmpty else { return }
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
            guard !installedKinds.isEmpty, let files = WidgetSnapshotFiles.shared else { return }
            guard
                let projection = Self.project(
                    content: content, query: query, entries: library.airingTimelineEntries,
                    installedKinds: installedKinds
                )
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
            installedKinds: Set<WidgetSnapshotKind> = [.upNext], now: Date = .now
        ) -> Projection? {
            let calendar = query.calendar
            guard let limit = calendar.date(byAdding: .day, value: 14, to: query.today) else { return nil }
            let window = query.today..<calendar.startOfDay(for: limit)
            let rowLimit = installedKinds.contains(.upNext) ? 40 : 0
            // Up Next's circular accessory needs coverage even without Week Ahead.
            let needsThumbnails = installedKinds.contains(.weekAhead)
            var days: [WeekAheadSchedule.Day] = []
            if !query.candidates.isEmpty, content.hasCompleteSchedule {
                for date in content.stripDays where window.contains(date) {
                    days.append(.init(start: calendar.startOfDay(for: date)))
                }
            }

            var sources: Set<TMDbImage> = []
            var rows: [UpNextWidgetRow] = []
            for day in content.days where window.contains(day.date) {
                if rows.count == rowLimit && days.isEmpty { break }
                var index = days.firstIndex { $0.start == day.date }
                for row in day.rows where !row.kind.isAired(at: now) {
                    guard rows.count < rowLimit || index != nil else { break }
                    guard let entry = entries[row.entryID] else {
                        if let missing = index {
                            days.remove(at: missing)
                            index = nil
                        }
                        continue
                    }
                    func thumbnail() -> String? {
                        guard let source = entry.posterImage(.posterThumbnail) else { return nil }
                        sources.insert(source)
                        return WidgetPosterSize.thumbnail.filename(for: source.url)
                    }
                    guard rows.count < rowLimit else {
                        if let index {
                            days[index].append(
                                time: row.kind.exactTime, includeThumbnail: needsThumbnails, thumbnail: thumbnail)
                        }
                        continue
                    }
                    let source = entry.posterImage(.posterThumbnail)
                    let backdrop = entry.backdropImage
                    if let source { sources.insert(source) }
                    if let backdrop { sources.insert(backdrop) }
                    let filename = source.map { WidgetPosterSize.thumbnail.filename(for: $0.url) }
                    if let index {
                        days[index].append(time: row.kind.exactTime, includeThumbnail: needsThumbnails) { filename }
                    }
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
                            thumbnail: filename,
                            poster: source.map { WidgetPosterSize.poster.filename(for: $0.url) },
                            backdrop: backdrop.map { WidgetPosterSize.backdrop.filename(for: $0.url) }
                        )
                    )
                }
            }

            let week = days.isEmpty ? nil : WeekAheadSchedule(timeZone: calendar.timeZone, days: days)
            return Projection(
                snapshot: .init(hasTrackedShows: !query.candidates.isEmpty, rows: rows, weekAhead: week),
                sources: sources
            )
        }
    }

#endif
