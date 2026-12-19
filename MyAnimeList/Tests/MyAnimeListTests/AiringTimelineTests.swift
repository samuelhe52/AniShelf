//
//  AiringTimelineTests.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/5.
//

import DataProvider
import Foundation
import SwiftData
import Testing

@testable import MyAnimeList

struct AiringTimelineTests {
    @Test func gatesOnWatchStatusAndSeriesStatusAndGroupsBySeries() {
        let series = LibraryEntryIdentity(entryType: .series, tmdbID: 40)
        let seasonTwo = LibraryEntryIdentity(entryType: .season(seasonNumber: 2, parentSeriesID: 40), tmdbID: 42)
        let seasonThree = LibraryEntryIdentity(entryType: .season(seasonNumber: 3, parentSeriesID: 40), tmdbID: 43)
        let entries: [(LibraryEntryIdentity, AnimeEntry.WatchStatus, String?)] = [
            (.init(entryType: .movie, tmdbID: 40), .watching, "Released"),
            (series, .watching, "Returning Series"),
            (seasonTwo, .planToWatch, "Returning Series"),
            (seasonThree, .watching, "In Production"),
            (.init(entryType: .series, tmdbID: 50), .dropped, "Returning Series"),
            (.init(entryType: .series, tmdbID: 60), .watching, "Ended"),
            (.init(entryType: .series, tmdbID: 70), .planToWatch, nil)
        ]
        let query = makeQuery(
            Set(entries.compactMap { AiringTimelineQuery.candidate(identity: $0.0, status: $0.1, seriesStatus: $0.2) })
        )

        let bySeries = query.entriesBySeries
        #expect(Set(bySeries.keys) == [40])
        #expect(Set(bySeries[40, default: []]) == [series, seasonTwo, seasonThree])
        #expect(AiringTimelineQuery.entry(in: bySeries[40, default: []], airingSeason: 2) == seasonTwo)
        #expect(AiringTimelineQuery.entry(in: bySeries[40, default: []], airingSeason: 4) == seasonThree)
    }

