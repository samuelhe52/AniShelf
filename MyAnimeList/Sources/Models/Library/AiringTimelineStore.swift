//
//  AiringTimelineStore.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/5.
//

import DataProvider
import Foundation
import OSLog
import Observation
import SwiftUI
import Synchronization

fileprivate let airingTimelineLogger = Logger(subsystem: .bundleIdentifier, category: "AiringTimeline")

/// The timeline's shared state: one record per gated show, from disk first, then the network.
///
/// TMDb data for every gated show refreshes when stale (it is cheap). TVMaze data loads only for
/// shows with a row in view, at a pace under TVMaze's rate limit.
@MainActor @Observable
final class AiringTimelineStore {
    static let shared = AiringTimelineStore()

    /// `nil` until there is something to draw: cached rows, or the first network pass.
    private(set) var content: AiringTimelineContent?
    /// Changes each time `content` does. Views follow it to rebind open episodes.
    private(set) var revision = 0
    private(set) var isRefreshing = false
    private(set) var hasFailures = false
    /// Broadcast Airtimes in Settings, which also syncs from other devices. While it is off, entry
    /// points send no requests and nothing is published to the widget.
    private(set) var isEnabled = UserDefaults.standard.isBroadcastScheduleEnabled

    @ObservationIgnored private var query: AiringTimelineQuery?
    @ObservationIgnored private var fetcher: InfoFetcher?
    @ObservationIgnored private var recordsContext: RecordsContext?
    @ObservationIgnored private var records: [Int: AiringTimelineShowRecord] = [:]
    @ObservationIgnored private var tmdbInFlight = AiringTimelineRequests()
    @ObservationIgnored private var tvMazeInFlight = AiringTimelineRequests()
    @ObservationIgnored private var failedTMDbSeries: Set<Int> = []
    @ObservationIgnored private var failedTVMazeSeries: Set<Int> = []
    @ObservationIgnored private var mappingRevisions: [Int: Int] = [:]
    @ObservationIgnored private var visibleDays: ClosedRange<Date>?
    @ObservationIgnored private var holdsFirstContent = false
    @ObservationIgnored private var rebuildTask: Task<Void, Never>?
    /// Entry points that sent a request and have not returned. `isRefreshing` follows these, not
    /// the requests, so it stays on through the gap between the TMDb and TVMaze passes.
    @ObservationIgnored private var busyOperations: Set<UUID> = []
    /// Entry points whose task was cancelled, as SwiftUI does when a view's task restarts. Their
    /// requests end without a result, so they no longer hold back the next pass's.
    @ObservationIgnored private let cancelledOperations = Mutex<Set<UUID>>([])

    @ObservationIgnored var publishUpNext: ((AiringTimelineContent, AiringTimelineQuery) -> Void)?

    @ObservationIgnored var metadataLibrary: (() -> LibraryStore?)?
    private let cache: AiringTimelineCache

    /// Records belong to one fetcher (the TMDb key). A new language keeps them: the dates still
    /// hold, and the records refetch for the text.
    private struct RecordsContext: Equatable {
        let fetcherID: ObjectIdentifier
    }

    init(cache: AiringTimelineCache, isEnabled: Bool) {
        self.cache = cache
        self.isEnabled = isEnabled
    }

