//
//  EntryDetailViewModelTests+Loading.swift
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
    @Test @MainActor func testFinishedMovieWithoutLogoSkipsRequestsAcrossSessions() async throws {
        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
        let entry = AnimeEntry(
            name: "Movie", type: .movie, tmdbID: 804,
            detail: .init(language: Language.english.rawValue, title: "Movie", status: "Released")
        )
        try store.repository.newEntry(entry)
        let original = entry.detail
        let loader = FailingEntryDetailLoader()
        for _ in 0..<2 {
            let session = EntryDetailSession(
                entry: entry, repository: store.repository,
                broadcastEligibilityChecker: TMDbBroadcastEligibilityChecker { _ in
                    Issue.record("A movie must not request a schedule")
                    throw EntryDetailLoaderError()
                },
                detailInfoLoader: { type, id, language in
                    try await loader.load(entryType: type, tmdbID: id, language: language)
                }
            )
            await session.loadDetails(language: .english) {}
            #expect(session.model.displayTitle == "Movie")
            #expect(session.model.logoImage == nil)
            #expect(session.model.loadError == nil)
        }
        #expect(await loader.requestCount == 0)
        #expect(entry.detail === original)
    }

    @Test @MainActor func testLanguageSwitchUpdatesMovieAndLibraryWithoutTranslations() async throws {
        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
        let entry = AnimeEntry(
            name: "映画", nameTranslations: ["ja-JP": "映画"], overview: "あらすじ",
            type: .movie, tmdbID: 550,
            detail: .init(language: Language.japanese.rawValue, title: "映画", overview: "あらすじ")
        )
        try store.repository.newEntry(entry)
        let scope = LibraryBrowseScope(store: store)
        scope.filters = []
        #expect(scope.displayItems.first?.snapshot.title == "映画")
        let client = RecordingTMDbHTTPClient { request in
            HTTPResponse(data: libraryMetadataRefreshFixtureData(for: request.url.path))
        }
        let model = EntryDetailViewModel(
            repository: store.repository,
            infoFetcher: InfoFetcher(apiKey: "test-key", httpClient: client, configuration: .default)
        )
        await model.load(for: entry, language: .japanese)
        await model.load(for: entry, language: .english)
        await model.load(for: entry, language: .english)

        #expect(model.loadError == nil)
        #expect(model.displayTitle == "Fight Club")
        #expect(scope.displayItems.first?.snapshot.title == "Fight Club")
        #expect(entry.detail?.language == Language.english.rawValue)
        #expect(entry.overview?.hasPrefix("A ticking-time-bomb") == true)
        #expect(entry.overview == model.overviewText)
        #expect(entry.nameTranslations == ["ja-JP": "映画"])
        let requests = await client.requests
        #expect(
            requests.map(\.url.path).sorted() == [
                "/3/configuration", "/3/movie/550", "/3/movie/550/credits", "/3/movie/550/images"
            ])
        #expect(requests.allSatisfy { $0.url.queryValue(named: "append_to_response") == nil })
    }

    @Test @MainActor func testDetailLoadKeepsKnownTranslationWhenProviderFallsBack() async throws {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let entry = AnimeEntry(
            name: "作品", nameTranslations: ["ja-JP": "作品", "en-US": "Series"],
            overview: "あらすじ", overviewTranslations: ["en-US": "Synopsis"],
            type: .series, tmdbID: 42, originalLanguageCode: "ja"
        )
        try repository.newEntry(entry)
        let model = EntryDetailViewModel(repository: repository) { _, _, language in
            AnimeEntryDetailDTO(language: language.rawValue, title: "作品", overview: nil)
        }

        await model.load(for: entry, language: .english)

        #expect(model.loadError == nil)
        #expect(model.displayTitle == "Series")
        #expect(model.overviewText == "Synopsis")
        #expect(entry.name == "Series")
        #expect(entry.overview == "Synopsis")
        #expect(entry.nameTranslations == ["ja-JP": "作品", "en-US": "Series"])
        #expect(entry.overviewTranslations == ["en-US": "Synopsis"])
    }

    @Test @MainActor func testLanguageSwitchUpdatesHiddenParentAndBothOpenSeasonTitles() async throws {
        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
        let parent = AnimeEntry(name: "作品", type: .series, tmdbID: 42)
        parent.setDisplayState(false)
        let first = AnimeEntry(
            name: "第一期", type: .season(seasonNumber: 1, parentSeriesID: 42), tmdbID: 101,
            detail: .init(language: Language.japanese.rawValue, title: "作品", subtitle: "第一期")
        )
        let second = AnimeEntry(
            name: "第二期", type: .season(seasonNumber: 2, parentSeriesID: 42), tmdbID: 102,
            detail: .init(language: Language.japanese.rawValue, title: "作品", subtitle: "第二期")
        )
        first.parentSeriesEntry = parent
        second.parentSeriesEntry = parent
        store.repository.insert(first)
        store.repository.insert(second)
        try store.repository.newEntry(parent)
        let siblingDetail = first.detail
        let client = SeasonRefreshFixture.client()
        let sibling = EntryDetailViewModel(repository: store.repository)
        let model = EntryDetailViewModel(
            repository: store.repository,
            infoFetcher: InfoFetcher(apiKey: "test-key", httpClient: client, configuration: .default)
        )
        sibling.prepare(for: first, language: .japanese)
        model.prepare(for: second, language: .japanese)
        #expect(sibling.displayTitle == "作品")
        await model.load(for: second, language: .english)
        #expect(model.loadError == nil)
        #expect(model.displayTitle == "Series")
        #expect(model.subtitleText == "Second season")
        #expect(second.name == "Second season")
        #expect(parent.overview == "Series plot")
        #expect(second.overview == "Season plot")
        #expect(model.overviewText == "Season plot")
        #expect(second.displayName == "Series")
        #expect(!parent.onDisplay)
        #expect(parent.detail == nil)
        #expect(sibling.displayTitle == "Series")
        #expect(sibling.subtitleText == "第一期")
        #expect(first.detail === siblingDetail)
        #expect(first.detail?.title == "作品")
        let requests = await client.requests
        #expect(
            requests.map(\.url.path).sorted() == [
                "/3/configuration", "/3/tv/42", "/3/tv/42/images", "/3/tv/42/season/2",
                "/3/tv/42/season/2/aggregate_credits"
            ])
        #expect(requests.allSatisfy { $0.url.queryValue(named: "append_to_response") == nil })
    }

    @Test @MainActor func testSecondModelAppliesResponseAnotherModelAlreadySaved() async throws {
        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
        let entry = AnimeEntry(
            name: "Movie", type: .movie, tmdbID: 805,
            detail: AnimeEntryDetail(language: Language.japanese.rawValue, title: "Old", runtimeMinutes: 90)
        )
        try store.repository.newEntry(entry)
        let loader: EntryDetailInfoLoader = { _, _, language in
            AnimeEntryDetailDTO(language: language.rawValue, title: "New", runtimeMinutes: 95)
        }
        // Two inspectors show the same cached entry, then both change languages.
        let first = EntryDetailViewModel(repository: store.repository, detailInfoLoader: loader)
        let second = EntryDetailViewModel(repository: store.repository, detailInfoLoader: loader)
        first.prepare(for: entry, language: .english)
        second.prepare(for: entry, language: .english)

        await first.load(for: entry, language: .english)
        await second.load(for: entry, language: .english)

        #expect(entry.detail?.title == "New")
        #expect(first.displayTitle == "New")
        #expect(second.displayTitle == "New")
    }

    @Test @MainActor func testEntryDetailUsesCachedSameLanguageDetailWhenLogoIsPresent() async {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let httpClient = RecordingTMDbHTTPClient { _ in
            HTTPResponse(statusCode: 500, data: Data())
        }
        let fetcher = InfoFetcher(
            client: TMDbClient(
                apiKey: "test-key",
                httpClient: httpClient,
                configuration: .default
            ),
            fetchTMDbResponseData: { _ in Data() }
        )
        let viewModel = EntryDetailViewModel(repository: repository, infoFetcher: fetcher)
        let entry = AnimeEntry(
            name: "Series",
            type: .series,
            tmdbID: 37,
            detail: AnimeEntryDetail(
                language: Language.english.rawValue,
                title: "Cached Detail",
                logoImagePath: "/logo.png"
            )
        )

        await viewModel.load(for: entry, language: .english)

        #expect(viewModel.displayTitle == "Cached Detail")
        #expect(viewModel.loadError == nil)
        #expect(await httpClient.requests.isEmpty)
    }

    @Test @MainActor func testSeasonHeaderFollowsSharedParentWithoutReplacingSiblingDetail() {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let parent = AnimeEntry(name: "Original", type: .series, tmdbID: 42)
        parent.setDisplayState(false)
        let sibling = AnimeEntry(
            name: "Season 2", type: .season(seasonNumber: 2, parentSeriesID: 42), tmdbID: 44,
            detail: .init(language: Language.english.rawValue, title: "Saved title", subtitle: "Season 2")
        )
        sibling.parentSeriesEntry = parent
        let model = EntryDetailViewModel(repository: repository)
        model.prepare(for: sibling, language: .english)
        #expect(model.displayTitle == "Original")

        parent.name = "Refreshed"
        #expect(model.displayTitle == "Refreshed")
        #expect(model.subtitleText == "Season 2")
        #expect(sibling.detail?.title == "Saved title")

        sibling.parentSeriesEntry = nil
        #expect(model.displayTitle == "Saved title")
    }

    @Test @MainActor func testManualRefreshClearsFailureAndSatisfiesDetailLoad() async {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let loader = FailingEntryDetailLoader()
        let entry = AnimeEntry.template(id: 806)
        let session = EntryDetailSession(
            entry: entry, repository: repository,
            detailInfoLoader: { type, id, language in
                try await loader.load(entryType: type, tmdbID: id, language: language)
            }
        )
        await session.model.load(for: entry, language: .japanese)
        #expect(session.model.loadError != nil)

        entry.replaceDetail(from: .init(language: Language.english.rawValue, title: "Manual"))
        session.applyManualRefresh(language: .english)
        await session.model.load(for: entry, language: .english)

        #expect(session.model.loadError == nil)
        #expect(session.model.displayTitle == "Manual")
        #expect(await loader.requestCount == 1)
    }

    @Test @MainActor func testEntryDetailRetriesSameRequestAfterFailure() async {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let loader = FailingEntryDetailLoader()
        let viewModel = EntryDetailViewModel(
            repository: repository,
            detailInfoLoader: { entryType, tmdbID, language in
                try await loader.load(entryType: entryType, tmdbID: tmdbID, language: language)
            }
        )
        let entry = AnimeEntry.template(id: 39)

        await viewModel.load(for: entry, language: .english)
        await viewModel.load(for: entry, language: .english)

        #expect(await loader.requestCount == 2)
        #expect(viewModel.loadError != nil)
        #expect(!viewModel.isLoading)
    }

    @Test @MainActor func testEntryDetailRestoresPersistedDetailAndRetriesAfterSaveFailure()
        async throws
    {
        let dataProvider = DataProvider(inMemory: true)
        var saveAttemptCount = 0
        let repository = LibraryRepository(dataProvider: dataProvider) { context in
            saveAttemptCount += 1
            if saveAttemptCount == 1 { throw EntryDetailPersistenceError() }
            try context.save()
        }
        let entry = AnimeEntry(
            name: "Series",
            type: .series,
            tmdbID: 40,
            detail: AnimeEntryDetail(
                language: Language.japanese.rawValue,
                title: "Persisted Detail",
                overview: "Persisted overview",
                characters: [
                    AnimeEntryCharacter(
                        id: 1,
                        characterName: "Persisted Character",
                        actorName: "Persisted Actor"
                    )
                ],
                staff: [
                    AnimeEntryStaff(
                        id: 2,
                        name: "Persisted Staff",
                        role: "Director",
                        jobs: [
                            AnimeEntryStaffJob(
                                creditID: "persisted-director",
                                job: "Director",
                                episodeCount: 12
                            )
                        ]
                    )
                ],
                seasons: [
                    AnimeEntrySeasonSummary(
                        id: 3,
                        seasonNumber: 1,
                        title: "Persisted Season"
                    )
                ],
                episodes: [
                    AnimeEntryEpisodeSummary(
                        id: 4,
                        episodeNumber: 1,
                        title: "Persisted Episode"
                    )
                ]
            )
        )
        try dataProvider.dataHandler.newEntry(entry)
        entry.notes = "Unsaved user note"

        let loader = RetryingPersistedEntryDetailLoader()
        let viewModel = EntryDetailViewModel(
            repository: repository,
            detailInfoLoader: { entryType, tmdbID, language in
                try await loader.load(entryType: entryType, tmdbID: tmdbID, language: language)
            }
        )

        await viewModel.load(for: entry, language: .english)

        #expect(await loader.requestCount == 1)
        #expect(saveAttemptCount == 1)
        #expect(viewModel.loadError == "The detail could not be saved.")
        #expect(entry.name == "Series")
        #expect(viewModel.displayTitle == "Persisted Detail")
        #expect(entry.detail?.title == "Persisted Detail")
        #expect(entry.detail?.overview == "Persisted overview")
        #expect(entry.detail?.orderedCharacters.map(\.characterName) == ["Persisted Character"])
        #expect(entry.detail?.orderedStaff.map(\.name) == ["Persisted Staff"])
        #expect(entry.detail?.orderedStaff.first?.orderedJobs.map(\.creditID) == ["persisted-director"])
        #expect(entry.detail?.seasons.map(\.title) == ["Persisted Season"])
        #expect(entry.detail?.orderedEpisodes.map(\.title) == ["Persisted Episode"])
        #expect(entry.notes == "Unsaved user note")
        #expect(!viewModel.isLoading)

        let verificationContext = ModelContext(dataProvider.sharedModelContainer)
        let persistedEntries = try verificationContext.fetch(
            FetchDescriptor<AnimeEntry>(
                predicate: #Predicate { $0.tmdbID == 40 }
            )
        )
        let persistedEntry = try #require(persistedEntries.first)
        #expect(persistedEntry.detail?.title == "Persisted Detail")
        #expect(persistedEntry.detail?.overview == "Persisted overview")
        #expect(
            persistedEntry.detail?.orderedCharacters.map(\.characterName)
                == ["Persisted Character"]
        )
        #expect(persistedEntry.detail?.orderedStaff.map(\.name) == ["Persisted Staff"])
        #expect(
            persistedEntry.detail?.orderedStaff.first?.orderedJobs.map(\.creditID)
                == ["persisted-director"]
        )
        #expect(persistedEntry.detail?.seasons.map(\.title) == ["Persisted Season"])
        #expect(persistedEntry.detail?.orderedEpisodes.map(\.title) == ["Persisted Episode"])

        await viewModel.load(for: entry, language: .english)

        #expect(await loader.requestCount == 2)
        #expect(saveAttemptCount == 2)
        #expect(viewModel.loadError == nil)
        #expect(viewModel.displayTitle == "Retried Detail")
        #expect(entry.detail?.title == "Retried Detail")
        #expect(entry.detail?.overview == "Retried overview")
        let afterRetry = ModelContext(dataProvider.sharedModelContainer)
        let saved = try #require(afterRetry.model(for: entry.id) as? AnimeEntry)
        #expect(saved.name == "Retried Detail")
        #expect(saved.notes != "Unsaved user note")
        #expect(entry.detail?.orderedCharacters.map(\.characterName) == ["Retried Character"])
        #expect(entry.notes == "Unsaved user note")
        #expect(!viewModel.isLoading)
    }

    @Test @MainActor func testEntryDetailRemovesNewDetailAfterSaveFailureAndRetries() async throws {
        let dataProvider = DataProvider(inMemory: true)
        var saveAttemptCount = 0
        let repository = LibraryRepository(dataProvider: dataProvider) { context in
            saveAttemptCount += 1
            if saveAttemptCount == 1 { throw EntryDetailPersistenceError() }
            try context.save()
        }
        let entry = AnimeEntry(name: "Movie", type: .movie, tmdbID: 41)
        try dataProvider.dataHandler.newEntry(entry)

        let loader = RetryingPersistedEntryDetailLoader()
        let viewModel = EntryDetailViewModel(
            repository: repository,
            detailInfoLoader: { entryType, tmdbID, language in
                try await loader.load(entryType: entryType, tmdbID: tmdbID, language: language)
            }
        )

        await viewModel.load(for: entry, language: .english)

        #expect(await loader.requestCount == 1)
        #expect(viewModel.loadError == "The detail could not be saved.")
        #expect(entry.detail == nil)
        #expect(!viewModel.isLoading)

        let verificationContext = ModelContext(dataProvider.sharedModelContainer)
        let persistedEntries = try verificationContext.fetch(
            FetchDescriptor<AnimeEntry>(
                predicate: #Predicate { $0.tmdbID == 41 }
            )
        )
        #expect(try #require(persistedEntries.first).detail == nil)

        await viewModel.load(for: entry, language: .english)

        #expect(await loader.requestCount == 2)
        #expect(saveAttemptCount == 2)
        #expect(viewModel.loadError == nil)
        #expect(viewModel.displayTitle == "Retried Detail")
        #expect(entry.detail?.title == "Retried Detail")
        let afterRetry = ModelContext(dataProvider.sharedModelContainer)
        let saved = try #require(afterRetry.model(for: entry.id) as? AnimeEntry)
        #expect(saved.name == "Retried Detail")
        #expect(saved.detail?.persistentModelID == entry.detail?.persistentModelID)
        #expect(!viewModel.isLoading)
    }

    @Test @MainActor func testEntryDetailCancellationDoesNotSurfaceErrorAndAllowsRetry() async {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let loader = CancellableEntryDetailLoader()
        let viewModel = EntryDetailViewModel(
            repository: repository,
            detailInfoLoader: { entryType, tmdbID, language in
                try await loader.load(entryType: entryType, tmdbID: tmdbID, language: language)
            }
        )
        let entry = AnimeEntry.template(id: 40)

        let cancelledLoad = Task {
            await viewModel.load(for: entry, language: .english)
        }
        while await loader.requestCount == 0 {
            await Task.yield()
        }
        cancelledLoad.cancel()
        await cancelledLoad.value

        #expect(viewModel.loadError == nil)
        #expect(!viewModel.isLoading)
        #expect(viewModel.displayTitle != "Cancelled Detail")

        await viewModel.load(for: entry, language: .english)

        #expect(await loader.requestCount == 2)
        #expect(viewModel.displayTitle == "Retried Detail")
        #expect(viewModel.loadError == nil)
        #expect(!viewModel.isLoading)
    }

    @Test @MainActor func testOlderLanguageRequestCannotOverwriteNewerDetail() async {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let loader = DelayedLanguageEntryDetailLoader()
        let viewModel = EntryDetailViewModel(
            repository: repository,
            detailInfoLoader: { entryType, tmdbID, language in
                try await loader.load(entryType: entryType, tmdbID: tmdbID, language: language)
            }
        )
        let entry = AnimeEntry.template(id: 41)

        let olderLoad = Task {
            await viewModel.load(for: entry, language: .japanese)
        }
        while await loader.requestCount == 0 {
            await Task.yield()
        }
        await viewModel.load(for: entry, language: .english)
        await olderLoad.value

        #expect(viewModel.displayTitle == "English Detail")
        #expect(entry.detail?.language == Language.english.rawValue)
        #expect(viewModel.loadError == nil)
        #expect(!viewModel.isLoading)
    }

    @Test @MainActor func testCancelledDuplicateLoadDoesNotDiscardSameRequest() async {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let loader = DelayedLanguageEntryDetailLoader()
        let viewModel = EntryDetailViewModel(
            repository: repository,
            detailInfoLoader: { entryType, tmdbID, language in
                try await loader.load(entryType: entryType, tmdbID: tmdbID, language: language)
            }
        )
        let entry = AnimeEntry.template(id: 43)

        // As at launch: a second view starts the same load, then SwiftUI discards it.
        let survivingLoad = Task {
            await viewModel.load(for: entry, language: .japanese)
        }
        while await loader.requestCount == 0 {
            await Task.yield()
        }
        let discardedLoad = Task {
            await viewModel.load(for: entry, language: .japanese)
        }
        while await loader.requestCount < 2 {
            await Task.yield()
        }
        discardedLoad.cancel()
        await discardedLoad.value
        await survivingLoad.value

        #expect(viewModel.displayTitle == "Japanese Detail")
        #expect(viewModel.loadError == nil)
        #expect(!viewModel.isLoading)
    }

    @Test @MainActor func testCancelledBeforeStartDetailLoadDoesNotMutateCurrentState() async {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let loader = ImmediateLanguageEntryDetailLoader()
        let viewModel = EntryDetailViewModel(
            repository: repository,
            detailInfoLoader: { entryType, tmdbID, language in
                try await loader.load(entryType: entryType, tmdbID: tmdbID, language: language)
            }
        )
        let entry = AnimeEntry.template(id: 42)

        await viewModel.load(for: entry, language: .english)

        let cancelledLoad = Task { @MainActor in
            await viewModel.load(for: entry, language: .japanese)
        }
        cancelledLoad.cancel()
        await cancelledLoad.value

        #expect(await loader.requestCount == 1)
        #expect(viewModel.displayTitle == "English Detail")
        #expect(viewModel.loadError == nil)
        #expect(!viewModel.isLoading)
    }

    @Test func testReplaceDetailRewritesFlattenedAggregateStaffIntoPersistedJobs() throws {
        let entry = AnimeEntry.template()
        entry.detail = AnimeEntryDetail(
            language: "en-US",
            title: "Old",
            staff: [
                AnimeEntryStaff(
                    id: 10,
                    name: "Creator",
                    role: "Director / Music",
                    department: "Directing",
                    displayOrder: 0
                )
            ]
        )

        let refreshedDTO = AnimeEntryDetailDTO(
            language: "en-US",
            title: "New",
            staff: [
                AnimeEntryStaffDTO(
                    id: 10,
                    name: "Creator",
                    role: "Directing",
                    department: "Directing",
                    jobs: [
                        AnimeEntryStaffJobDTO(
                            creditID: "director",
                            job: "Director",
                            episodeCount: 12
                        ),
                        AnimeEntryStaffJobDTO(
                            creditID: "music",
                            job: "Music",
                            episodeCount: 8
                        )
                    ]
                )
            ]
        )

        let detail = entry.replaceDetail(from: refreshedDTO)
        let staff = try #require(detail.orderedStaff.first)

        #expect(detail.title == "New")
        #expect(detail.orderedStaff.count == 1)
        #expect(staff.role == "Directing")
        #expect(staff.orderedJobs.map(\.creditID) == ["director", "music"])
        #expect(staff.orderedJobs.map(\.job) == ["Director", "Music"])
    }

}
