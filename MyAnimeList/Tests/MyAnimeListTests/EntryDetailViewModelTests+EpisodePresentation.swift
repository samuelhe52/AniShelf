//
//  EntryDetailViewModelTests+EpisodePresentation.swift
//  MyAnimeListTests
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/7/31.
//

import Foundation
import SwiftData
import TMDb
import Testing

@testable import DataProvider
@testable import MyAnimeList

extension EntryDetailViewModelTests {
    @Test func testEpisodePresentationMarksWatchedEpisodesFromContiguousProgress() {
        #expect(
            EntryDetailEpisodePresentation.isEpisodeWatched(
                1,
                inSeason: 1,
                watchStatus: .watching,
                summary: AnimeEntryEpisodeProgressSummary(
                    seasonNumber: 1,
                    watchedThroughEpisode: 3,
                    episodeCount: 12,
                    updatedAt: .distantPast
                )
            )
        )
        #expect(
            EntryDetailEpisodePresentation.isEpisodeWatched(
                3,
                inSeason: 1,
                watchStatus: .watching,
                summary: AnimeEntryEpisodeProgressSummary(
                    seasonNumber: 1,
                    watchedThroughEpisode: 3,
                    episodeCount: 12,
                    updatedAt: .distantPast
                )
            )
        )
        #expect(
            !EntryDetailEpisodePresentation.isEpisodeWatched(
                4,
                inSeason: 1,
                watchStatus: .watching,
                summary: AnimeEntryEpisodeProgressSummary(
                    seasonNumber: 1,
                    watchedThroughEpisode: 3,
                    episodeCount: 12,
                    updatedAt: .distantPast
                )
            )
        )
    }

    @Test func testEpisodePresentationIgnoresNonTrackableProgress() {
        #expect(
            !EntryDetailEpisodePresentation.isEpisodeWatched(
                1,
                inSeason: 1,
                watchStatus: .watching,
                summary: AnimeEntryEpisodeProgressSummary(
                    seasonNumber: 1,
                    watchedThroughEpisode: 0,
                    episodeCount: 12,
                    updatedAt: .distantPast
                )
            )
        )
        #expect(
            !EntryDetailEpisodePresentation.isEpisodeWatched(
                1,
                inSeason: 0,
                watchStatus: .watching,
                summary: AnimeEntryEpisodeProgressSummary(
                    seasonNumber: 0,
                    watchedThroughEpisode: 3,
                    episodeCount: 12,
                    updatedAt: .distantPast
                )
            )
        )
    }

    @Test func testEpisodePresentationStopsAtWatchedThroughEpisode() {
        #expect(
            EntryDetailEpisodePresentation.isEpisodeWatched(
                4,
                inSeason: 1,
                watchStatus: .watching,
                summary: AnimeEntryEpisodeProgressSummary(
                    seasonNumber: 1,
                    watchedThroughEpisode: 4,
                    episodeCount: 4,
                    updatedAt: .distantPast
                )
            )
        )
        #expect(
            !EntryDetailEpisodePresentation.isEpisodeWatched(
                5,
                inSeason: 1,
                watchStatus: .watching,
                summary: AnimeEntryEpisodeProgressSummary(
                    seasonNumber: 1,
                    watchedThroughEpisode: 4,
                    episodeCount: 4,
                    updatedAt: .distantPast
                )
            )
        )
    }

    @Test func testEpisodePresentationMarksProgressForWatchingWatchedAndDroppedStatuses() {
        let summary = AnimeEntryEpisodeProgressSummary(
            seasonNumber: 1,
            watchedThroughEpisode: 4,
            episodeCount: 12,
            updatedAt: .distantPast
        )

        #expect(
            !EntryDetailEpisodePresentation.isEpisodeWatched(
                1,
                inSeason: 1,
                watchStatus: .planToWatch,
                summary: summary
            )
        )
        #expect(
            EntryDetailEpisodePresentation.isEpisodeWatched(
                1,
                inSeason: 1,
                watchStatus: .watching,
                summary: summary
            )
        )
        #expect(
            EntryDetailEpisodePresentation.isEpisodeWatched(
                1,
                inSeason: 1,
                watchStatus: .watched,
                summary: summary
            )
        )
        #expect(
            EntryDetailEpisodePresentation.isEpisodeWatched(
                1,
                inSeason: 1,
                watchStatus: .dropped,
                summary: summary
            )
        )
    }
}

#if os(iOS)
    extension EntryDetailViewModelTests {
        @Test @MainActor func landscapePanelFullyRevealsTheEditorAboveTheKeyboard() {
            let travel = LandscapePanelMetrics.travel(in: 76)
            #expect(travel > 0)
            #expect(LandscapePanelMetrics.reveal(at: 0, travel: travel) == 0)
            #expect(LandscapePanelMetrics.reveal(at: travel, travel: travel) == 1)
        }

        @Test @MainActor func landscapeSummaryShowsOnlyAvailableShortcuts() {
            let movie = AnimeEntry(name: "Film", type: .movie, tmdbID: 1)
            #expect(LandscapeSummary(entry: movie, tracksEpisodes: true) == nil)
            movie.detail = AnimeEntryDetail(language: Language.english.rawValue, title: "Film", runtimeMinutes: 102)
            let runtime = LandscapeSummary(entry: movie, tracksEpisodes: false)
            #expect(runtime == .runtime(minutes: 102))
            #expect(runtime?.destination == .overview)

            let season = AnimeEntry(
                name: "Season", type: .season(seasonNumber: 1, parentSeriesID: 2), tmdbID: 3,
                detail: AnimeEntryDetail(language: Language.english.rawValue, title: "Season", episodeCount: 12)
            )
            season.setWatchStatus(.watching)
            season.applyEpisodeProgressSnapshot(seasonNumber: 1, watchedThroughEpisode: 4)
            let count = LandscapeSummary(entry: season, tracksEpisodes: false)
            #expect(count == .episodes(.total(episodeCount: 12)))
            #expect(count?.destination == .trackingSection)
            let progress = LandscapeSummary(entry: season, tracksEpisodes: true)
            #expect(progress == .episodes(.progress(watched: 4, episodeCount: 12)))
            #expect(progress?.destination == .trackingSection)

            season.detail?.episodeCount = 0
            #expect(LandscapeSummary(entry: season, tracksEpisodes: false) == nil)
            let unknownLength = LandscapeSummary(entry: season, tracksEpisodes: true)
            #expect(unknownLength == .episodes(.progress(watched: 4, episodeCount: nil)))
            #expect(unknownLength?.destination == .trackingSection)
        }

        @Test @MainActor func landscapeSummaryOpensTrackingForCombinedSeriesProgress() {
            let seasons = [0, 1, 2, 3].map {
                AnimeEntrySeasonSummary(id: 100 + $0, seasonNumber: $0, title: "Season \($0)", episodeCount: 12)
            }
            let entry = AnimeEntry(
                name: "Series", type: .series, tmdbID: 4,
                detail: AnimeEntryDetail(
                    language: Language.english.rawValue, title: "Series", episodeCount: 36, seasons: seasons)
            )
            entry.setWatchStatus(.watching)
            entry.applyEpisodeProgressSnapshot(seasonNumber: 1, watchedThroughEpisode: 12)
            entry.applyEpisodeProgressSnapshot(seasonNumber: 3, watchedThroughEpisode: 2)
            let progress = LandscapeSummary(entry: entry, tracksEpisodes: true)
            #expect(progress == .episodes(.progress(watched: 14, episodeCount: 36)))
            #expect(progress?.destination == .trackingSection)
        }
    }
#endif