    private convenience init() {
        self.init(cache: .shared, isEnabled: UserDefaults.standard.isBroadcastScheduleEnabled)
        // The store outlives every view, so the observer is never removed.
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                let enabled = UserDefaults.standard.isBroadcastScheduleEnabled
                let store = AiringTimelineStore.shared
                if store.isEnabled != enabled { store.isEnabled = enabled }
            }
        }
    }

    // MARK: - Entry Points

    /// Shows cached rows at once, then refreshes stale shows and the shows in view.
    func open(
        query: AiringTimelineQuery, fetcher: InfoFetcher, loadingDays: ClosedRange<Date>? = nil
    ) async {
        await run { operation in
            await self.open(query: query, fetcher: fetcher, loadingDays: loadingDays, operation: operation)
        }
    }

    private func open(
        query: AiringTimelineQuery, fetcher: InfoFetcher, loadingDays: ClosedRange<Date>?, operation: UUID
    ) async {
        guard !Task.isCancelled else { return }
        let context = RecordsContext(fetcherID: query.fetcherID)
        if recordsContext != context {
            recordsContext = context
            records = [:]
            failedTMDbSeries = []
            failedTVMazeSeries = []
            content = nil
        }
        self.query = query
        self.fetcher = fetcher

        let seriesIDs = Set(query.entriesBySeries.keys)
        let missing = seriesIDs.subtracting(records.keys)
        if !missing.isEmpty {
            let loaded = await cache.records(seriesIDs: missing)
            guard self.query == query else { return }
            records.merge(loaded) { current, _ in current }
        }
        // With nothing cached, a skeleton stays until the TMDb pass and the TVMaze times in view
        // are in, so rows neither stream in under the reader nor move to another day when a time
        // lands. A slow TVMaze gets `firstContentTVMazeWait`, then rows show with spinners.
        holdsFirstContent = content == nil && !seriesIDs.isEmpty && !seriesIDs.contains { records[$0] != nil }
        rebuildNow()

        // A short widget activation can end while the disk cache is being read.
        guard !Task.isCancelled else { return }
        await refreshTMDb(forcing: [], operation: operation)
        guard self.query == query, !Task.isCancelled else { return }
        if holdsFirstContent {
            let release = Task {
                try? await Task.sleep(for: Self.firstContentTVMazeWait)
                if !Task.isCancelled { releaseFirstContent() }
            }
            await loadTVMazeInView(force: false, loadingDays: loadingDays, operation: operation)
            release.cancel()
            releaseFirstContent()
        } else {
            await loadTVMazeInView(force: false, loadingDays: loadingDays, operation: operation)
        }
        if self.query == query, !Task.isCancelled {
            rebuildTask?.cancel()
            rebuildTask = nil
            rebuildNow()
        }
        endOperation(operation)
        await cache.sweepIfNeeded()
    }

    private static let firstContentTVMazeWait = Duration.seconds(3)

    private func releaseFirstContent() {
        guard holdsFirstContent else { return }
        holdsFirstContent = false
        rebuildNow()
    }

    /// The list reports the days on screen; shows with rows there get their TVMaze times.
    func setVisibleDays(_ days: ClosedRange<Date>) async {
        guard visibleDays != days else { return }
        visibleDays = days
        await run { operation in await self.loadTVMazeInView(force: false, operation: operation) }
        // The caller shows these days next: their rows land now, not after the coalescing delay.
        if rebuildTask != nil {
            rebuildTask?.cancel()
            rebuildTask = nil
            rebuildNow()
        }
    }

    /// Refetch the shows in view and retry failures from either provider, even offscreen.
    func refresh() async {
        await run { operation in
            // The button turns into a spinner at once, before any request leaves.
            self.beginOperation(operation)
            let inView = self.seriesInView()
            await self.refreshTMDb(forcing: inView.union(self.failedTMDbSeries), operation: operation)
            await self.loadTVMazeInView(force: true, operation: operation)
        }
    }

    /// After a match is confirmed: refetches the show, whether or not its rows are in view. The
    /// Mac inspector keeps a card open after its row scrolls away.
    func refresh(seriesID: Int) async {
        await run { operation in
            self.beginOperation(operation)
            await self.refreshTMDb(forcing: [seriesID], operation: operation)
            // A lookup still out for the show predates the match: its result is dropped, and this
            // pass requests the show rather than waiting on it.
            self.mappingRevisions[seriesID, default: 0] += 1
            await self.loadTVMazeInView(force: true, only: [seriesID], operation: operation)
        }
    }

    /// A replaced mapping must not leave the previous show's times on screen.
    func invalidateForMappingReplacement(seriesID: Int) {
        mappingRevisions[seriesID, default: 0] += 1
        // Not loaded yet: the record on disk would bring the previous show back on the next open.
        guard records[seriesID] != nil else {
            Task { await cache.removeTVMaze(seriesID: seriesID) }
            return
        }
        guard records[seriesID]?.tvMaze != nil else { return }
        records[seriesID]?.tvMaze = nil
        if let record = records[seriesID] {
            Task { await cache.save(record) }
        }
        scheduleRebuild()
    }

    // MARK: - TMDb

    private func refreshTMDb(forcing: Set<Int>, operation: UUID) async {
        guard let query, let fetcher else { return }
        let now = Date.now
        let today = query.calendarToday
        let floor = TMDbCalendarDate(query.floorDay, in: query.calendar)
        let entries = query.entriesBySeries
        let cancelled = cancelledOperations.withLock { $0 }
        let targets = entries.keys.filter { seriesID in
            // A request in the language the user left does not hold back one in the new language.
            guard !tmdbInFlight.covers(seriesID, language: query.language, cancelled: cancelled) else { return false }
            return forcing.contains(seriesID)
                || records[seriesID]?.tmdbNeedsRefetch(now: now, today: today, language: query.language) ?? true
        }
        guard !targets.isEmpty else { return }

        let loader = AiringTimelineLoader(fetcher: fetcher, language: query.language)
        let jobs = targets.map { seriesID in
            // The cached record's seasons, else a season entry's, ride along in the first request.
            let guess =
                records[seriesID]?.seasonNumbers
                ?? (entries[seriesID] ?? []).compactMap(\.entryType.seasonNumber).max().map { [$0] } ?? []
            return (seriesID, guess)
        }
        for seriesID in targets { tmdbInFlight.claim(seriesID, operation: operation, language: query.language) }
        beginOperation(operation)
        airingTimelineLogger.debug("Refreshing \(targets.count) TMDb records.")

        let library = metadataLibrary?()
        let rows = library?.airingTimelineEntries ?? [:]
        let writeTargets = entries.mapValues { identities in
            identities.compactMap { rows[$0].map(BroadcastMetadataTarget.init) }
        }
        var updates: [(BroadcastMetadataTarget, TMDbSeriesBroadcastDetails)] = []

        // A cancelled request is not a failure: closing the page or an interrupted pull to
        // refresh cancels them, and counting those showed the error after every pull.
        await withTaskGroup(of: (Int, AiringTimelineShowRecord?, Bool).self) { group in
            var pending = jobs.makeIterator()
            func addNext() {
                guard let (seriesID, guess) = pending.next() else { return }
                group.addTask {
                    do {
                        let record = try await loader.tmdbRecord(
                            seriesID: seriesID, guessSeasons: guess, today: today, floor: floor, now: now
                        )
                        return (seriesID, record, false)
                    } catch {
                        airingTimelineLogger.error(
                            "TMDb record for series \(seriesID, privacy: .public) failed: \(error, privacy: .public)"
                        )
                        return (seriesID, nil, Task.isCancelled)
                    }
                }
            }
            for _ in 0..<8 { addNext() }
            for await (seriesID, record, cancelled) in group {
                if let record, !cancelled {
                    for target in writeTargets[seriesID] ?? [] {
                        updates.append((target, record.details))
                    }
                }
                applyTMDb(
                    record, seriesID: seriesID, language: query.language,
                    context: RecordsContext(fetcherID: query.fetcherID), operation: operation, cancelled: cancelled
                )
                addNext()
            }
        }

        // Only the live network pass writes to the app library. Disk reads, widget
        // snapshots and TVMaze replies never reach this transaction.
        guard !Task.isCancelled, isEnabled, !updates.isEmpty, let library,
            metadataLibrary?() === library, library.infoFetcher === fetcher,
            library.language == query.language, self.query?.language == query.language
        else { return }
        do {
            try library.repository.applyBroadcast(updates, language: query.language)
        } catch {
            airingTimelineLogger.error("Could not apply series metadata: \(error.localizedDescription)")
        }
    }

    private func applyTMDb(
        _ record: AiringTimelineShowRecord?, seriesID: Int, language: Language, context: RecordsContext,
        operation: UUID, cancelled: Bool
    ) {
        tmdbInFlight.release(seriesID, operation: operation)
        defer { updateActivity() }
        guard recordsContext == context else { return }
        // The user left this language while the request ran; the new language's request is on
        // its way. Keep the dates only if nothing else is there.
        guard language == query?.language else {
            if records[seriesID] == nil, let record {
                records[seriesID] = record
                scheduleRebuild()
            }
            return
        }
        guard var record else {
            if !cancelled {
                failedTMDbSeries.insert(seriesID)
                scheduleRebuild()
            }
            return
        }
        failedTMDbSeries.remove(seriesID)
        // The TVMaze part can have landed while TMDb was in flight.
        record.tvMaze = records[seriesID]?.tvMaze
        records[seriesID] = record
        Task { await cache.save(record) }
        scheduleRebuild()
    }

    // MARK: - TVMaze

    /// `only` names shows to load whatever the view, even when another pass has them out.
    private func loadTVMazeInView(
        force: Bool, only: Set<Int>? = nil, loadingDays: ClosedRange<Date>? = nil, operation: UUID
    ) async {
        guard let query, fetcher != nil else { return }
        // From the records, not the published content: the rebuild for the TMDb results that just
        // came in can still be waiting, and the first content can be held.
        let content = AiringTimelineBuilder.content(records: records, query: query, now: .now)
        let inView =
            only.map { seriesIDs in content.days.flatMap(\.rows).filter { seriesIDs.contains($0.seriesID) } }
            ?? rowsInView(content, loadingDays: loadingDays, including: force ? failedTVMazeSeries : [])
        let mappingStore = TVMazeConfirmedMappingStore.shared
        var targets: [(seriesID: Int, record: AiringTimelineShowRecord, savedID: Int?)] = []
        let now = Date.now
        let today = query.calendarToday
        var cancelled = cancelledOperations.withLock { $0 }
        for (seriesID, rows) in Dictionary(grouping: inView, by: \.seriesID) {
            guard only != nil || !tvMazeInFlight.covers(seriesID, cancelled: cancelled), let record = records[seriesID]
            else { continue }
            let savedID = await mappingStore.showID(forTMDbSeriesID: seriesID)
            let knownID = record.tvMaze?.show?.id
            let hasUpcomingRow = rows.contains { $0.day >= query.today }
            let needed =
                force || record.tvMaze == nil
                || (savedID != nil && savedID != knownID)
                || (hasUpcomingRow && record.tvMazeIsStale(now: now, today: today))
            if needed { targets.append((seriesID, record, savedID)) }
        }
        // The mapping reads above suspend; another pass can have claimed a show meanwhile.
        guard self.query == query, !Task.isCancelled else { return }
        cancelled = cancelledOperations.withLock { $0 }
        if only == nil { targets.removeAll { tvMazeInFlight.covers($0.seriesID, cancelled: cancelled) } }
        guard !targets.isEmpty else { return }

        let client = TVMazeClient()
        let resolver = TVMazeResolver(tvMazeClient: client)
        let floor = query.floorDay
        let context = RecordsContext(fetcherID: query.fetcherID)
        let revisions = mappingRevisions
        for target in targets {
            tvMazeInFlight.claim(target.seriesID, operation: operation)
            // A match confirmed since this record loaded replaces the one it holds: the previous
            // show's times, and its reminder action, must not stay up while the new one loads or
            // if it fails.
            if let savedID = target.savedID, let tvMaze = records[target.seriesID]?.tvMaze,
                tvMaze.show?.id != savedID
            {
                records[target.seriesID]?.tvMaze = nil
                if let record = records[target.seriesID] { Task { await cache.save(record) } }
            }
        }
        beginOperation(operation)
        scheduleRebuild()

        await withTaskGroup(of: (Int, AiringTimelineShowRecord.TVMazePart?, Bool).self) { group in
            var pending = targets.makeIterator()
            func addNext() {
                // A cancelled pass sends no more: each job would take a TVMaze slot.
                guard !Task.isCancelled, let target = pending.next() else { return }
                group.addTask {
                    do {
                        let part = try await AiringTimelineLoader.tvMazePart(
                            record: target.record, savedShowID: target.savedID,
                            client: client, resolver: resolver, floor: floor, now: now
                        )
                        return (target.seriesID, part, false)
                    } catch {
                        airingTimelineLogger.error(
                            "TVMaze times for series \(target.seriesID, privacy: .public) failed: \(error, privacy: .public)"
                        )
                        return (target.seriesID, nil, Task.isCancelled)
                    }
                }
            }
            for _ in 0..<2 { addNext() }
            for await (seriesID, part, cancelled) in group {
                let current = mappingRevisions[seriesID, default: 0] == revisions[seriesID, default: 0]
                applyTVMaze(
                    current ? part : nil, seriesID: seriesID, context: context, operation: operation,
                    failed: current && part == nil && !cancelled)
                addNext()
            }
        }
        // A cancelled pass leaves its unsent jobs claimed; they would block the shows and keep
        // the refresh spinner on.
        if tvMazeInFlight.releaseAll(operation: operation) {
            updateActivity()
            scheduleRebuild()
        }
    }

    private func applyTVMaze(
        _ part: AiringTimelineShowRecord.TVMazePart?, seriesID: Int, context: RecordsContext, operation: UUID,
        failed: Bool
    ) {
        tvMazeInFlight.release(seriesID, operation: operation)
        defer {
            updateActivity()
            scheduleRebuild()
        }
        guard recordsContext == context else { return }
        if failed { failedTVMazeSeries.insert(seriesID) }
        guard let part, var record = records[seriesID] else { return }
        failedTVMazeSeries.remove(seriesID)
        record.tvMaze = part
        records[seriesID] = record
        Task { await cache.save(record) }
    }

    // MARK: - Content

    private func rowsInView(
        _ content: AiringTimelineContent, loadingDays: ClosedRange<Date>? = nil, including seriesIDs: Set<Int> = []
    ) -> [AiringTimelineRow] {
        let days = loadingDays ?? visibleDays ?? content.openingDays(calendar: query?.calendar ?? .current)
        return content.days.flatMap { day in
            days.contains(day.date) ? day.rows : day.rows.filter { seriesIDs.contains($0.seriesID) }
        }
    }

    private func seriesInView() -> Set<Int> {
        guard let content else { return [] }
        return Set(rowsInView(content).map(\.seriesID))
    }

    /// Runs an entry point as one operation. Cancelling its task frees its shows for the next
    /// pass at once, rather than when its requests return.
    private func run(_ body: (UUID) async -> Void) async {
        guard isEnabled else { return }
        let operation = UUID()
        await withTaskCancellationHandler {
            await body(operation)
        } onCancel: {
            cancelledOperations.withLock { _ = $0.insert(operation) }
        }
        cancelledOperations.withLock { _ = $0.remove(operation) }
        endOperation(operation)
    }

    private func beginOperation(_ operation: UUID) {
        busyOperations.insert(operation)
        updateActivity()
    }

    private func endOperation(_ operation: UUID) {
        guard busyOperations.remove(operation) != nil else { return }
        updateActivity()
    }

    private func updateActivity() {
        let refreshing = !busyOperations.isEmpty || !tmdbInFlight.isEmpty || !tvMazeInFlight.isEmpty
        if isRefreshing != refreshing { isRefreshing = refreshing }
    }

    /// Coalesces bursts of results into one schedule update.
    private func scheduleRebuild() {
        guard rebuildTask == nil else { return }
        rebuildTask = Task {
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            rebuildTask = nil
            rebuildNow()
        }
    }

    private func rebuildNow() {
        guard let query, !holdsFirstContent else { return }
        let next = AiringTimelineBuilder.content(
            records: records, query: query, now: .now, pendingTVMaze: tvMazeInFlight.seriesIDs
        )
        if next != content {
            // The first content lands at once, behind the skeleton's cross-fade.
            withAnimation(content == nil ? nil : .smooth) {
                content = next
                revision &+= 1
            }
        }
        // A TVMaze failure counts only while the show has rows: Try Again retries no other.
        let seriesWithRows = Set(next.days.lazy.flatMap(\.rows).map(\.seriesID))
        let failures =
            !failedTMDbSeries.isDisjoint(with: query.entriesBySeries.keys)
            || !failedTVMazeSeries.isDisjoint(with: seriesWithRows)
        if failures != hasFailures { hasFailures = failures }
        if isEnabled, !failures || !next.days.isEmpty {
            publishUpNext?(next, query)
        }
    }
}

