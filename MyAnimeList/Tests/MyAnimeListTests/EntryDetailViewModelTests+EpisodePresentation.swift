//
//  EntryDetailViewModelTests+EpisodePresentation.swift
//  MyAnimeListTests
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/7/31.
//

import Foundation
import SwiftData
import SwiftUI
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
        @Test @MainActor func expandedDetailUsesTheWindowAndItsLocalDivision() {
            // Bars can leave less height than width in a tall window.
            let tall = CGSize(width: 821, height: 800)
            let insets = EdgeInsets(top: 82, leading: 0, bottom: 34, trailing: 0)
            #expect(ExpandedDetailLayout(size: tall, insets: insets) == .portrait(columns: true))
            let small = CGSize(width: 669, height: 835)
            let portrait = ExpandedDetailLayout(size: small)
            #expect(portrait == .portrait(columns: false))
            let horizontal = CGRect(x: 0, y: 373.5, width: 669, height: 40)
            let tabletop = ExpandedDetailLayout(size: small, division: horizontal)
            #expect(tabletop == .portrait(columns: false, tabletopDivision: horizontal))
            #expect(portrait.changesPosture(from: tabletop))
            #expect(tabletop.changesPosture(from: portrait))

            let wide = CGSize(width: 867, height: 611)
            let landscape = ExpandedDetailLayout(size: wide)
            #expect(landscape == .landscape(bookDivision: nil))
            #expect(!landscape.changesPosture(from: portrait))
            // The side toolbar already shifts the division in local coordinates.
            for x in [371.5, 455.5] {
                let vertical = CGRect(x: x, y: -24, width: 40, height: 669)
                let book = ExpandedDetailLayout(size: wide, division: vertical)
                #expect(book == .landscape(bookDivision: vertical))
                #expect(landscape.changesPosture(from: book))
                #expect(book.changesPosture(from: landscape))
                #expect(!book.changesPosture(from: tabletop))
            }
            #expect(ExpandedDetailLayout(size: wide, division: horizontal.offsetBy(dx: 0, dy: 600)) == landscape)
        }

        @Test @MainActor func landscapePanelFullyRevealsTheEditorAboveTheKeyboard() {
            for metrics in [LandscapePanelMetrics.compact, .expanded] {
                let travel = metrics.travel(in: metrics.barHeight + metrics.bottomInset - 8)
                #expect(travel == 16)
                #expect(LandscapePanelMetrics.reveal(at: 0, travel: travel) == 0)
                #expect(LandscapePanelMetrics.reveal(at: travel, travel: travel) == 1)
            }
        }

        @Test @MainActor func fullScreenPullDownMustStartOnTheRestingBar() {
            let expanded = LandscapePanelMetrics.expanded
            let top = expanded.travel(in: 898)
            #expect(!expanded.acceptsPullDown(at: top - 1, travel: top))
            #expect(expanded.acceptsPullDown(at: top + expanded.barHeight / 2, travel: top))
            #expect(!expanded.acceptsPullDown(at: top + expanded.barHeight + 1, travel: top))
            #expect(LandscapePanelMetrics.compact.acceptsPullDown(at: 20, travel: 240))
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
