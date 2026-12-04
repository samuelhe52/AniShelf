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

fileprivate let airingTimelineLogger = Logger(subsystem: .bundleIdentifier, category: "AiringTimeline")

@MainActor @Observable
final class AiringTimelineStore {
    static let shared = AiringTimelineStore()

    private(set) var snapshot: Snapshot?
    private(set) var isRefreshing = false

    struct Snapshot {
        let query: AiringTimelineQuery
        let days: [AiringTimelineDay]
        let hasFailures: Bool
        let fetchedAt: Date
        let mappingRevision: Int
    }

    private struct Refresh {
        let query: AiringTimelineQuery
        let mappingRevision: Int
        let task: Task<Void, Never>
    }

    @ObservationIgnored private var checkerContext:
        (
            fetcher: InfoFetcher, language: Language, checker: TMDbBroadcastEligibilityChecker
        )?
    @ObservationIgnored private var inFlight: Refresh?
    @ObservationIgnored private var mappingRevision = 0

    private init() {}

    func refreshIfStale(query: AiringTimelineQuery, fetcher: InfoFetcher, maxAge: TimeInterval = 3600) async {
        if let snapshot, snapshot.query == query, snapshot.mappingRevision == mappingRevision,
            !snapshot.hasFailures, (0..<maxAge).contains(Date.now.timeIntervalSince(snapshot.fetchedAt))
        {
            return
        }

        await refresh(query: query, fetcher: fetcher)
    }

    func invalidateForMappingReplacement() {
        mappingRevision += 1
    }

    func refresh(query: AiringTimelineQuery, fetcher: InfoFetcher) async {
        while !Task.isCancelled {
            let request = inFlight ?? startRefresh(query: query, fetcher: fetcher)
            await request.task.value
            if request.query == query, request.mappingRevision == mappingRevision { return }
        }
    }

    private func startRefresh(query: AiringTimelineQuery, fetcher: InfoFetcher) -> Refresh {
        let checker: TMDbBroadcastEligibilityChecker
        if let context = checkerContext, context.fetcher === fetcher, context.language == query.language {
            checker = context.checker
        } else {
            checker = TMDbBroadcastEligibilityChecker(infoFetcher: fetcher, language: query.language)
            checkerContext = (fetcher, query.language, checker)
        }
        let loader = AiringTimelineLoader(fetcher: fetcher, checker: checker, resolver: TVMazeResolver())
        let revision = mappingRevision
        isRefreshing = true
        let task = Task {
            airingTimelineLogger.debug("Refreshing airing timeline.")
            defer {
                isRefreshing = false
                inFlight = nil
            }
            do {
                let result = try await loader.load(query)
                guard revision == mappingRevision else { return }
                snapshot = Snapshot(
                    query: query, days: result.days, hasFailures: result.hasFailures,
                    fetchedAt: .now, mappingRevision: revision
                )
            } catch {
                // Provider errors can carry an authenticated request URL.
                airingTimelineLogger.error(
                    "Airing timeline refresh failed: \(String(describing: type(of: error)), privacy: .public)")
                guard revision == mappingRevision else { return }
                let previous =
                    snapshot?.query == query && snapshot?.mappingRevision == revision ? snapshot?.days ?? [] : []
                snapshot = Snapshot(
                    query: query, days: previous, hasFailures: true, fetchedAt: .now, mappingRevision: revision
                )
            }
        }
        let request = Refresh(query: query, mappingRevision: revision, task: task)
        inFlight = request
        return request
    }
}

