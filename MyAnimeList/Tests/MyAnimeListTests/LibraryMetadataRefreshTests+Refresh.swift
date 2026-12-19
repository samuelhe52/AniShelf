//
//  LibraryMetadataRefreshTests+Refresh.swift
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

extension LibraryMetadataRefreshTests {
    @Test(arguments: [true, false])
    @MainActor func manualSeasonRefreshUpdatesItsSharedParentOnly(visible: Bool) async throws {
        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
        store.language = .english
        let toast = ToastCenter()
        let parent = AnimeEntry(name: "作品", type: .series, tmdbID: 42)
        parent.setDisplayState(visible)
        parent.notes = "Parent note"
        let first = AnimeEntry(name: "Unchanged", type: .season(seasonNumber: 1, parentSeriesID: 42), tmdbID: 101)
        let second = AnimeEntry(name: "第二期", type: .season(seasonNumber: 2, parentSeriesID: 42), tmdbID: 102)
        first.parentSeriesEntry = parent
        second.parentSeriesEntry = parent
        second.watchStatus = .watching
        second.setScore(4)
        second.categoryIDs = ["watch"]
        second.updateEpisodeProgress(seasonNumber: 2, watchedThroughEpisode: 8)
        let anchor = EpisodeNoteAnchor(seasonNumber: 2, episodeNumber: 8)
        second.updateEpisodeNote(at: anchor, text: "Beyond the new count")
        second.setEpisodeBookmarked(true, at: anchor)
        store.repository.insert(first)
        store.repository.insert(second)
        try store.repository.newEntry(parent)
        let before = second.userInfo
        let scope = LibraryBrowseScope(store: store)
        scope.filters = []
        #expect(scope.displayItems.first?.snapshot.title == "作品")
        let siblingSession = EntryDetailSession(entry: first, repository: store.repository)

        store.infoFetcher = InfoFetcher(
            apiKey: "test-key", httpClient: SeasonRefreshFixture.client(failingPath: "/3/tv/42/translations"),
            configuration: .default)
        await store.refreshMetadata(for: second, toast: toast)
        #expect(toast.completionState?.state == .failed)
        #expect(second.name == "第二期")
        #expect(parent.name == "作品")
        #expect(store.lastEntryRefresh == nil)

        store.infoFetcher = InfoFetcher(
            apiKey: "test-key", httpClient: SeasonRefreshFixture.client(), configuration: .default)
        await store.refreshMetadata(for: second, toast: toast)
        #expect(store.lastEntryRefresh?.changed == true)
        #expect(store.lastEntryRefresh?.parentID == parent.id)
        #expect(parent.onDisplay == visible)
        #expect(parent.notes == "Parent note")
        #expect(parent.detail?.title == "Series")
        #expect(second.name == "Second season")
        #expect(second.detail?.episodeCount == 1)
        #expect(second.userInfo == before)
        #expect(second.categoryIDs == ["watch"])
        #expect(second.episodeNote(at: anchor)?.text == "Beyond the new count")
        #expect(second.isEpisodeBookmarked(at: anchor))
        #expect(first.name == "Unchanged")
        #expect(first.detail == nil)
        #expect(siblingSession.model.displayTitle == "Series")
        #expect(scope.displayItems.map(\.snapshot.title) == Array(repeating: "Series", count: visible ? 3 : 2))
        let search = LibrarySearchService(entriesProvider: { store.library })
        search.updateResults(query: "series")
        #expect(search.results.contains { $0 === second })

        let revision = store.backgroundWriteRevision
        await store.refreshMetadata(for: second, toast: toast)
        #expect(store.lastEntryRefresh?.changed == false)
        #expect(toast.completionState == .completed("Metadata was already up to date."))
        #expect(store.backgroundWriteRevision == revision)
    }