// MARK: - Requests

/// The request out for each show, and the entry point that sent it.
///
/// A request whose entry point was cancelled no longer covers its show. It ends without a result,
/// and a pass that skipped the show for it would leave the show without data.
struct AiringTimelineRequests {
    private struct Owner {
        let operation: UUID
        let language: Language?
    }

    private var owners: [Int: Owner] = [:]

    var isEmpty: Bool { owners.isEmpty }
    var seriesIDs: Set<Int> { Set(owners.keys) }

    /// Whether a live request is out for the show, in `language` when one is given.
    func covers(_ seriesID: Int, language: Language? = nil, cancelled: Set<UUID>) -> Bool {
        guard let owner = owners[seriesID], !cancelled.contains(owner.operation) else { return false }
        return language == nil || owner.language == language
    }

    mutating func claim(_ seriesID: Int, operation: UUID, language: Language? = nil) {
        owners[seriesID] = Owner(operation: operation, language: language)
    }

    /// Only the request that holds the show releases it.
    mutating func release(_ seriesID: Int, operation: UUID) {
        if owners[seriesID]?.operation == operation { owners[seriesID] = nil }
    }

    /// Releases every show the operation still holds. Returns whether it held any.
    mutating func releaseAll(operation: UUID) -> Bool {
        let count = owners.count
        owners = owners.filter { $0.value.operation != operation }
        return owners.count != count
    }
}

