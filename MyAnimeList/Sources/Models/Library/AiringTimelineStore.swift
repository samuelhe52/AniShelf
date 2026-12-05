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

    @ObservationIgnored private var query: AiringTimelineQuery?
    @ObservationIgnored private var fetcher: InfoFetcher?
    @ObservationIgnored private var recordsContext: RecordsContext?
    @ObservationIgnored private var records: [Int: AiringTimelineShowRecord] = [:]
    @ObservationIgnored private var tmdbInFlight: Set<Int> = []
    @ObservationIgnored private var tvMazeInFlight: Set<Int> = []
    @ObservationIgnored private var failedSeries: Set<Int> = []
    @ObservationIgnored private var mappingRevisions: [Int: Int] = [:]
    @ObservationIgnored private var visibleDays: ClosedRange<Date>?
    @ObservationIgnored private var holdsFirstContent = false
    @ObservationIgnored private var rebuildTask: Task<Void, Never>?

    private let cache = AiringTimelineCache.shared
    private let pacer = TVMazeRequestPacer()

    private struct RecordsContext: Equatable {
        let language: Language
        let fetcherID: ObjectIdentifier
    }

    private init() {}

    // MARK: - Entry Points

    /// Shows cached rows at once, then refreshes stale shows and the shows in view.
    func open(query: AiringTimelineQuery, fetcher: InfoFetcher) async {
        let context = RecordsContext(language: query.language, fetcherID: query.fetcherID)
        if recordsContext != context {
            recordsContext = context
            records = [:]
            failedSeries = []
            content = nil
        }
        self.query = query
        self.fetcher = fetcher

        let seriesIDs = Set(query.entriesBySeries.keys)
        let missing = seriesIDs.subtracting(records.keys)
        if !missing.isEmpty {
            let loaded = await cache.records(seriesIDs: missing, language: query.language)
            guard self.query == query else { return }
            records.merge(loaded) { current, _ in current }
        }
        // With nothing cached, a skeleton stays until the first TMDb pass ends, so rows do not
        // stream in under the reader.
        holdsFirstContent = content == nil && !seriesIDs.isEmpty && !seriesIDs.contains { records[$0] != nil }
        rebuildNow()

        await refreshTMDb(forcing: [])
        if holdsFirstContent {
            holdsFirstContent = false
            rebuildNow()
        }
        await loadTVMazeInView(force: false)
        await cache.sweepIfNeeded()
    }

    /// The list reports the days on screen; shows with rows there get their TVMaze times.
    func setVisibleDays(_ days: ClosedRange<Date>) async {
        guard visibleDays != days else { return }
        visibleDays = days
        await loadTVMazeInView(force: false)
    }

    /// Pull to refresh and Cmd-R: refetch the shows in view, whatever their age.
    func refresh() async {
        let inView = seriesInView()
        await refreshTMDb(forcing: inView)
        await loadTVMazeInView(force: true)
    }

    /// A replaced mapping must not leave the previous show's times on screen.
    func invalidateForMappingReplacement(seriesID: Int) {
        mappingRevisions[seriesID, default: 0] += 1
        guard records[seriesID]?.tvMaze != nil, let language = recordsContext?.language else { return }
        records[seriesID]?.tvMaze = nil
        if let record = records[seriesID] {
            Task { await cache.save(record, language: language) }
        }
        scheduleRebuild()
    }

    // MARK: - TMDb

    private func refreshTMDb(forcing: Set<Int>) async {
        guard let query, let fetcher else { return }
        let now = Date.now
        let today = query.calendarToday
        let floor = TMDbCalendarDate(query.floorDay, in: query.calendar)
        let entries = query.entriesBySeries
        let targets = entries.keys.filter { seriesID in
            guard !tmdbInFlight.contains(seriesID) else { return false }
            return forcing.contains(seriesID) || records[seriesID]?.tmdbNeedsRefetch(now: now, today: today) ?? true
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
        tmdbInFlight.formUnion(targets)
        updateActivity()
        airingTimelineLogger.debug("Refreshing \(targets.count) TMDb records.")

        await withTaskGroup(of: (Int, AiringTimelineShowRecord?).self) { group in
            var pending = jobs.makeIterator()
            func addNext() {
                guard let (seriesID, guess) = pending.next() else { return }
                group.addTask {
                    let record = try? await loader.tmdbRecord(
                        seriesID: seriesID, guessSeasons: guess, today: today, floor: floor, now: now
                    )
                    return (seriesID, record)
                }
            }
            for _ in 0..<8 { addNext() }
            for await (seriesID, record) in group {
                applyTMDb(record, seriesID: seriesID, context: RecordsContext(language: query.language, fetcherID: query.fetcherID))
                addNext()
            }
        }
    }

    private func applyTMDb(_ record: AiringTimelineShowRecord?, seriesID: Int, context: RecordsContext) {
        tmdbInFlight.remove(seriesID)
        defer { updateActivity() }
        guard recordsContext == context else { return }
        guard var record else {
            failedSeries.insert(seriesID)
            scheduleRebuild()
            return
        }
        failedSeries.remove(seriesID)
        // The TVMaze part can have landed while TMDb was in flight.
        record.tvMaze = records[seriesID]?.tvMaze
        records[seriesID] = record
        Task { await cache.save(record, language: context.language) }
        scheduleRebuild()
    }

    // MARK: - TVMaze

    private func loadTVMazeInView(force: Bool) async {
        guard let query, let fetcher, let content, !holdsFirstContent else { return }
        let inView = rowsInView(content)
        let mappingStore = TVMazeConfirmedMappingStore.shared
        var targets: [(seriesID: Int, entry: LibraryEntryIdentity, record: AiringTimelineShowRecord, savedID: Int?)] =
            []
        let now = Date.now
        let today = query.calendarToday
        for (seriesID, rows) in Dictionary(grouping: inView, by: \.seriesID) {
            guard !tvMazeInFlight.contains(seriesID), let record = records[seriesID], let entry = rows.first?.entryID
            else { continue }
            let savedID = await mappingStore.showID(forTMDbSeriesID: seriesID)
            let knownID = record.tvMaze?.show?.id
            let hasUpcomingRow = rows.contains { $0.day >= query.today }
            let needed =
                force || record.tvMaze == nil
                || (savedID != nil && savedID != knownID)
                || (hasUpcomingRow && record.tvMazeIsStale(now: now, today: today))
            if needed { targets.append((seriesID, entry, record, savedID)) }
        }
        // The mapping reads above suspend; another pass can have claimed a show meanwhile.
        targets.removeAll { tvMazeInFlight.contains($0.seriesID) }
        guard !targets.isEmpty else { return }

        let loader = AiringTimelineLoader(fetcher: fetcher, language: query.language)
        let resolver = TVMazeResolver()
        let pacer = pacer
        let floor = query.floorDay
        let context = RecordsContext(language: query.language, fetcherID: query.fetcherID)
        let revisions = mappingRevisions
        tvMazeInFlight.formUnion(targets.map(\.seriesID))
        updateActivity()
        scheduleRebuild()

        await withTaskGroup(of: (Int, AiringTimelineShowRecord.TVMazePart?).self) { group in
            var pending = targets.makeIterator()
            func addNext() {
                guard let target = pending.next() else { return }
                group.addTask {
                    let part = try? await loader.tvMazePart(
                        entry: target.entry, record: target.record, savedShowID: target.savedID,
                        resolver: resolver, pacer: pacer, floor: floor, now: now
                    )
                    return (target.seriesID, part)
                }
            }
            for _ in 0..<2 { addNext() }
            for await (seriesID, part) in group {
                let current = mappingRevisions[seriesID, default: 0] == revisions[seriesID, default: 0]
                applyTVMaze(current ? part : nil, seriesID: seriesID, context: context, failed: current && part == nil)
                addNext()
            }
        }
    }

    private func applyTVMaze(
        _ part: AiringTimelineShowRecord.TVMazePart?, seriesID: Int, context: RecordsContext, failed: Bool
    ) {
        tvMazeInFlight.remove(seriesID)
        defer {
            updateActivity()
            scheduleRebuild()
        }
        guard recordsContext == context else { return }
        if failed { failedSeries.insert(seriesID) }
        guard let part, var record = records[seriesID] else { return }
        failedSeries.remove(seriesID)
        record.tvMaze = part
        records[seriesID] = record
        Task { await cache.save(record, language: context.language) }
    }

    // MARK: - Content

    private func rowsInView(_ content: AiringTimelineContent) -> [AiringTimelineRow] {
        let calendar = query?.calendar ?? .current
        let days =
            visibleDays
            ?? content.today...calendar.date(byAdding: .day, value: AiringTimelinePolicy.minimumForwardDays, to: content.today)!
        return content.days.filter { days.contains($0.date) }.flatMap(\.rows)
    }

    private func seriesInView() -> Set<Int> {
        guard let content else { return [] }
        return Set(rowsInView(content).map(\.seriesID))
    }

    private func updateActivity() {
        let refreshing = !tmdbInFlight.isEmpty || !tvMazeInFlight.isEmpty
        if isRefreshing != refreshing { isRefreshing = refreshing }
    }

    /// Coalesces bursts of results into one animated change.
    private func scheduleRebuild() {
        guard rebuildTask == nil else { return }
        rebuildTask = Task {
            try? await Task.sleep(for: .milliseconds(120))
            rebuildTask = nil
            rebuildNow()
        }
    }

    private func rebuildNow() {
        guard let query, !holdsFirstContent else { return }
        let next = AiringTimelineBuilder.content(
            records: records, query: query, now: .now, pendingTVMaze: tvMazeInFlight
        )
        let failures = !failedSeries.isDisjoint(with: query.entriesBySeries.keys)
        guard next != content || failures != hasFailures else { return }
        let animates = content != nil
        withAnimation(animates ? .smooth : nil) {
            content = next
            hasFailures = failures
            revision &+= 1
        }
    }
}

