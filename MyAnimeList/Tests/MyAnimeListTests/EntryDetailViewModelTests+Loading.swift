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
    @Test(arguments: [false, true])
    @MainActor func testLogoLookupOnlyWritesChangedDetailAndInvalidatesRowsWhenNeeded(changesRuntime: Bool)
        async throws
    {
        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
        let scope = LibraryBrowseScope(store: store)
        let entry = AnimeEntry(
            name: "Movie", type: .movie, tmdbID: 804,
            detail: AnimeEntryDetail(language: Language.english.rawValue, title: "Movie", runtimeMinutes: 90)
        )
        try store.repository.newEntry(entry)
        try store.refreshLibrary()
        _ = scope.displayItems
        let computeCount = scope.displayComputeCount
        var saveCount = 0
        let model = EntryDetailViewModel(
            repository: store.repository,
            detailInfoLoader: { _, _, language in
                AnimeEntryDetailDTO(
                    language: language.rawValue, title: "Movie", runtimeMinutes: changesRuntime ? 95 : 90
                )
            },
            detailPersistenceSaver: { saveCount += 1 }
        )

        // Each visit creates a fresh detail model. A title with no logo must not rewrite
        // identical metadata on every visit, but changed metadata still needs saving.
        await model.load(for: entry, language: .english, includesTitleLogo: true)
        _ = scope.displayItems

        #expect(saveCount == (changesRuntime ? 1 : 0))
        #expect(entry.detail?.runtimeMinutes == (changesRuntime ? 95 : 90))
        #expect(scope.displayComputeCount == computeCount + (changesRuntime ? 1 : 0))
        #expect(model.loadError == nil)
    }

    @Test @MainActor func testSecondModelAppliesResponseAnotherModelAlreadySaved() async throws {
        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
        let entry = AnimeEntry(
            name: "Movie", type: .movie, tmdbID: 805,
            detail: AnimeEntryDetail(language: Language.english.rawValue, title: "Old", runtimeMinutes: 90)
        )
        try store.repository.newEntry(entry)
        let loader: EntryDetailInfoLoader = { _, _, language in
            AnimeEntryDetailDTO(language: language.rawValue, title: "New", runtimeMinutes: 95)
        }
        // Two inspectors show the same cached entry, then both look up its missing logo.
        let first = EntryDetailViewModel(repository: store.repository, detailInfoLoader: loader)
        let second = EntryDetailViewModel(repository: store.repository, detailInfoLoader: loader)
        first.prepare(for: entry, language: .english)
        second.prepare(for: entry, language: .english)

        await first.load(for: entry, language: .english, includesTitleLogo: true)
        await second.load(for: entry, language: .english, includesTitleLogo: true)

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

    @Test(arguments: ["/logo.png", nil] as [String?])
    @MainActor func testTitleLogoHeaderFetchesMissingCachedLogoOnce(logoPath: String?) async {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let loader = HeaderLogoEntryDetailLoader(logoPath: logoPath)
        let viewModel = EntryDetailViewModel(
            repository: repository,
            detailInfoLoader: { _, _, language in
                await loader.load(language: language)
            },
            detailPersistenceSaver: {}
        )
        let entry = AnimeEntry(
            name: "Series",
            type: .series,
            tmdbID: 38,
            detail: AnimeEntryDetail(language: Language.english.rawValue, title: "Cached Detail")
        )

        await viewModel.load(for: entry, language: .english)
        #expect(await loader.requestCount == 0)
        #expect(viewModel.displayTitle == "Cached Detail")

        await viewModel.load(for: entry, language: .english, includesTitleLogo: true)
        #expect(await loader.requestCount == 1)
        #expect(viewModel.displayTitle == "Refreshed Detail")
        #expect((viewModel.logoImage != nil) == (logoPath != nil))

        await viewModel.load(for: entry, language: .english)
        await viewModel.load(for: entry, language: .english, includesTitleLogo: true)
        #expect(await loader.requestCount == 1)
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

    @Test @MainActor func testManualRefreshClearsFailureAndSettlesMissingLogo() async {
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
        await session.model.load(for: entry, language: .english, includesTitleLogo: true)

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
        let repository = LibraryRepository(dataProvider: dataProvider)
        let entry = AnimeEntry(
            name: "Series",
            type: .series,
            tmdbID: 40,
            detail: AnimeEntryDetail(
                language: Language.english.rawValue,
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
        var saveAttemptCount = 0
        let viewModel = EntryDetailViewModel(
            repository: repository,
            detailInfoLoader: { entryType, tmdbID, language in
                try await loader.load(entryType: entryType, tmdbID: tmdbID, language: language)
            },
            detailPersistenceSaver: {
                saveAttemptCount += 1
                if saveAttemptCount == 1 {
                    throw EntryDetailPersistenceError()
                }
                try dataProvider.dataHandler.modelContext.save()
            }
        )

        // The logo-less stored detail is what makes this load fetch.
        await viewModel.load(for: entry, language: .english, includesTitleLogo: true)

        #expect(await loader.requestCount == 1)
        #expect(saveAttemptCount == 1)
        #expect(viewModel.loadError == "The detail could not be saved.")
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

        await viewModel.load(for: entry, language: .english, includesTitleLogo: true)

        #expect(await loader.requestCount == 2)
        #expect(saveAttemptCount == 2)
        #expect(viewModel.loadError == nil)
        #expect(viewModel.displayTitle == "Retried Detail")
        #expect(entry.detail?.title == "Retried Detail")
        #expect(entry.detail?.overview == "Retried overview")
        #expect(entry.detail?.orderedCharacters.map(\.characterName) == ["Retried Character"])
        #expect(entry.notes == "Unsaved user note")
        #expect(!viewModel.isLoading)
    }

    @Test @MainActor func testEntryDetailRemovesNewDetailAfterSaveFailureAndRetries() async throws {
        let dataProvider = DataProvider(inMemory: true)
        let repository = LibraryRepository(dataProvider: dataProvider)
        let entry = AnimeEntry(name: "Movie", type: .movie, tmdbID: 41)
        try dataProvider.dataHandler.newEntry(entry)

        let loader = RetryingPersistedEntryDetailLoader()
        var saveAttemptCount = 0
        let viewModel = EntryDetailViewModel(
            repository: repository,
            detailInfoLoader: { entryType, tmdbID, language in
                try await loader.load(entryType: entryType, tmdbID: tmdbID, language: language)
            },
            detailPersistenceSaver: {
                saveAttemptCount += 1
                if saveAttemptCount == 1 {
                    throw EntryDetailPersistenceError()
                }
                try dataProvider.dataHandler.modelContext.save()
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
