//
//  AiringTimelineTests.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/5.
//

import DataProvider
import Foundation
import Testing

@testable import MyAnimeList

struct AiringTimelineTests {
    @Test func intersectsEligibleEntriesByParentSeriesAndChoosesTheAiringSeason() {
        let movie = LibraryEntryIdentity(entryType: .movie, tmdbID: 40)
        let series = LibraryEntryIdentity(entryType: .series, tmdbID: 40)
        let other = LibraryEntryIdentity(entryType: .series, tmdbID: 80)
        let seasonTwo = LibraryEntryIdentity(entryType: .season(seasonNumber: 2, parentSeriesID: 40), tmdbID: 42)
        let seasonThree = LibraryEntryIdentity(entryType: .season(seasonNumber: 3, parentSeriesID: 40), tmdbID: 43)
        let entries: [(LibraryEntryIdentity, AnimeEntry.WatchStatus)] = [
            (movie, .watching), (series, .watching), (other, .planToWatch), (seasonTwo, .planToWatch),
            (seasonThree, .watching),
            (.init(entryType: .series, tmdbID: 50), .dropped),
            (.init(entryType: .series, tmdbID: 60), .watched)
        ]
        let query = AiringTimelineQuery(
            window: .init(now: .now, historyDays: 0),
            candidates: Set(entries.compactMap { AiringTimelineQuery.candidate(identity: $0.0, status: $0.1) }),
            language: .english,
            fetcherID: ObjectIdentifier(InfoFetcher.self)
        )

        let matches = query.matches(seriesIDs: [40, 50, 60])
        #expect(Set(matches.keys) == [40])
        #expect(Set(matches[40, default: []]) == [series, seasonTwo, seasonThree])
        #expect(AiringTimelineQuery.entry(in: matches[40, default: []], airingSeason: 2) == seasonTwo)
        #expect(AiringTimelineQuery.entry(in: matches[40, default: []], airingSeason: 4) == seasonThree)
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

    @Test func historyIncludesTodayThroughTheLastEpisodeThatAired() throws {
        let day = TMDbCalendarDate(year: 2026, month: 12, day: 5)
        let yesterday = TMDbCalendarDate(year: 2026, month: 12, day: 4)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let window = AiringTimelineWindow(
            now: try #require(day.date(in: calendar)), historyDays: 3, timeZone: calendar.timeZone
        )
        let last = TMDbNextEpisodeSchedule(seasonNumber: 2, airDate: day, episodeNumber: 10)
        let past = TMDbNextEpisodeSchedule(seasonNumber: 2, airDate: day, episodeNumber: 9)
        let upcoming = TMDbNextEpisodeSchedule(seasonNumber: 2, airDate: day, episodeNumber: 11)
        let otherSeason = TMDbNextEpisodeSchedule(seasonNumber: 3, airDate: day, episodeNumber: 1)
        let previousDay = TMDbNextEpisodeSchedule(seasonNumber: 2, airDate: yesterday, episodeNumber: 8)

        #expect(window.airedHistoryDay(for: last, lastEpisode: last) == window.today)
        #expect(window.airedHistoryDay(for: past, lastEpisode: last) == window.today)
        #expect(window.airedHistoryDay(for: upcoming, lastEpisode: last) == nil)
        #expect(window.airedHistoryDay(for: otherSeason, lastEpisode: last) == nil)
        #expect(window.airedHistoryDay(for: past, lastEpisode: previousDay) == nil)
        #expect(window.airedHistoryDay(for: previousDay, lastEpisode: nil) == yesterday.date(in: window.calendar))
    }

    @Test func discoverIncludesOneExtraDayAtEachEnd() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let day = TMDbCalendarDate(year: 2026, month: 12, day: 5)
        let window = AiringTimelineWindow(
            now: try #require(day.date(in: calendar)), historyDays: 3, timeZone: calendar.timeZone
        )

        #expect(TMDbCalendarDate(window.discoverRange.lowerBound, in: calendar) == .init(year: 2026, month: 12, day: 1))
        #expect(
            TMDbCalendarDate(window.discoverRange.upperBound, in: calendar) == .init(year: 2026, month: 12, day: 12))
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
}