// MARK: - Loader

/// The network half of the store. It runs off the main actor.
fileprivate struct AiringTimelineLoader: Sendable {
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
            seriesID: seriesID, fetchedAt: now, details: details, seasonNumbers: needed, episodes: episodes
        )
    }

    /// A saved mapping wins, then the ID this record found before, then the automatic lookup.
    /// The timeline never writes the mapping store.
    func tvMazePart(
        entry: LibraryEntryIdentity, record: AiringTimelineShowRecord, savedShowID: Int?,
        resolver: TVMazeResolver, pacer: TVMazeRequestPacer, floor: Date, now: Date
    ) async throws -> AiringTimelineShowRecord.TVMazePart {
        var showID = savedShowID ?? record.tvMaze?.show?.id
        if showID == nil {
            try await pacer.wait()
            let resolution = try await resolver.resolve(
                entryType: entry.entryType, tmdbID: entry.tmdbID ?? record.seriesID,
                externalIDs: record.details.externalIDs, savesMatch: false
            )
            if case .resolved(let show) = resolution { showID = show.id }
        }
        guard let showID else { return .init(show: nil, fetchedAt: now, episodes: []) }
        try await pacer.wait()
        guard let (show, episodes) = try await TVMazeClient().showWithEpisodes(id: showID) else {
            return .init(show: nil, fetchedAt: now, episodes: [])
        }
        return .init(show: show, fetchedAt: now, episodes: episodes.filter { $0.airStamp >= floor })
    }
}

/// Spaces TVMaze requests 0.5 s apart: 20 calls per 10 s, TVMaze's documented limit.
actor TVMazeRequestPacer {
    private var nextSlot = ContinuousClock.now

    func wait() async throws {
        let now = ContinuousClock.now
        let slot = max(now, nextSlot)
        nextSlot = slot + .milliseconds(500)
        if slot > now { try await Task.sleep(until: slot, clock: .continuous) }
    }
}
