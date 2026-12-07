//
//  LibraryRelationshipAndConversionTests.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/6/12.
//

import Foundation
import SwiftData
import Testing

@testable import DataProvider
@testable import MyAnimeList

struct LibraryRelationshipAndConversionTests {
    let fetcher = InfoFetcher()

    @MainActor let dataProviderForPreview = DataProvider.forPreview

    @Test @MainActor func testParentChildRelationshipInference() async throws {
        let dataProvider = dataProviderForPreview
        let parent = AnimeEntry.frieren
        let season = AnimeEntry(
            name: "Sousou no Frieren: Season 1",
            type: .season(seasonNumber: 1, parentSeriesID: parent.tmdbID),
            tmdbID: 400234
        )
        season.parentSeriesEntry = parent
        #expect(parent.parentSeriesEntry == nil, "Parent should not have a parent before insertion")
        try dataProvider.dataHandler.newEntry(season)
    }

    @Test @MainActor func testExistingEntryPrefersReferencedHiddenParentOverOrphanDuplicate() throws {
        let dataProvider = DataProvider(inMemory: true)
        let repository = LibraryRepository(dataProvider: dataProvider)

        let orphanHiddenParent = AnimeEntry(
            name: "Orphan Hidden Parent",
            type: .series,
            tmdbID: 209867,
            dateSaved: referenceDate(year: 2026, month: 5, day: 1)
        )
        orphanHiddenParent.onDisplay = false
        try repository.newEntry(orphanHiddenParent)

        let referencedHiddenParent = AnimeEntry(
            name: "Referenced Hidden Parent",
            type: .series,
            tmdbID: 209867,
            dateSaved: referenceDate(year: 2026, month: 5, day: 2)
        )
        referencedHiddenParent.onDisplay = false
        try repository.newEntry(referencedHiddenParent)

        let seasonEntry = AnimeEntry(
            name: "Frieren Season 1",
            type: .season(seasonNumber: 1, parentSeriesID: 209867),
            tmdbID: 307972,
            dateSaved: referenceDate(year: 2026, month: 5, day: 3)
        )
        seasonEntry.parentSeriesEntry = referencedHiddenParent
        try repository.newEntry(seasonEntry)

        let resolvedEntry = try #require(
            repository.existingEntry(
                identity: .init(entryType: .series, tmdbID: 209867)
            )
        )
        #expect(resolvedEntry.id == referencedHiddenParent.id)
    }

    @Test @MainActor func testExistingEntryByIdentityIgnoresDifferentTypesWithSameTMDbID() throws {
        let dataProvider = DataProvider(inMemory: true)
        let repository = LibraryRepository(dataProvider: dataProvider)

        let seriesEntry = AnimeEntry(
            name: "Series Duplicate",
            type: .series,
            tmdbID: 209867,
            dateSaved: referenceDate(year: 2026, month: 5, day: 1)
        )
        try repository.newEntry(seriesEntry)

        let movieEntry = AnimeEntry(
            name: "Movie Duplicate",
            type: .movie,
            tmdbID: 209867,
            dateSaved: referenceDate(year: 2026, month: 5, day: 2)
        )
        try repository.newEntry(movieEntry)

        let resolvedEntry = try #require(repository.existingEntry(identity: seriesEntry.libraryIdentity))
        #expect(resolvedEntry.id == seriesEntry.id)
    }

    @Test @MainActor func testExistingEntryByRawIdentityRestoresTheExactLocalEntry() throws {
        let dataProvider = DataProvider(inMemory: true)
        let repository = LibraryRepository(dataProvider: dataProvider)

        let seriesEntry = AnimeEntry(
            name: "Series Duplicate",
            type: .series,
            tmdbID: 209867
        )
        try repository.newEntry(seriesEntry)

        let movieEntry = AnimeEntry(
            name: "Movie Duplicate",
            type: .movie,
            tmdbID: 209867
        )
        try repository.newEntry(movieEntry)

        let resolvedEntry = try #require(
            repository.existingEntry(identityRawID: seriesEntry.libraryIdentity.rawID)
        )
        #expect(resolvedEntry.id == seriesEntry.id)
        #expect(repository.existingEntry(identityRawID: "invalid") == nil)
    }

    @Test @MainActor func testExistingEntryByRawIdentityResolvesHiddenLocalEntry() throws {
        let dataProvider = DataProvider(inMemory: true)
        let repository = LibraryRepository(dataProvider: dataProvider)

        let hiddenEntry = AnimeEntry(
            name: "Hidden Parent",
            type: .series,
            tmdbID: 209868
        )
        hiddenEntry.setDisplayState(false)
        try repository.newEntry(hiddenEntry)

        let resolvedEntry = try #require(
            repository.existingEntry(identityRawID: hiddenEntry.libraryIdentity.rawID)
        )
        #expect(resolvedEntry.id == hiddenEntry.id)
    }

    @Test @MainActor func testConvertSeasonToSeriesPreservesScoreAndDateTrackingSetting() async throws {
        let dataProvider = DataProvider(inMemory: true)
        var transactionSaveCount = 0
        let repository = LibraryRepository(
            dataProvider: dataProvider,
            transactionSaver: { context in
                transactionSaveCount += 1
                try context.save()
            }
        )
        let converter = LibraryEntryConverter(repository: repository)
        let seasonEntry = AnimeEntry(
            name: "Frieren Season 1",
            type: .season(seasonNumber: 1, parentSeriesID: 209867),
            tmdbID: 400_234
        )
        seasonEntry.setScore(5)
        seasonEntry.isDateTrackingEnabled = false
        seasonEntry.dateStarted = referenceDate(year: 2026, month: 5, day: 1)
        seasonEntry.dateFinished = referenceDate(year: 2026, month: 5, day: 2)
        seasonEntry.notes = "Season-side score"
        seasonEntry.updateCategoryMembership("category-a", isMember: true)
        try repository.newEntry(seasonEntry)

        try await converter.convertSeasonToSeries(
            seasonEntry,
            language: .english,
            posterLanguage: .originalLanguage,
            fetcher: fetcher,
            latestInfoFetcher: makeLatestInfoFetcher()
        )

        let migratedEntries = try dataProvider.getAllModels(ofType: AnimeEntry.self)
        let seriesEntry = try #require(
            migratedEntries.first(where: { $0.tmdbID == 209867 && $0.onDisplay })
        )

        #expect(seriesEntry.score == 5)
        #expect(seriesEntry.notes == "Season-side score")
        #expect(seriesEntry.categoryIDs == ["category-a"])
        #expect(seriesEntry.categoriesUpdatedAt != nil)
        #expect(!seriesEntry.isDateTrackingEnabled)
        #expect(seriesEntry.dateStarted == referenceDate(year: 2026, month: 5, day: 1))
        #expect(seriesEntry.dateFinished == referenceDate(year: 2026, month: 5, day: 2))
        #expect(transactionSaveCount == 1)
    }

    @Test @MainActor func testConvertSeriesToSeasonPreservesScoreAndDateTrackingSetting() async throws {
        let dataProvider = DataProvider(inMemory: true)
        var transactionSaveCount = 0
        let repository = LibraryRepository(
            dataProvider: dataProvider,
            transactionSaver: { context in
                transactionSaveCount += 1
                try context.save()
            }
        )
        let converter = LibraryEntryConverter(repository: repository)
        let seriesEntry = AnimeEntry(
            name: "Frieren",
            type: .series,
            tmdbID: 209867
        )
        seriesEntry.setScore(2)
        seriesEntry.isDateTrackingEnabled = false
        seriesEntry.dateStarted = referenceDate(year: 2026, month: 5, day: 3)
        seriesEntry.dateFinished = referenceDate(year: 2026, month: 5, day: 4)
        seriesEntry.notes = "Series-side score"
        let first = EpisodeNoteAnchor(seasonNumber: 1, episodeNumber: 4)
        let second = EpisodeNoteAnchor(seasonNumber: 2, episodeNumber: 8)
        let removed = EpisodeNoteAnchor(seasonNumber: 1, episodeNumber: 5)
        seriesEntry.updateEpisodeNote(at: .init(seasonNumber: 1, episodeNumber: 4), text: "Season one")
        seriesEntry.updateEpisodeNote(at: .init(seasonNumber: 2, episodeNumber: 8), text: "Season two")
        seriesEntry.setEpisodeBookmarked(true, at: second)
        seriesEntry.setEpisodeBookmarked(true, at: removed)
        seriesEntry.setEpisodeBookmarked(false, at: removed)
        seriesEntry.updateCategoryMembership("category-a", isMember: true)
        try repository.newEntry(seriesEntry)
        let siblingEntry = AnimeEntry(
            name: "Frieren Season 2",
            type: .season(seasonNumber: 2, parentSeriesID: 209867),
            tmdbID: 400_235
        )
        siblingEntry.parentSeriesEntry = seriesEntry
        siblingEntry.notes = "Sibling notes"
        try repository.newEntry(siblingEntry)
        let siblingID = siblingEntry.id
        // Another window or iCloud edits episode state while conversion awaits TMDb.
        let editDuringFetch: @MainActor @Sendable () -> Void = {
            seriesEntry.updateEpisodeNote(at: first, text: "Edited mid-fetch")
            seriesEntry.setEpisodeBookmarked(true, at: first)
        }
        let latestInfoFetcher = makeLatestInfoFetcher()

        try await converter.convertSeriesToSeason(
            seriesEntry,
            seasonNumber: 1,
            language: .english,
            posterLanguage: .originalLanguage,
            fetcher: fetcher,
            latestInfoFetcher: { entryType, tmdbID, language in
                if case .season = entryType { await editDuringFetch() }
                return try await latestInfoFetcher(entryType, tmdbID, language)
            }
        )

        let verificationContext = ModelContext(dataProvider.sharedModelContainer)
        let migratedEntries = try verificationContext.fetch(FetchDescriptor<AnimeEntry>())
        let seasonEntry = try #require(
            migratedEntries.first {
                guard case .season(let seasonNumber, let parentSeriesID) = $0.type else {
                    return false
                }
                return seasonNumber == 1 && parentSeriesID == 209867 && $0.onDisplay
            }
        )
        let hiddenSeriesEntry = try #require(
            migratedEntries.first(where: { $0.tmdbID == 209867 && $0.type == .series && !$0.onDisplay })
        )

        #expect(seasonEntry.score == 2)
        #expect(seasonEntry.notes == "Series-side score")
        #expect(seasonEntry.categoryIDs == ["category-a"])
        #expect(seasonEntry.categoriesUpdatedAt != nil)
        #expect(!seasonEntry.isDateTrackingEnabled)
        #expect(seasonEntry.dateStarted == referenceDate(year: 2026, month: 5, day: 3))
        #expect(seasonEntry.dateFinished == referenceDate(year: 2026, month: 5, day: 4))
        #expect(hiddenSeriesEntry.tmdbID == 209867)
        #expect(hiddenSeriesEntry.episodeNotes.filter { !$0.isEmpty }.count == 2)
        #expect(seasonEntry.episodeNote(at: .init(seasonNumber: 1, episodeNumber: 4))?.text == "Edited mid-fetch")
        let survivingSibling = try #require(migratedEntries.first { $0.id == siblingID })
        #expect(survivingSibling.parentSeriesEntry === hiddenSeriesEntry)
        #expect(Set(hiddenSeriesEntry.childSeasonEntries.map(\.id)) == [seasonEntry.id, siblingID])
        #expect(survivingSibling.onDisplay)
        #expect(survivingSibling.notes == "Sibling notes")
        #expect(survivingSibling.displayName == hiddenSeriesEntry.name)
        #expect(survivingSibling.supportsEpisodeNotes)
        #expect(survivingSibling.episodeNote(at: .init(seasonNumber: 2, episodeNumber: 8))?.text == "Season two")
        #expect(seasonEntry.isEpisodeBookmarked(at: first))
        #expect(survivingSibling.isEpisodeBookmarked(at: second))
        #expect(seasonEntry.storedEpisodeBookmarks.isEmpty)
        let bookmarks = hiddenSeriesEntry.storedEpisodeBookmarks
        #expect(bookmarks.map(\.isBookmarked) == [true, false, true])
        #expect(transactionSaveCount == 1)

        let managedSeason = try #require(repository.existingEntry(identity: seasonEntry.libraryIdentity))
        try await converter.convertSeasonToSeries(
            managedSeason,
            language: .english,
            posterLanguage: .originalLanguage,
            fetcher: fetcher,
            latestInfoFetcher: latestInfoFetcher
        )
        let restoredSeries = try #require(repository.existingEntry(identity: hiddenSeriesEntry.libraryIdentity))
        #expect(restoredSeries.onDisplay)
        #expect(restoredSeries.storedEpisodeBookmarks == bookmarks)
    }

    @Test @MainActor func testConvertSeasonToSeriesRollsBackTheWholeReplacementWhenSaveFails() async throws {
        let dataProvider = DataProvider(inMemory: true)
        var transactionSaveAttempts = 0
        let repository = LibraryRepository(
            dataProvider: dataProvider,
            transactionSaver: { _ in
                transactionSaveAttempts += 1
                throw ConversionTransactionTestError.saveFailed
            }
        )
        let converter = LibraryEntryConverter(repository: repository)
        let parentEntry = AnimeEntry(name: "Frieren", type: .series, tmdbID: 209867)
        parentEntry.updateDisplayState(false)
        parentEntry.notes = "Original parent note"
        try repository.newEntry(parentEntry)

        let seasonEntry = AnimeEntry(
            name: "Frieren Season 1",
            type: .season(seasonNumber: 1, parentSeriesID: 209867),
            tmdbID: 400_234
        )
        seasonEntry.parentSeriesEntry = parentEntry
        seasonEntry.setScore(4)
        seasonEntry.notes = "Season note"
        try repository.newEntry(seasonEntry)

        do {
            try await converter.convertSeasonToSeries(
                seasonEntry,
                language: .english,
                posterLanguage: .originalLanguage,
                fetcher: fetcher,
                latestInfoFetcher: makeLatestInfoFetcher()
            )
            Issue.record("Expected the atomic conversion save to fail")
        } catch is ConversionTransactionTestError {
            // Expected failure.
        }

        let persistedEntries = try dataProvider.getAllModels(ofType: AnimeEntry.self)
        let persistedParent = try #require(persistedEntries.first { $0.id == parentEntry.id })
        let persistedSeason = try #require(persistedEntries.first { $0.id == seasonEntry.id })
        #expect(persistedEntries.count == 2)
        #expect(!persistedParent.onDisplay)
        #expect(persistedParent.notes == "Original parent note")
        #expect(persistedSeason.onDisplay)
        #expect(persistedSeason.score == 4)
        #expect(persistedSeason.notes == "Season note")
        #expect(transactionSaveAttempts == 1)
    }

    @Test @MainActor func testConvertSeriesToSeasonRollsBackTheWholeReplacementWhenSaveFails() async throws {
        let dataProvider = DataProvider(inMemory: true)
        var transactionSaveAttempts = 0
        let repository = LibraryRepository(
            dataProvider: dataProvider,
            transactionSaver: { _ in
                transactionSaveAttempts += 1
                throw ConversionTransactionTestError.saveFailed
            }
        )
        let converter = LibraryEntryConverter(repository: repository)
        let seriesEntry = AnimeEntry(name: "Frieren", type: .series, tmdbID: 209867)
        seriesEntry.setScore(3)
        seriesEntry.notes = "Original series note"
        seriesEntry.updateEpisodeNote(at: .init(seasonNumber: 2, episodeNumber: 8), text: "Season two")
        try repository.newEntry(seriesEntry)
        let siblingEntry = AnimeEntry(
            name: "Frieren Season 2",
            type: .season(seasonNumber: 2, parentSeriesID: 209867),
            tmdbID: 400_235
        )
        siblingEntry.parentSeriesEntry = seriesEntry
        try repository.newEntry(siblingEntry)
        let siblingID = siblingEntry.id

        do {
            try await converter.convertSeriesToSeason(
                seriesEntry,
                seasonNumber: 1,
                language: .english,
                posterLanguage: .originalLanguage,
                fetcher: fetcher,
                latestInfoFetcher: makeLatestInfoFetcher()
            )
            Issue.record("Expected the atomic conversion save to fail")
        } catch is ConversionTransactionTestError {
            // Expected failure.
        }

        let persistedEntries = try dataProvider.getAllModels(ofType: AnimeEntry.self)
        let persistedSeries = try #require(persistedEntries.first { $0.id == seriesEntry.id })
        #expect(persistedEntries.count == 2)
        #expect(persistedSeries.type == .series)
        #expect(persistedSeries.onDisplay)
        #expect(persistedSeries.score == 3)
        #expect(persistedSeries.notes == "Original series note")
        let persistedSibling = try #require(persistedEntries.first { $0.id == siblingID })
        #expect(persistedSibling.parentSeriesEntry === persistedSeries)
        #expect(persistedSeries.childSeasonEntries.map(\.id) == [siblingID])
        #expect(persistedSibling.episodeNote(at: .init(seasonNumber: 2, episodeNumber: 8))?.text == "Season two")
        #expect(transactionSaveAttempts == 1)
    }
}

