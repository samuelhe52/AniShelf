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

        private let publisher: WidgetPublisher
        private let files: WidgetSnapshotFiles?
        private let currentInstallations: () async throws -> WidgetInstallations
        private let cache: AiringTimelineCache
        private var pending: Projection?
        private var publication: Task<Void, Never>?
        private var discovery: Task<Void, Never>?
        private var foregroundObservation: Task<Void, Never>?
        private var foregroundTask: Task<Void, Never>?
        private var isForeground = false
        private var installedKinds: Set<WidgetSnapshotKind>?
        private var receivedTimeline = false

        init(
            publisher: WidgetPublisher = .shared, files: WidgetSnapshotFiles? = .shared,
            cache: AiringTimelineCache = .shared,
            currentInstallations: @escaping () async throws -> WidgetInstallations = {
                try await WidgetInstallations(WidgetCenter.shared.currentConfigurations())
            }
        ) {
            self.publisher = publisher
            self.files = files
            self.cache = cache
            self.currentInstallations = currentInstallations
        }

        func setForeground(_ active: Bool, library: LibraryStore) {
            guard isForeground != active else { return }
            isForeground = active
            foregroundObservation?.cancel()
            foregroundTask?.cancel()
            guard active else {
                // Keep the local write alive even when the user immediately swipes home.
                if let pending, !pending.sources.isEmpty {
                    enqueue(Projection(snapshot: pending.snapshot, sources: []))
                }
                if installedKinds?.isEmpty == false, !receivedTimeline {
                    foregroundTask = Task { await publishCached(library) }
                }
                return
            }
            discovery?.cancel()
            installedKinds = nil
            receivedTimeline = false
            discovery = Task {
                guard await refreshInstallation() else { return }
                if !isForeground {
                    // Installation lookup outlived the visit. Only consult local data.
                    guard AiringTimelineStore.shared.isEnabled else {
                        publishAirtimesOff()
                        return
                    }
                    guard installedKinds?.isEmpty == false, !receivedTimeline else { return }
                    await publishCached(library)
                    return
                }
                observe(library)
            }
        }

        private func observe(_ library: LibraryStore) {
            enum State: Equatable {
                case disabled, idle
                case refresh(AiringTimelineQuery)
            }
            let needsSchedule = installedKinds?.isEmpty == false
            foregroundObservation = Task {
                let states = Observations {
                    guard AiringTimelineStore.shared.isEnabled else { return State.disabled }
                    guard needsSchedule else { return State.idle }
                    _ = library.backgroundWriteRevision
                    return State.refresh(library.airingTimelineQuery(entries: library.airingTimelineEntries))
                }
                var previous: State?
                for await state in states where state != previous {
                    guard !Task.isCancelled, isForeground else { return }
                    switch state {
                    case .disabled:
                        foregroundTask?.cancel()
                        publishAirtimesOff()
                    case .idle: break
                    case .refresh(let query):
                        scheduleRefresh(query: query, fetcher: library.infoFetcher, initial: previous == nil)
                    }
                    previous = state
                }
            }
        }

        private func refreshInstallation() async -> Bool {
            guard let installations = try? await currentInstallations(), !Task.isCancelled else { return false }
            await publisher.updateInstallations(installations, files: files)
            guard !Task.isCancelled else { return false }
            installedKinds = installations.scheduleKinds
            return true
        }

        private func scheduleRefresh(query: AiringTimelineQuery, fetcher: InfoFetcher, initial: Bool) {
            foregroundTask?.cancel()
            foregroundTask = Task {
                if !initial {
                    try? await Task.sleep(for: .milliseconds(400))
                    guard !Task.isCancelled, await refreshInstallation() else { return }
                }
                guard !Task.isCancelled, isForeground, installedKinds?.isEmpty == false,
                    let last = query.calendar.date(byAdding: .day, value: 7, to: query.today)
                else { return }
                await AiringTimelineStore.shared.open(query: query, fetcher: fetcher, loadingDays: query.today...last)
            }
        }

        private func publishCached(_ library: LibraryStore) async {
            guard !Task.isCancelled, !receivedTimeline, AiringTimelineStore.shared.isEnabled else { return }
            let query = library.airingTimelineQuery(entries: library.airingTimelineEntries)
            let records = await cache.records(seriesIDs: Array(query.entriesBySeries.keys))
            guard !Task.isCancelled, !receivedTimeline, AiringTimelineStore.shared.isEnabled,
                !records.isEmpty || query.candidates.isEmpty
            else { return }
            let content = AiringTimelineBuilder.content(records: records, query: query, now: .now)
            publish(content: content, query: query, library: library)
        }

        private func publishAirtimesOff() {
            enqueue(Projection(snapshot: .init(hasTrackedShows: false, rows: [], airtimesOff: true), sources: []))
        }

        func publish(content: AiringTimelineContent, query: AiringTimelineQuery, library: LibraryStore) {
            // Timeline can deliver a cached result before WidgetCenter returns, even on a cold tap.
            // Keep references to existing files during discovery, without requesting new images.
            guard
                let projection = Self.project(
                    content: content, query: query, entries: library.airingTimelineEntries,
                    installedKinds: installedKinds ?? [.upNext, .weekAhead]
                )
            else { return }
            receivedTimeline = true
            enqueue(
                isForeground && installedKinds != nil
                    ? projection : Projection(snapshot: projection.snapshot, sources: []))
        }

        private func enqueue(_ projection: Projection) {
            guard let files, projection != pending else { return }
            publication?.cancel()
            pending = projection
            publication = Task(priority: .utility) {
                await publisher.publish(.init(upNext: projection.snapshot), sources: projection.sources, files: files)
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
            let rowLimit = 40
            let needsRowArtwork = installedKinds.contains(.upNext)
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
                    if let index {
                        days[index].append(
                            time: row.kind.exactTime, includeThumbnail: needsThumbnails, thumbnail: thumbnail)
                    }
                    guard rows.count < rowLimit else { continue }
                    let source = needsRowArtwork ? entry.posterImage(.posterThumbnail) : nil
                    let backdrop = needsRowArtwork ? entry.backdropImage : nil
                    if let source { sources.insert(source) }
                    if let backdrop { sources.insert(backdrop) }
                    let filename = source.map { WidgetPosterSize.thumbnail.filename(for: $0.url) }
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