    @Test @MainActor func openDetailReadsNewCompaniesAfterDiskRefresh() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let provider = DataProvider(url: directory.appending(path: "library.store"))
        let container = provider.sharedModelContainer
        do {
            let seed = ModelContext(container)
            let movie = AnimeEntry(name: "Old title", type: .movie, tmdbID: 550)
            movie.detail = AnimeEntryDetail(
                language: Language.english.rawValue, title: "Old title",
                productionCompanies: [
                    .init(id: 1, name: "First"), .init(id: 2, name: "Second", displayOrder: 1)
                ])
            seed.insert(movie)
            try seed.save()
        }
        let defaultsName = "DiskMetadataRefresh.\(directory.lastPathComponent)"
        let defaults = try #require(UserDefaults(suiteName: defaultsName))
        defer { defaults.removePersistentDomain(forName: defaultsName) }
        let queueURL = directory.appending(path: "dirty-queue.json")
        let store = LibraryStore(
            dataProvider: provider, dirtyQueueStore: .init(url: queueURL),
            preferences: LibraryPreferences(defaults: defaults), allowsCloudSync: false
        )
        try #require(store.syncChangeRecorder.dirtyQueueStore.url == queueURL)
        try #require(store.syncCoordinator == nil)
        try #require(store.syncChangeRecorder.onDirtyQueueChanged == nil)
        store.language = .english
        store.infoFetcher = makeLibraryMetadataRefreshTestFetcher()
        let movie = try #require(container.mainContext.fetch(FetchDescriptor<AnimeEntry>()).first)
        let session = EntryDetailSession(entry: movie, repository: store.repository)
        #expect(movie.detail?.orderedProductionCompanies.map(\.name) == ["First", "Second"])
        await store.refreshMetadata(for: movie, toast: ToastCenter())
        session.applyManualRefresh(language: .english)
        #expect(session.model.displayTitle == "Fight Club")
        #expect(movie.detail?.orderedProductionCompanies.map(\.name) == ["Regency Enterprises"])
        let persisted = ModelContext(container)
        #expect(try persisted.fetchCount(FetchDescriptor<AnimeEntryDetail>()) == 1)
        #expect(try persisted.fetchCount(FetchDescriptor<AnimeEntryProductionCompany>()) == 1)
    }

    @Test @MainActor func manualSeriesRefreshStopsAtSummaries() async throws {
        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
        let parent = AnimeEntry(name: "作品", type: .series, tmdbID: 42)
        let season = AnimeEntry(name: "Saved season", type: .season(seasonNumber: 2, parentSeriesID: 42), tmdbID: 102)
        season.parentSeriesEntry = parent
        store.repository.insert(season)
        try store.repository.newEntry(parent)
        let client = SeasonRefreshFixture.client()
        store.infoFetcher = InfoFetcher(apiKey: "test-key", httpClient: client, configuration: .default)
        await store.refreshMetadata(for: parent, toast: ToastCenter())
        #expect(parent.detail?.seasons.count == 2)
        #expect(season.displayName == "Series")
        #expect(season.detail == nil)
        let paths = await client.requests.map(\.url.path)
        #expect(!paths.contains { $0.contains("/season/") })
    }

    @Test(arguments: [true, false])
    @MainActor func manualRefreshRepairsMissingParentLink(existing: Bool) async throws {
        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
        let season = AnimeEntry(name: "第二期", type: .season(seasonNumber: 2, parentSeriesID: 42), tmdbID: 102)
        try store.repository.newEntry(season)
        let oldParent = AnimeEntry(name: "作品", type: .series, tmdbID: 42)
        if existing { try store.repository.newEntry(oldParent) }
        store.infoFetcher = InfoFetcher(
            apiKey: "test-key", httpClient: SeasonRefreshFixture.client(), configuration: .default)
        await store.refreshMetadata(for: season, toast: ToastCenter())
        let parent = try #require(season.parentSeriesEntry)
        #expect(parent.onDisplay == existing)
        #expect(parent.name == "Series")
        #expect(parent.detail?.seasons.count == 2)
        if existing { #expect(parent === oldParent) }
    }

    @Test(arguments: ["poster", "removed", "language"])
    @MainActor func manualRefreshDuringEdit(change: String) async throws {
        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
        store.language = .english
        let toast = ToastCenter()
        let entry = AnimeEntry(name: "Old", type: .movie, tmdbID: 550)
        try store.repository.newEntry(entry)
        let gate = MetadataRefreshRequestGate()
        let client = RecordingTMDbHTTPClient { request in
            if request.url.path == "/3/movie/550" { await gate.blockRequest() }
            return HTTPResponse(data: libraryMetadataRefreshFixtureData(for: request.url.path))
        }
        store.infoFetcher = InfoFetcher(apiKey: "test-key", httpClient: client, configuration: .default)
        store.isRefreshingAllMetadata = true
        await store.refreshMetadata(for: entry, toast: toast)
        #expect(await client.requests.isEmpty)
        store.isRefreshingAllMetadata = false
        let task = Task { await store.refreshMetadata(for: entry, toast: toast) }
        await gate.waitForRequest()
        #expect(!store.canRefreshMetadata(for: entry))
        await store.refreshMetadata(for: entry, toast: toast)
        LibraryProfileSettingsActions(store: store).refreshInfos(
            options: .init(reporter: .silent, prefetchImages: false))
        #expect(!store.isRefreshingAllMetadata)
        switch change {
        case "poster":
            entry.updateCustomPosterURL(URL(string: "https://image.tmdb.org/t/p/original/chosen.jpg")!)
            try store.repository.save()
        case "removed":
            try store.repository.deleteEntry(entry)
            try store.repository.newEntry(AnimeEntry(name: "Replacement", type: .movie, tmdbID: 550))
        default:
            store.language = .japanese
        }
        await gate.release()
        await task.value
        let movie = try #require(store.repository.existingEntry(identity: .init(entryType: .movie, tmdbID: 550)))
        #expect(toast.loadingMessage == nil)
        #expect(!store.isRefreshingMetadata)
        if change == "poster" {
            #expect(movie.name == "Fight Club")
            #expect(movie.selectedPosterPath == "/chosen.jpg")
            #expect(toast.completionState == .completed("Metadata refreshed."))
        } else {
            #expect(movie.name == (change == "removed" ? "Replacement" : "Old"))
            #expect(movie.detail == nil)
            #expect(toast.completionState?.state == .failed)
        }
    }

    @Test @MainActor func testRefreshInfosIncludesSharedHiddenParentEntryOnce() throws {
        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
        let parent = AnimeEntry(
            name: "Frieren",
            type: .series,
            tmdbID: 209_867
        )
        parent.onDisplay = false

        let firstSeason = AnimeEntry(
            name: "Season 1",
            type: .season(seasonNumber: 1, parentSeriesID: 209_867),
            tmdbID: 400_234
        )
        firstSeason.parentSeriesEntry = parent

        let secondSeason = AnimeEntry(
            name: "Season 2",
            type: .season(seasonNumber: 2, parentSeriesID: 209_867),
            tmdbID: 400_235
        )
        secondSeason.parentSeriesEntry = parent

        try store.repository.newEntry(parent)
        try store.repository.newEntry(firstSeason)
        try store.repository.newEntry(secondSeason)
        try store.refreshLibrary()

        #expect(store.library.count == 2)

        let capturedEntries = try LibraryProfileSettingsActions.getRefreshEntries(for: store)

        #expect(capturedEntries.count == 3)
        #expect(Set(capturedEntries.map(\.id)).count == 3)
        #expect(capturedEntries.filter { !$0.onDisplay && $0.tmdbID == 209_867 }.count == 1)
    }

    @Test @MainActor func testMetadataRefreshSaveDoesNotEnqueueDirtyWork() async throws {
        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
        let hiddenParent = AnimeEntry(
            name: "Frieren",
            type: .series,
            tmdbID: 209_867
        )
        hiddenParent.updateDisplayState(false, at: referenceDate(year: 2026, month: 6, day: 5))
        store.repository.insert(hiddenParent)

        try await store.performWithoutSyncRecording {
            try store.repository.save()
        }

        #expect(store.syncChangeRecorder.dirtyQueueStore.load().entries.isEmpty)

        hiddenParent.name = "Frieren: Beyond Journey's End"
        try await store.performWithoutSyncRecording {
            try store.repository.save()
        }

        #expect(store.syncChangeRecorder.dirtyQueueStore.load().entries.isEmpty)
    }

    @Test @MainActor func testDeferredLibrarySaveRefreshUpdatesVisibleLibraryAfterScope() async throws {
        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))

        try await store.performWithDeferredLibrarySaveRefresh {
            try store.repository.newEntry(
                AnimeEntry(
                    name: "Deferred Refresh",
                    type: .movie,
                    tmdbID: 500_100
                )
            )

            #expect(store.library.isEmpty)
        }

        #expect(store.library.map(\.tmdbID) == [500_100])
    }

    @Test @MainActor func testMetadataRefreshRecordsTrackingEditsMadeWhileFetching() async throws {
        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
        let entry = AnimeEntry(
            name: "Before Refresh",
            type: .movie,
            tmdbID: 550
        )
        entry.markCreatedForLibrary(at: referenceDate(year: 2026, month: 6, day: 1))
        try store.repository.newEntry(entry)
        try store.syncChangeRecorder.dirtyQueueStore.replaceEntries([])
        store.rebuildSyncChangeTracking()

        let requestGate = MetadataRefreshRequestGate()
        let completion = MetadataRefreshCompletionSignal()
        let httpClient = RecordingTMDbHTTPClient { request in
            if request.url.path == "/3/movie/550" {
                await requestGate.blockRequest()
            }
            return HTTPResponse(data: libraryMetadataRefreshFixtureData(for: request.url.path))
        }
        store.infoFetcher = InfoFetcher(
            client: TMDbClient(
                apiKey: "test-key",
                httpClient: httpClient,
                configuration: .default
            ),
            fetchTMDbResponseData: { path in
                libraryMetadataRefreshFixtureData(for: path)
            }
        )
        let reporter = LibraryRefreshReporter { event in
            if case .refreshComplete = event {
                Task { await completion.signal() }
            }
        }

        LibraryProfileSettingsActions(store: store).refreshInfos(
            options: .init(reporter: reporter, prefetchImages: false)
        )
        await requestGate.waitForRequest()

        let editDate = referenceDate(year: 2026, month: 6, day: 2)
        entry.updateFavorite(true, at: editDate)
        try store.repository.save()

        await requestGate.release()
        for _ in 0..<100 where !(await completion.isSignaled) {
            try await Task.sleep(for: .milliseconds(10))
        }

        let queue = store.syncChangeRecorder.dirtyQueueStore.load()
        let didComplete = await completion.isSignaled
        #expect(didComplete)
        let refreshedEntry = try #require(
            store.dataProvider.getModels(
                ofType: AnimeEntry.self,
                predicate: #Predicate { $0.tmdbID == 550 }
            ).first
        )
        #expect(
            refreshedEntry.detail?.orderedProductionCompanies.map(\.name) == [
                "Regency Enterprises"
            ])
        #expect(
            refreshedEntry.detail?.orderedProductionCompanies.map(\.logoPath) == [
                "/7PzJdsLGlR7oW4J0J5Xcd0pHGRg.png"
            ])
        #expect(queue.entries.count == 1)
        if case .upsert(let pendingUpsert)? = queue.entries.first {
            #expect(pendingUpsert.identity == entry.libraryIdentity)
            #expect(pendingUpsert.dirtyAt == editDate)
        } else {
            #expect(Bool(false))
        }
    }

    @Test @MainActor func testRefreshInfosReportsAllFetchedEntriesSkippedWhenApplyWritesNothing()
        async throws
    {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let library = (1...3).map { index in
            AnimeEntry(
                name: "Movie \(index)",
                type: .movie,
                tmdbID: index
            )
        }
        for entry in library {
            try repository.newEntry(entry)
        }

        var completions: [LibraryRefreshCompletion] = []
        let reporter = LibraryRefreshReporter { event in
            if case .refreshComplete(let completion) = event {
                completions.append(completion)
            }
        }
        let refresher = LibraryMetadataRefresher(
            repository: repository,
            applyMetadataRefresh: { updates, _ in
                LibraryMetadataRefreshApplyResult(
                    writtenCount: 0,
                    skippedCount: updates.count
                )
            }
        )

        await refresher.refreshInfos(
            for: library,
            fetcher: makeLibraryMetadataRefreshTestFetcher(),
            language: .english,
            posterLanguage: .originalLanguage,
            options: .init(
                reporter: reporter,
                prefetchImages: false
            )
        )

        let completion = try #require(completions.first)
        #expect(completion.state == .completed)
        #expect(completion.successfulItemCount == 0)
        #expect(completion.failedItemCount == 0)
    }

    @Test @MainActor func testCreateEntryAllowsDifferentTypesWithTheSameTMDbID() async throws {
        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
        store.infoFetcher = makeLibraryMetadataRefreshTestFetcher()

        let series = AnimeEntry(name: "Series 550", type: .series, tmdbID: 550)
        try store.repository.newEntry(series)

        let movie = try #require(
            try await store.createNewEntry(tmdbID: 550, type: .movie)
        )

        #expect(movie.type == .movie)
        #expect(movie.libraryIdentity != series.libraryIdentity)
        #expect(try store.dataProvider.getAllModels(ofType: AnimeEntry.self).count == 2)
    }

    @Test @MainActor func testHydrateHiddenHelperParentAppliesDefaultsAndDetail() throws {
        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
        store.defaultNewEntryWatchStatus = .watching

        let hiddenParent = AnimeEntry(
            name: "Frieren",
            type: .series,
            tmdbID: 209_867
        )
        hiddenParent.onDisplay = false
        try store.repository.newEntry(hiddenParent)

        try store.hydrateExistingEntry(
            hiddenParent,
            from: EntryMetadata(
                name: "Frieren: Beyond Journey's End",
                nameTranslations: [:],
                overview: "Elf mage travels onward.",
                overviewTranslations: [:],
                posterURL: nil,
                backdropURL: nil,
                logoURL: nil,
                tmdbID: 209_867,
                onAirDate: nil,
                linkToDetails: nil,
                type: .series
            ),
            detail: AnimeEntryDetailDTO(
                language: "en-US",
                title: "Frieren: Beyond Journey's End",
                runtimeMinutes: 24,
                episodeCount: 28,
                seasonCount: 1
            )
        )

        #expect(hiddenParent.onDisplay)
        #expect(hiddenParent.watchStatus == .watching)
        #expect(hiddenParent.dateStarted == nil)
        #expect(hiddenParent.detail?.runtimeMinutes == 24)
        #expect(hiddenParent.detail?.episodeCount == 28)
        #expect(hiddenParent.name == "Frieren: Beyond Journey's End")

        try store.refreshLibrary()
        #expect(store.library.map(\.tmdbID) == [209_867])
    }

    @Test @MainActor func testRefreshInfosReportsFailureForFailedChunkAndSkippedRemainderAfterSaveFailure()
        async throws
    {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let library = (1...17).map { index in
            AnimeEntry(
                name: "Movie \(index)",
                type: .movie,
                tmdbID: index
            )
        }
        for entry in library {
            try repository.newEntry(entry)
        }

        let fetcher = makeLibraryMetadataRefreshTestFetcher()
        let latestInfo = try await fetcher.latestInfo(
            entryType: .movie,
            tmdbID: 1,
            language: .english,
            posterLanguage: .originalLanguage
        )
        #expect(latestInfo.0.name == "Fight Club")

        var applyCallCount = 0
        var completions: [LibraryRefreshCompletion] = []
        let reporter = LibraryRefreshReporter { event in
            if case .refreshComplete(let completion) = event {
                completions.append(completion)
            }
        }
        let refresher = LibraryMetadataRefresher(
            repository: repository,
            applyMetadataRefresh: { updates, _ in
                applyCallCount += 1
                if applyCallCount == 2 {
                    throw TestApplyError.failed
                }
                let expectedUpdateCount = 8
                #expect(updates.count == expectedUpdateCount)
                return LibraryMetadataRefreshApplyResult(
                    writtenCount: updates.count,
                    skippedCount: 0
                )
            }
        )

        await refresher.refreshInfos(
            for: library,
            fetcher: fetcher,
            language: .english,
            posterLanguage: .originalLanguage,
            options: .init(
                reporter: reporter,
                prefetchImages: false
            )
        )

        #expect(applyCallCount == 2)
        #expect(completions.count == 1)
        #expect(completions[0].state == .partialComplete)
        #expect(completions[0].successfulItemCount == 8)
        #expect(completions[0].failedItemCount == 9)
    }

    @Test @MainActor func testRefreshInfosDoesNotStartNextChunkBeforeCurrentChunkCompletes()
        async throws
    {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let library = (1...9).map { index in
            AnimeEntry(
                name: "Movie \(index)",
                type: .movie,
                tmdbID: index
            )
        }
        for entry in library {
            try repository.newEntry(entry)
        }

        let probe = MetadataFetchConcurrencyProbe()
        let httpClient = RecordingTMDbHTTPClient { request in
            try await probe.recordRequest(path: request.url.path)
            return HTTPResponse(data: libraryMetadataRefreshFixtureData(for: request.url.path))
        }
        let fetcher = InfoFetcher(
            client: TMDbClient(
                apiKey: "test-key",
                httpClient: httpClient,
                configuration: .default
            ),
            fetchTMDbResponseData: { path in
                try await probe.recordRequest(path: path)
                return libraryMetadataRefreshFixtureData(for: path)
            }
        )
        let refresher = LibraryMetadataRefresher(
            repository: repository,
            applyMetadataRefresh: { updates, _ in
                #expect(updates.count <= 8)
                return LibraryMetadataRefreshApplyResult(
                    writtenCount: updates.count,
                    skippedCount: 0
                )
            }
        )

        await refresher.refreshInfos(
            for: library,
            fetcher: fetcher,
            language: .english,
            posterLanguage: .originalLanguage,
            options: .init(
                reporter: .silent,
                prefetchImages: false
            )
        )

        #expect(!(await probe.startedNinthMovieBeforeFirstMovieReturned))
    }
}