extension LibraryRelationshipAndConversionTests {
    // Two windows can add the same title, or two seasons of one show, while each add awaits
    // TMDb; the insert must recheck what the other add created (docs-ai 028).
    @Test @MainActor func testConcurrentAddsOfOneTitleCreateOneEntry() async throws {
        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
        let fetcher = makeBarrierFetcher(seasonFetches: FetchBarrier(count: 2), seriesFetches: FetchBarrier(count: 2))

        let first = Task { @MainActor in
            try await store.createNewEntry(tmdbID: 209_867, type: .series, latestInfoFetcher: fetcher) != nil
        }
        let second = Task { @MainActor in
            try await store.createNewEntry(tmdbID: 209_867, type: .series, latestInfoFetcher: fetcher) != nil
        }
        let created = try await [first.value, second.value]

        #expect(created.filter { $0 }.count == 1)
        let rows = try store.dataProvider.getAllModels(ofType: AnimeEntry.self)
        #expect(rows.filter { $0.tmdbID == 209_867 }.count == 1)
    }

    @Test @MainActor func testConcurrentSeasonAddsShareOneParentSeries() async throws {
        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
        let fetcher = makeBarrierFetcher(seasonFetches: FetchBarrier(count: 2), seriesFetches: FetchBarrier(count: 2))

        let first = Task { @MainActor in
            try await store.createNewEntry(
                tmdbID: 400_234, type: .season(seasonNumber: 1, parentSeriesID: 209_867), latestInfoFetcher: fetcher
            ) != nil
        }
        let second = Task { @MainActor in
            try await store.createNewEntry(
                tmdbID: 400_235, type: .season(seasonNumber: 2, parentSeriesID: 209_867), latestInfoFetcher: fetcher
            ) != nil
        }
        let created = try await [first.value, second.value]

        #expect(created == [true, true])
        let rows = try store.dataProvider.getAllModels(ofType: AnimeEntry.self)
        let parents = rows.filter { $0.type == .series && $0.tmdbID == 209_867 }
        #expect(parents.count == 1)
        let seasons = rows.filter { $0.parentSeriesID == 209_867 }
        #expect(seasons.count == 2)
        #expect(seasons.allSatisfy { $0.parentSeriesEntry === parents.first })
    }
}