    @Test func mapsSharedBroadcastAvailabilityToTimelineKinds() throws {
        let time = Date.now
        let date = TMDbCalendarDate(year: 2026, month: 12, day: 5)
        let evidence = TMDbAiringEvidence(airDate: date, basis: .nextEpisode)
        let airing = TVMazeNextEpisodeAiring(seasonNumber: 7, episodeNumber: 99, airStamp: time)
        let show = makeBroadcastTestShow(id: 70, nextEpisodeAiring: airing)

        let disagreement = BroadcastDateAssessment.disagrees(
            tvMazeDate: .init(year: 2026, month: 12, day: 6), tmdbDate: date
        )
        for assessment in [BroadcastDateAssessment.agrees, .notComparable, disagreement] {
            let kind = try #require(
                AiringTimelineRow.Kind(
                    availability: .tvMazeNextAiring(show: show, airing: airing, dateAssessment: assessment))
            )
            #expect(kind == .exact(show: show, airStamp: time, dateAssessment: assessment))
            #expect(!kind.isVerifiedAired(at: time.addingTimeInterval(-1)))
            #expect(kind.isVerifiedAired(at: time) == (assessment == .agrees))
        }
        let expected = try #require(
            AiringTimelineRow.Kind(availability: .init(resolvedShow: nil, tmdbEvidence: evidence))
        )
        #expect(expected == .expected(evidence))
        #expect(!expected.isVerifiedAired(at: time))
        #expect(AiringTimelineRow.Kind(availability: .unavailable) == nil)
        #expect(AiringTimelineRow.Kind.aired.isVerifiedAired(at: time))
    }

    @Test func pairsByBroadcastDayOnlyWhenCountsMatchAndNoAiringIsAmbiguous() {
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        func episode(_ number: Int, _ day: Int) -> TMDbNextEpisodeSchedule {
            .init(seasonNumber: 1, airDate: .init(year: 2026, month: 12, day: day), episodeNumber: number)
        }
        func airing(_ day: Int, _ hour: Int) -> TVMazeNextEpisodeAiring {
            // TVMaze numbers differ on purpose: pairing must ignore them.
            .init(seasonNumber: 4, episodeNumber: 900 + day, airStamp: jst(day, hour))
        }

        // After midnight matches the previous (broadcast) day; a double episode pairs in order.
        let pairs = AiringTimelinePairing.pair(
            tmdb: [episode(8, 5), episode(9, 12), episode(10, 12)],
            tvMaze: [airing(6, 1), airing(12, 23), airing(12, 22)],
            timeZone: tokyo
        )
        #expect(pairs[.init(episode(8, 5))!] == jst(6, 1))
        #expect(pairs[.init(episode(9, 12))!] == jst(12, 22))
        #expect(pairs[.init(episode(10, 12))!] == jst(12, 23))

        // Two TMDb episodes but one TVMaze airing: no pair.
        #expect(
            AiringTimelinePairing.pair(tmdb: [episode(1, 5), episode(2, 5)], tvMaze: [airing(5, 22)], timeZone: tokyo)
                .isEmpty)
        // 01:00 on the 5th could be the 4th's or the 5th's episode: no pair for either day.
        #expect(
            AiringTimelinePairing.pair(tmdb: [episode(1, 4), episode(2, 5)], tvMaze: [airing(5, 1)], timeZone: tokyo)
                .isEmpty)
    }

    @Test func buildsRowsFromPairsTheNextEpisodeRuleAndTMDbDates() throws {
        let series = LibraryEntryIdentity(entryType: .series, tmdbID: 40)
        let query = makeQuery([series])
        let now = jst(5, 12)
        func episode(_ number: Int, _ day: Int) -> TMDbNextEpisodeSchedule {
            .init(seasonNumber: 1, airDate: .init(year: 2026, month: 12, day: day), episodeNumber: number)
        }
        let next = episode(10, 12)
        var record = AiringTimelineShowRecord(
            seriesID: 40, fetchedAt: now,
            details: .init(
                schedule: .init(firstAirDate: nil, nextEpisode: next, lastEpisode: episode(9, 5), seasonAirDates: [:]),
                externalIDs: .init(tvdbID: nil, imdbID: nil)
            ),
            seasonNumbers: [1],
            episodes: [episode(8, 1), episode(9, 5), next, episode(11, 19)]
        )

        // TMDb only: past is aired, today's episode is aired up to `last_episode_to_air`.
        let tmdbOnly = AiringTimelineBuilder.rows(for: record, entries: [series], query: query, now: now)
        let evidence = TMDbAiringEvidence(airDate: next.airDate!, basis: .nextEpisode)
        #expect(tmdbOnly.map(\.kind) == [.aired, .aired, .expected(evidence), .expected(evidence)])

        // With TVMaze: pairs give times, the next episode keeps its flag, an unpaired row offers no search.
        let flagged = TVMazeNextEpisodeAiring(seasonNumber: 4, episodeNumber: 910, airStamp: jst(14, 20))
        let show = makeBroadcastTestShow(id: 7, nextEpisodeAiring: flagged)
        record.tvMaze = .init(show: show, fetchedAt: now, episodes: [jstAiring(2, 1), jstAiring(6, 1)])
        let rows = AiringTimelineBuilder.rows(for: record, entries: [series], query: query, now: now)
        #expect(
            rows.map(\.kind) == [
                .exact(show: show, airStamp: jst(2, 1), dateAssessment: .agrees),
                .exact(show: show, airStamp: jst(6, 1), dateAssessment: .agrees),
                .exact(
                    show: show, airStamp: jst(14, 20),
                    dateAssessment: .disagrees(
                        tvMazeDate: .init(year: 2026, month: 12, day: 14), tmdbDate: next.airDate!)
                ),
                .expected(nil)
            ])
        // An exact row sits on its local day, after midnight included.
        #expect(rows[1].day == query.calendar.startOfDay(for: jst(6, 1)))
        #expect(rows[1].day != tmdbOnly[1].day)
        #expect(rows[1].id == tmdbOnly[1].id)
        #expect(rows.filter { $0.id == tmdbOnly[1].id }.count == 1)

        // TMDb still names an aired episode next while TVMaze has moved on: its paired time wins.
        var aired = AiringTimelineShowRecord(
            seriesID: 40, fetchedAt: now,
            details: .init(
                schedule: .init(
                    firstAirDate: nil, nextEpisode: episode(9, 5), lastEpisode: episode(8, 1), seasonAirDates: [:]),
                externalIDs: .init(tvdbID: nil, imdbID: nil)
            ),
            seasonNumbers: [1],
            episodes: [episode(8, 1), episode(9, 5), next]
        )
        aired.tvMaze = record.tvMaze
        let airedRows = AiringTimelineBuilder.rows(for: aired, entries: [series], query: query, now: now)
        #expect(airedRows[1].kind == .exact(show: show, airStamp: jst(6, 1), dateAssessment: .agrees))

        // TMDb has moved on while TVMaze still names the aired episode next: that time stays with
        // the episode it pairs with, and the next one keeps its own date.
        let behind = makeBroadcastTestShow(id: 7, nextEpisodeAiring: jstAiring(6, 1))
        record.tvMaze = .init(show: behind, fetchedAt: now, episodes: [jstAiring(6, 1)])
        let behindRows = AiringTimelineBuilder.rows(for: record, entries: [series], query: query, now: now)
        #expect(behindRows[1].kind == .exact(show: behind, airStamp: jst(6, 1), dateAssessment: .agrees))
        #expect(behindRows[2].kind == .expected(nil))
        #expect(behindRows[2].day == next.airDate?.date(in: query.calendar))
    }

    @Test func rangeStopsAtTheBackLimitAndReachesAWeekAhead() throws {
        let series = LibraryEntryIdentity(entryType: .series, tmdbID: 40)
        let query = makeQuery([series])
        let old = TMDbNextEpisodeSchedule(
            seasonNumber: 1, airDate: .init(year: 2026, month: 8, day: 1), episodeNumber: 1)
        let recent = TMDbNextEpisodeSchedule(
            seasonNumber: 1, airDate: .init(year: 2026, month: 11, day: 28), episodeNumber: 2
        )
        let record = AiringTimelineShowRecord(
            seriesID: 40, fetchedAt: jst(5, 12),
            details: .init(
                schedule: .init(firstAirDate: nil, nextEpisode: nil, lastEpisode: recent, seasonAirDates: [:]),
                externalIDs: .init(tvdbID: nil, imdbID: nil)
            ),
            seasonNumbers: [1], episodes: [old, recent]
        )

        let content = AiringTimelineBuilder.content(records: [40: record], query: query, now: jst(5, 12))
        let calendar = query.calendar
        #expect(content.days.map(\.date) == [try #require(recent.airDate?.date(in: calendar))])
        #expect(content.stripDays.first == recent.airDate?.date(in: calendar))
        #expect(content.stripDays.last == calendar.date(byAdding: .day, value: 6, to: query.today))
    }

    @Test func openingDaysReachTheRowsThatOpenTheList() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let today = calendar.startOfDay(for: jst(5, 12))
        let entry = LibraryEntryIdentity(entryType: .series, tmdbID: 40)
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today)! }
        /// Days by offset from today, with their row counts.
        func content(_ rowsByDay: KeyValuePairs<Int, Int>) -> AiringTimelineContent {
            let days = rowsByDay.map { offset, count in
                AiringTimelineDay(
                    date: day(offset),
                    rows: (0..<count).map { number in
                        AiringTimelineRow(
                            seriesID: number, entryID: entry, day: day(offset), episode: nil, kind: .aired)
                    })
            }
            return AiringTimelineContent(today: today, days: days, stripDays: [])
        }

        #expect(content([:]).openingDays(calendar: calendar) == day(-1)...day(8))
        #expect(content([-3: 1, 2: 1]).openingDays(calendar: calendar) == day(-1)...day(8))
        // Few airings: rows weeks ahead open the list, after this week's.
        #expect(content([-3: 1, 2: 1, 12: 1]).openingDays(calendar: calendar) == day(-1)...day(12))
        #expect(content([-1: 1, 20: 1]).openingDays(calendar: calendar) == day(-1)...day(20))
        // A full screen of rows ends the range.
        #expect(content([2: 5, 5: 5, 12: 1]).openingDays(calendar: calendar) == day(-1)...day(8))
    }

    @Test @MainActor func onlyLiveTimelineResponsesUpdateLibraryAndDetailsLeavesCacheAlone() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = AiringTimelineCache(directory: directory)
        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
        store.language = .chinese
        let client = localizedBroadcastClient()
        let fetcher = InfoFetcher(apiKey: "test", httpClient: client, configuration: .default)
        store.infoFetcher = fetcher
        let (parent, season) = try makeBroadcastSeason(in: store.repository)
        try store.refreshLibrary()
        let query = store.airingTimelineQuery(entries: store.airingTimelineEntries)
        let session = EntryDetailSession(
            entry: season, repository: store.repository,
            broadcastEligibilityChecker: .init(infoFetcher: fetcher, language: .chinese))
        session.model.prepare(for: season, language: .chinese)
        let timeline = AiringTimelineStore(cache: cache, isEnabled: true)
        timeline.metadataLibrary = { store }
        await timeline.open(query: query, fetcher: fetcher)
        #expect(parent.name == "新标题")
        #expect(parent.detail?.overview == "全剧简介")
        #expect(!parent.onDisplay)
        #expect(session.model.displayTitle == "新标题")
        #expect(session.model.overviewText == "本季简介")
        #expect(session.model.statCards.first { $0.kind == .episodes }?.value == "12")
        #expect(season.detail?.overview == "本季简介")
        let requests = await client.requests
        #expect(requests.count == 1)
        #expect(requests.first?.url.queryValue(named: "append_to_response") == "external_ids,season/2")
        // The disk write is asynchronous. A new Timeline should reuse it, without
        // replaying the series title or the old count over a later library edit.
        for _ in 0..<200 {
            if await cache.records(seriesIDs: [42])[42] != nil { break }
            try await Task.sleep(for: .milliseconds(1))
        }
        let records = await cache.records(seriesIDs: [42])
        let warm = try #require(records[42])
        #expect(warm.details.metadata == nil)
        parent.name = "Later title"
        season.detail?.episodeCount = 14
        try store.repository.save()
        let reopened = AiringTimelineStore(cache: cache, isEnabled: true)
        reopened.metadataLibrary = { store }
        await reopened.open(query: query, fetcher: fetcher)
        #expect(await client.requests.count == 1)
        #expect(parent.name == "Later title")
        #expect(season.detail?.episodeCount == 14)

        await session.refreshEpisodeCountsIfEligible(language: .chinese)
        #expect(await client.requests.count == 2)
        #expect(parent.name == "新标题")
        #expect(season.detail?.episodeCount == 12)
        let afterDetails = await cache.records(seriesIDs: [42])
        #expect(afterDetails[42] == warm)

        let revision = store.backgroundWriteRevision
        await reopened.refresh(seriesID: 42)
        #expect(await client.requests.count == 3)
        #expect(store.backgroundWriteRevision == revision)
    }

    @Test func onlyRecordsWithUpcomingDatesGoStaleWithinAWeek() {
        let now = jst(5, 12)
        let today = TMDbCalendarDate(year: 2026, month: 12, day: 5)
        func record(next: TMDbCalendarDate?, age: TimeInterval, tvMazeAge: TimeInterval?) -> AiringTimelineShowRecord {
            AiringTimelineShowRecord(
                seriesID: 1, fetchedAt: now.addingTimeInterval(-age),
                details: .init(
                    schedule: .init(
                        firstAirDate: nil, nextEpisode: next.map { .init(seasonNumber: 1, airDate: $0) },
                        seasonAirDates: [:]
                    ),
                    externalIDs: .init(tvdbID: nil, imdbID: nil)
                ),
                seasonNumbers: [1], episodes: [],
                tvMaze: tvMazeAge.map { .init(show: nil, fetchedAt: now.addingTimeInterval(-$0), episodes: []) }
            )
        }
        let hour: TimeInterval = 60 * 60
        let upcoming = TMDbCalendarDate(year: 2026, month: 12, day: 12)

        #expect(!record(next: upcoming, age: 11 * hour, tvMazeAge: 11 * hour).tmdbNeedsRefetch(now: now, today: today))
        #expect(record(next: upcoming, age: 13 * hour, tvMazeAge: nil).tmdbNeedsRefetch(now: now, today: today))
        #expect(!record(next: nil, age: 13 * hour, tvMazeAge: nil).tmdbNeedsRefetch(now: now, today: today))
        #expect(record(next: nil, age: 8 * 24 * hour, tvMazeAge: nil).tmdbNeedsRefetch(now: now, today: today))
        // A fresh record in another language refetches for its text.
        var japanese = record(next: nil, age: 0, tvMazeAge: nil)
        japanese.languageCode = Language.japanese.rawValue
        #expect(!japanese.tmdbNeedsRefetch(now: now, today: today, language: .japanese))
        #expect(japanese.tmdbNeedsRefetch(now: now, today: today, language: .chinese))

        #expect(record(next: upcoming, age: 0, tvMazeAge: nil).tvMazeIsStale(now: now, today: today))
        #expect(record(next: upcoming, age: 0, tvMazeAge: 13 * hour).tvMazeIsStale(now: now, today: today))
        #expect(!record(next: nil, age: 0, tvMazeAge: 30 * 24 * hour).tvMazeIsStale(now: now, today: today))
    }

    @Test func watchedActionGuardsAgainstWritingIntoTheWrongSeasonOrClamping() {
        let episode = TMDbNextEpisodeSchedule(seasonNumber: 2, airDate: nil, episodeNumber: 10)

        #expect(
            AiringTimelineWatchedAction(
                entryType: .season(seasonNumber: 1, parentSeriesID: 40), episode: episode, current: 8, limit: nil
            ) == nil
        )
        #expect(AiringTimelineWatchedAction(entryType: .series, episode: episode, current: 8, limit: 9) == nil)
        #expect(
            AiringTimelineWatchedAction(entryType: .series, episode: episode, current: 8, limit: nil)
                == .mark(episode: 10))
        #expect(
            AiringTimelineWatchedAction(entryType: .series, episode: episode, current: 10, limit: 10)
                == .undo(episode: 9))
        #expect(AiringTimelineWatchedAction(entryType: .series, episode: episode, current: 11, limit: 12) == .watched)
    }

    @Test func cancelledRequestsStopCoveringTheirShows() {
        let scrolledPast = UUID()
        let settled = UUID()
        var requests = AiringTimelineRequests()
        requests.claim(40, operation: scrolledPast, language: .english)

        #expect(requests.covers(40, language: .english, cancelled: []))
        #expect(!requests.covers(40, language: .japanese, cancelled: []))
        // The next pass requests the show again rather than waiting on a request that ends empty.
        #expect(!requests.covers(40, language: .english, cancelled: [scrolledPast]))

        requests.claim(40, operation: settled, language: .english)
        requests.release(40, operation: scrolledPast)
        #expect(requests.covers(40, language: .english, cancelled: [scrolledPast]))
        requests.release(40, operation: settled)
        #expect(requests.isEmpty)

        // A cancelled pass that never sent some jobs still frees them when it ends.
        requests.claim(40, operation: scrolledPast)
        requests.claim(41, operation: scrolledPast)
        requests.claim(42, operation: settled)
        let released = requests.releaseAll(operation: scrolledPast)
        #expect(released)
        #expect(requests.seriesIDs == [42])
    }

    @Test func cancelledWaitsTakeNoTVMazeSlots() async throws {
        let pacer = TVMazeRequestPacer()
        try await pacer.wait()
        await withTaskGroup(of: Void.self) { group in
            group.cancelAll()
            group.addTask {
                for _ in 0..<6 { try? await pacer.wait() }
            }
        }

        // The next slot is 0.5 s out; six cancelled reservations would push it past 3 s.
        let elapsed = try await ContinuousClock().measure { try await pacer.wait() }
        #expect(elapsed < .seconds(1.5))
    }
}

/// December 2026 in Tokyo.
fileprivate func jst(_ day: Int, _ hour: Int) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
    return calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
}

fileprivate func jstAiring(_ day: Int, _ hour: Int) -> TVMazeNextEpisodeAiring {
    TVMazeNextEpisodeAiring(seasonNumber: 4, episodeNumber: 900 + day, airStamp: jst(day, hour))
}

fileprivate func makeQuery(_ candidates: Set<LibraryEntryIdentity>) -> AiringTimelineQuery {
    AiringTimelineQuery(
        candidates: candidates, language: .english, fetcherID: ObjectIdentifier(InfoFetcher.self),
        now: jst(5, 12), timeZone: TimeZone(identifier: "Asia/Tokyo")!
    )
}