// MARK: - Loader

/// The network half of the store. It runs off the main actor.
struct AiringTimelineLoader: Sendable {
    let fetcher: InfoFetcher
    let language: Language

    func tmdbRecord(
        seriesID: Int, guessSeasons: [Int], today: TMDbCalendarDate, floor: TMDbCalendarDate, now: Date
    ) async throws -> AiringTimelineShowRecord {
        let (details, appended) = try await fetcher.airingTimelineSeries(
            tmdbID: seriesID, language: language, seasons: guessSeasons
        )
        let needed = AiringTimelineShowRecord.neededSeasons(of: details.schedule, today: today, floor: floor)
        var seasons = appended
        for season in needed where seasons[season] == nil {
            seasons[season] = try await fetcher.airingTimelineSeason(
                tmdbID: seriesID, seasonNumber: season, language: language
            )
        }
        let episodes = needed.flatMap { seasons[$0] ?? [] }.filter { episode in
            episode.airDate.map { $0 >= floor } ?? false
        }
        return AiringTimelineShowRecord(
            seriesID: seriesID, fetchedAt: now, details: details, seasonNumbers: needed, episodes: episodes,
            languageCode: language.rawValue
        )
    }

    /// A saved mapping wins, then the ID this record found before, then the automatic lookup.
    /// The timeline never writes the mapping store.
    static func tvMazePart(
        record: AiringTimelineShowRecord, savedShowID: Int?,
        client: TVMazeClient, resolver: TVMazeResolver, floor: Date, now: Date
    ) async throws -> AiringTimelineShowRecord.TVMazePart {
        let result: (show: TVMazeShow, episodes: [TVMazeNextEpisodeAiring])?
        if let showID = savedShowID ?? record.tvMaze?.show?.id {
            result = try await client.showWithEpisodes(id: showID)
        } else {
            result = try await resolver.resolveShow(
                seriesID: record.seriesID, externalIDs: record.details.externalIDs, fetch: client.showWithEpisodes(id:)
            )?.show
        }
        guard let (show, episodes) = result else {
            return .init(show: nil, fetchedAt: now, episodes: [])
        }
        return .init(show: show, fetchedAt: now, episodes: episodes.filter { $0.airStamp >= floor })
    }
}