/// Holds each caller until `count` callers have arrived, so concurrent adds all pass their
/// first existence check before any of them inserts.
fileprivate actor FetchBarrier {
    private let count: Int
    private var arrived = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(count: Int) {
        self.count = count
    }

    func arrive() async {
        arrived += 1
        guard arrived < count else {
            waiters.forEach { $0.resume() }
            waiters = []
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }
}

fileprivate func makeBarrierFetcher(
    seasonFetches: FetchBarrier,
    seriesFetches: FetchBarrier
) -> LibraryEntryLatestInfoFetcher {
    let base = makeLatestInfoFetcher()
    return { entryType, tmdbID, language in
        switch entryType {
        case .series: await seriesFetches.arrive()
        case .season, .movie: await seasonFetches.arrive()
        }
        return try await base(entryType, tmdbID, language)
    }
}

fileprivate enum ConversionTransactionTestError: Error {
    case saveFailed
}

fileprivate func makeLatestInfoFetcher() -> LibraryEntryLatestInfoFetcher {
    { entryType, tmdbID, _ in
        switch entryType {
        case .series:
            return (
                EntryMetadata(
                    name: "Frieren",
                    nameTranslations: [:],
                    overview: nil,
                    overviewTranslations: [:],
                    posterURL: nil,
                    backdropURL: nil,
                    logoURL: nil,
                    tmdbID: tmdbID,
                    onAirDate: nil,
                    linkToDetails: nil,
                    type: .series
                ),
                AnimeEntryDetailDTO(language: "en-US", title: "Frieren")
            )
        case .season(let seasonNumber, let parentSeriesID):
            return (
                EntryMetadata(
                    name: "Frieren Season \(seasonNumber)",
                    nameTranslations: [:],
                    overview: nil,
                    overviewTranslations: [:],
                    posterURL: nil,
                    backdropURL: nil,
                    logoURL: nil,
                    tmdbID: tmdbID,
                    onAirDate: nil,
                    linkToDetails: nil,
                    type: .season(seasonNumber: seasonNumber, parentSeriesID: parentSeriesID)
                ),
                AnimeEntryDetailDTO(language: "en-US", title: "Frieren Season \(seasonNumber)")
            )
        case .movie:
            fatalError("Unexpected movie conversion fetch in LibraryRelationshipAndConversionTests")
        }
    }
}