fileprivate struct AiringTimelineLoader: Sendable {
    let fetcher: InfoFetcher
    let checker: TMDbBroadcastEligibilityChecker
    let resolver: TVMazeResolver

    private struct ShowResult {
        var rows: [AiringTimelineRow] = []
        var hasFailures = false
    }

    func load(_ query: AiringTimelineQuery) async throws -> (days: [AiringTimelineDay], hasFailures: Bool) {
        guard !query.candidates.isEmpty else { return ([], false) }
        let window = query.window
        let discoverRange = window.discoverRange
        let ids = try await fetcher.airingTimelineSeriesIDs(
            from: TMDbCalendarDate(discoverRange.lowerBound, in: window.calendar),
            through: TMDbCalendarDate(discoverRange.upperBound, in: window.calendar)
        )
        let matches = query.matches(seriesIDs: ids)
        let now = Date.now
        let results = await withTaskGroup(of: ShowResult.self, returning: [ShowResult].self) { group in
            var remaining = matches.makeIterator()
            for _ in 0..<min(4, matches.count) {
                guard let (seriesID, entries) = remaining.next() else { break }
                group.addTask { await loadShow(seriesID, entries: entries, query: query, now: now) }
            }

            var results: [ShowResult] = []
            for await result in group {
                results.append(result)
                if let (seriesID, entries) = remaining.next() {
                    group.addTask { await loadShow(seriesID, entries: entries, query: query, now: now) }
                }
            }
            return results
        }

        let rows = Dictionary(grouping: results.flatMap(\.rows), by: \.day)
        let days = rows.keys.sorted().map { date in
            let sorted = rows[date, default: []].sorted { lhs, rhs in
                let lhsTime = lhs.kind.exactTime ?? .distantFuture
                let rhsTime = rhs.kind.exactTime ?? .distantFuture
                if lhsTime != rhsTime { return lhsTime < rhsTime }
                if lhs.seriesID != rhs.seriesID { return lhs.seriesID < rhs.seriesID }
                return (lhs.episode?.episodeNumber ?? 0) < (rhs.episode?.episodeNumber ?? 0)
            }
            return AiringTimelineDay(date: date, rows: sorted)
        }
        return (days, results.contains(where: \.hasFailures))
    }

    private func loadShow(
        _ seriesID: Int, entries: [LibraryEntryIdentity], query: AiringTimelineQuery, now: Date
    ) async -> ShowResult {
        let window = query.window
        let details: TMDbSeriesBroadcastDetails
        do {
            details = try await checker.seriesDetails(tmdbSeriesID: seriesID)
        } catch {
            return ShowResult(hasFailures: true)
        }

        let schedule = details.schedule
        let next = schedule.nextEpisode
        let last = schedule.lastEpisode
        let today = TMDbCalendarDate(window.today, in: window.calendar)
        let lastDay = TMDbCalendarDate(window.lastDay, in: window.calendar)
        let premiereSeason = schedule.seasonAirDates
            .filter { (today...lastDay).contains($0.value) }
            .min { lhs, rhs in lhs.value == rhs.value ? lhs.key < rhs.key : lhs.value < rhs.value }?.key
        let airingSeason = next?.seasonNumber ?? premiereSeason ?? last?.seasonNumber
        guard let entry = AiringTimelineQuery.entry(in: entries, airingSeason: airingSeason) else {
            return ShowResult()
        }
        let result = checker.check(entryType: entry.entryType, details: details, now: now, calendar: window.calendar)

        var output = ShowResult()
        if case .eligible(let externalIDs, let evidence) = result {
            var show: TVMazeShow?
            do {
                if case .resolved(let resolvedShow) = try await resolver.resolve(
                    entryType: entry.entryType, tmdbID: entry.tmdbID ?? seriesID, externalIDs: externalIDs,
                    savesMatch: false
                ) {
                    show = resolvedShow
                }
            } catch {
                output.hasFailures = true
            }
            let availability = BroadcastAvailability(resolvedShow: show, tmdbEvidence: evidence)
            if let kind = AiringTimelineRow.Kind(availability: availability),
                let day = kind.exactTime.map(window.calendar.startOfDay(for:))
                    ?? evidence.airDate.date(in: window.calendar),
                (window.today...window.lastDay).contains(day)
            {
                let episode = evidence.basis == .nextEpisode ? next : nil
                output.rows.append(.init(seriesID: seriesID, entryID: entry, day: day, episode: episode, kind: kind))
            }
        }

        var airedEpisodes: [(episode: TMDbNextEpisodeSchedule, day: Date)] = []
        if let last, last.airDate == today {
            airedEpisodes.append((last, window.today))
        }
        if window.historyDays > 0, let season = next?.seasonNumber ?? last?.seasonNumber {
            do {
                let history = try await fetcher.airingTimelineEpisodes(
                    seriesID: seriesID, seasonNumber: season, language: query.language
                )
                airedEpisodes += history.compactMap { episode in
                    window.airedHistoryDay(for: episode, lastEpisode: last).map { (episode, $0) }
                }
            } catch {
                output.hasFailures = true
            }
        }

        var existingIDs = Set(output.rows.map(\.id))
        for (episode, day) in airedEpisodes {
            guard let entry = AiringTimelineQuery.entry(in: entries, airingSeason: episode.seasonNumber) else {
                continue
            }
            let row = AiringTimelineRow(seriesID: seriesID, entryID: entry, day: day, episode: episode, kind: .aired)
            if existingIDs.insert(row.id).inserted { output.rows.append(row) }
        }
        return output
    }
}
