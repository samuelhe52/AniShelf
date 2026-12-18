//
//  EntryDetailViewModelTests+SeasonEpisodes.swift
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
    @Test @MainActor func testOnlyManuallyChangedSeasonsReloadTheirEpisodeLists() async throws {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let first = AnimeEntrySeasonSummary(id: 43, seasonNumber: 1, title: "First", episodeCount: 188)
        let second = AnimeEntrySeasonSummary(id: 44, seasonNumber: 2, title: "Second", episodeCount: 1)
        let detail = AnimeEntryDetail(
            language: Language.english.rawValue, title: "Series", episodeCount: 189, seasons: [first, second]
        )
        let entry = AnimeEntry(name: "Series", type: .series, tmdbID: 42, detail: detail)
        try repository.newEntry(entry)
        let session = EntryDetailSession(entry: entry, repository: repository)
        session.model.prepare(for: entry, language: .english)
        let provider = DelayedLanguageSeasonEpisodeLoader()
        let fetch: SeriesSeasonEpisodeLoader.FetchEpisodes = { seriesID, seasonNumber, language in
            try await provider.load(seriesID: seriesID, seasonNumber: seasonNumber, language: language)
        }
        let firstList = SeriesSeasonEpisodeLoader(fetchEpisodes: fetch)
        let secondList = SeriesSeasonEpisodeLoader(fetchEpisodes: fetch)
        @MainActor func loadExpandedLists() async throws {
            for (summary, list) in [(first, firstList), (second, secondList)] {
                let card = try #require(session.model.seasonCards.first { $0.id == summary.id })
                await list.load(
                    requestKey: card.episodesRequestKey(seriesTMDbID: entry.tmdbID, language: .english),
                    seriesTMDbID: entry.tmdbID, seasonNumber: card.seasonNumber, language: .english
                )
            }
        }
        try await loadExpandedLists()
        #expect(await provider.requestCount == 2)
        let schedule = TMDbSeriesBroadcastDetails(
            schedule: .init(firstAirDate: nil, nextEpisode: nil, seasonAirDates: [:]),
            externalIDs: .init(tvdbID: nil, imdbID: nil), episodeCount: 190, seasonEpisodeCounts: [2: 2])
        try repository.applyBroadcast([(BroadcastMetadataTarget(entry), schedule)], language: .english)
        #expect(second.episodeCount == 2)
        try await loadExpandedLists()
        #expect(await provider.requestCount == 2)

        second.episodeCount = 12
        detail.episodeCount = 200
        session.applyManualRefresh(language: .english)
        try await loadExpandedLists()
        #expect(await provider.requestCount == 3)
        #expect(!session.model.collapseSeriesSeasonsByDefault)

        // An automatic update must keep the revision set by the last manual reload.
        second.episodeCount = 13
        session.model.refreshDisplayedDetail(for: entry, language: .english)
        try await loadExpandedLists()
        #expect(await provider.requestCount == 3)
        #expect(!session.model.collapseSeriesSeasonsByDefault)

        detail.overview = "Unrelated correction"
        session.applyManualRefresh(language: .english)
        try await loadExpandedLists()
        #expect(await provider.requestCount == 3)

        first.title = "Renamed"
        session.applyManualRefresh(language: .english)
        try await loadExpandedLists()
        #expect(await provider.requestCount == 4)
    }

    @Test @MainActor func testSeasonEpisodeLoaderRestartsAfterCancellation() async {
        let loader = RetryingSeasonEpisodeLoader()
        let viewModel = SeriesSeasonEpisodeLoader { seriesID, seasonNumber, language in
            try await loader.load(
                seriesID: seriesID,
                seasonNumber: seasonNumber,
                language: language
            )
        }

        let cancelledLoad = Task { @MainActor in
            await viewModel.load(
                requestKey: "1429-1-en-US",
                seriesTMDbID: 1429,
                seasonNumber: 1,
                language: .english
            )
        }
        while await loader.requestCount == 0 {
            await Task.yield()
        }
        cancelledLoad.cancel()
        await cancelledLoad.value

        #expect(!viewModel.isLoading)
        #expect(!viewModel.loadFailed)

        await viewModel.load(
            requestKey: "1429-1-en-US",
            seriesTMDbID: 1429,
            seasonNumber: 1,
            language: .english
        )

        #expect(await loader.requestCount == 2)
        #expect(viewModel.episodes.map(\.title) == ["1. Retried episode"])
        #expect(viewModel.loadedRequestKey == "1429-1-en-US")
        #expect(!viewModel.isLoading)
    }

    @Test @MainActor func testOlderSeasonEpisodeLoadCannotOverwriteNewerLanguage() async {
        let loader = DelayedLanguageSeasonEpisodeLoader()
        let viewModel = SeriesSeasonEpisodeLoader { seriesID, seasonNumber, language in
            try await loader.load(
                seriesID: seriesID,
                seasonNumber: seasonNumber,
                language: language
            )
        }

        let olderLoad = Task { @MainActor in
            await viewModel.load(
                requestKey: "1429-1-ja-JP",
                seriesTMDbID: 1429,
                seasonNumber: 1,
                language: .japanese
            )
        }
        while await loader.requestCount == 0 {
            await Task.yield()
        }
        await viewModel.load(
            requestKey: "1429-1-en-US",
            seriesTMDbID: 1429,
            seasonNumber: 1,
            language: .english
        )
        await olderLoad.value

        #expect(viewModel.episodes.map(\.title) == ["1. English episode"])
        #expect(viewModel.loadedRequestKey == "1429-1-en-US")
        #expect(!viewModel.isLoading)
        #expect(!viewModel.loadFailed)
    }

    @Test @MainActor func testSeasonEpisodeURLCancellationIsSilentAndRetryable() async {
        let loader = URLCancelledSeasonEpisodeLoader()
        let viewModel = SeriesSeasonEpisodeLoader { seriesID, seasonNumber, language in
            try await loader.load(
                seriesID: seriesID,
                seasonNumber: seasonNumber,
                language: language
            )
        }

        await viewModel.load(
            requestKey: "1429-1-en-US",
            seriesTMDbID: 1429,
            seasonNumber: 1,
            language: .english
        )

        #expect(!viewModel.isLoading)
        #expect(!viewModel.loadFailed)

        await viewModel.load(
            requestKey: "1429-1-en-US",
            seriesTMDbID: 1429,
            seasonNumber: 1,
            language: .english
        )

        #expect(await loader.requestCount == 2)
        #expect(viewModel.episodes.map(\.title) == ["1. Retried episode"])
        #expect(!viewModel.isLoading)
        #expect(!viewModel.loadFailed)
    }

}
