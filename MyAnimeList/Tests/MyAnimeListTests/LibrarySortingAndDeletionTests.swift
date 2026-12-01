//
//  LibrarySortingAndDeletionTests.swift
//  MyAnimeListTests
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/5/10.
//

import Foundation
import Testing

@testable import DataProvider
@testable import LibrarySync
@testable import MyAnimeList

struct LibrarySortingAndDeletionTests {
    @Test @MainActor func testRefreshLibraryCanonicalizesVisibleDuplicateIdentities() throws {
        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
        let scope = LibraryBrowseScope(store: store)
        let olderEntry = AnimeEntry(
            name: "Duplicate Movie",
            type: .movie,
            tmdbID: 500_001,
            dateSaved: referenceDate(year: 2026, month: 1, day: 1)
        )
        let newerEntry = AnimeEntry(
            name: "Duplicate Movie",
            type: .movie,
            tmdbID: 500_001,
            dateSaved: referenceDate(year: 2026, month: 1, day: 2)
        )

        try store.repository.newEntry(olderEntry)
        try store.repository.newEntry(newerEntry)
        try store.refreshLibrary()

        #expect(store.requiresDuplicateRepair)
        #expect(store.library.count == 1)
        #expect(store.library.first === newerEntry)
        #expect(scope.displayItems.map(\.id) == [newerEntry.libraryIdentity])
        #expect(store.duplicateEntryGroups.count == 1)
        #expect(store.duplicateEntryGroups.first?.entries.count == 2)
        #expect(store.duplicateEntryGroups.first?.recommendedEntry === newerEntry)
        #expect(store.libraryCloudSyncPolicyBlockReason() == .duplicateRepairRequired)
    }

    @Test @MainActor func testDuplicateRepairKeepsSelectedEntryWithoutQueuingTombstone()
        async throws
    {
        let defaults = UserDefaults(suiteName: #function)!
        defer { defaults.removePersistentDomain(forName: #function) }

        let store = LibraryStore(
            dataProvider: DataProvider(inMemory: true),
            preferences: LibraryPreferences(defaults: defaults)
        )
        store.updateLibraryCloudSyncStatus { status in
            status.isEnabled = true
            status.bootstrapState = .completed
        }

        let keeper = AnimeEntry(
            name: "Series to Keep",
            type: .series,
            tmdbID: 500_002,
            dateSaved: referenceDate(year: 2026, month: 1, day: 1)
        )
        let discarded = AnimeEntry(
            name: "Series to Remove",
            type: .series,
            tmdbID: 500_002,
            dateSaved: referenceDate(year: 2026, month: 1, day: 2)
        )
        let childSeason = AnimeEntry(
            name: "Child Season",
            type: .season(seasonNumber: 1, parentSeriesID: 500_002),
            tmdbID: 500_003
        )
        childSeason.parentSeriesEntry = discarded
        discarded.updateEpisodeNote(at: .init(seasonNumber: 1, episodeNumber: 4), text: "Kept annotation")
        let keptBookmark = EpisodeNoteAnchor(seasonNumber: 1, episodeNumber: 4)
        let removedBookmark = EpisodeNoteAnchor(seasonNumber: 1, episodeNumber: 5)
        let earlier = referenceDate(year: 2026, month: 1, day: 1)
        let later = referenceDate(year: 2026, month: 1, day: 2)
        discarded.setEpisodeBookmarked(true, at: keptBookmark, date: earlier)
        keeper.setEpisodeBookmarked(true, at: removedBookmark, date: earlier)
        discarded.setEpisodeBookmarked(true, at: removedBookmark, date: earlier)
        discarded.setEpisodeBookmarked(false, at: removedBookmark, date: later)

        try store.repository.newEntry(keeper)
        try store.repository.newEntry(discarded)
        try store.repository.newEntry(childSeason)
        try store.refreshLibrary()

        let identity = keeper.libraryIdentity
        try store.syncChangeRecorder.dirtyQueueStore.setPendingDelete(
            .init(tombstone: .init(entry: discarded))
        )

        // A resolution already running in another window must block this one, not race it.
        store.isResolvingDuplicateEntryGroup = true
        await #expect(throws: LibraryDuplicateRepairError.repairInProgress) {
            try await store.resolveDuplicateEntryGroup(identity, keeping: discarded)
        }
        #expect(
            try store.dataProvider.getAllModels(ofType: AnimeEntry.self)
                .filter { $0.libraryIdentity == identity }.count == 2
        )
        store.isResolvingDuplicateEntryGroup = false

        try await store.resolveDuplicateEntryGroup(identity, keeping: keeper)

        #expect(!store.isResolvingDuplicateEntryGroup)
        let storedEntries = try store.dataProvider.getAllModels(ofType: AnimeEntry.self)
        #expect(storedEntries.filter { $0.libraryIdentity == identity }.count == 1)
        #expect(storedEntries.contains { $0 === keeper })
        #expect(childSeason.parentSeriesEntry === keeper)
        #expect(keeper.episodeNote(at: .init(seasonNumber: 1, episodeNumber: 4))?.text == "Kept annotation")
        #expect(childSeason.isEpisodeBookmarked(at: keptBookmark))
        #expect(keeper.storedEpisodeBookmarks.map(\.isBookmarked) == [true, false])
        #expect(!store.requiresDuplicateRepair)
        #expect(store.library.contains { $0 === keeper })

        let queuedEntries = store.syncChangeRecorder.dirtyQueueStore.load().entries
        let repairedIdentityWork = queuedEntries.filter { $0.identity == identity }
        #expect(repairedIdentityWork.count == 1)
        #expect(
            repairedIdentityWork.allSatisfy {
                if case .upsert = $0 { return true }
                return false
            }
        )
    }

    @Test @MainActor func testBatchDeletionRefreshesOnceAndKeepsUnselectedEntries() throws {
        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
        let entries = (1...3).map { AnimeEntry(name: "Entry \($0)", type: .movie, tmdbID: 510_000 + $0) }
        for entry in entries {
            try store.repository.newEntry(entry)
        }
        let deletedIDs = Set(entries.prefix(2).map(\.libraryIdentity))
        let revision = store.libraryRevision

        #expect(store.deleteEntries(Array(entries.prefix(2))))

        #expect(store.libraryRevision == revision + 1)
        #expect(store.library.map(\.libraryIdentity) == [entries[2].libraryIdentity])
        let tombstoneIDs = Set(
            store.syncChangeRecorder.dirtyQueueStore.load().entries.compactMap { entry in
                if case .delete(let pending) = entry { return pending.identity }
                return nil
            })
        #expect(tombstoneIDs == deletedIDs)
    }

    @Test @MainActor func testDeletingSeriesWithSeasonHidesParentAndPreservesRelationship() throws {
        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
        let parent = AnimeEntry(name: "Frieren", type: .series, tmdbID: 530_001)
        let season = AnimeEntry(
            name: "Season 1",
            type: .season(seasonNumber: 1, parentSeriesID: parent.tmdbID),
            tmdbID: 530_002
        )
        season.parentSeriesEntry = parent
        try store.repository.newEntry(parent)
        try store.repository.newEntry(season)

        #expect(store.deleteEntry(parent))

        #expect(!parent.onDisplay)
        #expect(season.parentSeriesEntry === parent)
        #expect(season.displayName == "Frieren")
        #expect(store.repository.existingEntry(identity: parent.libraryIdentity) === parent)
        #expect(store.library.map(\.libraryIdentity) == [season.libraryIdentity])
        let parentQueueEntry = store.syncChangeRecorder.dirtyQueueStore.load().entries.first {
            $0.identity == parent.libraryIdentity
        }
        #expect(parentQueueEntry != nil)
        if case .upsert? = parentQueueEntry {
        } else {
            Issue.record("Hiding a parent must queue an upsert, not a delete")
        }
    }

    @Test @MainActor func testBatchDeletionKeepsParentOnlyForSurvivingSeason() throws {
        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
        let retainedParent = AnimeEntry(name: "Retained Parent", type: .series, tmdbID: 531_001)
        let retainedSeason = AnimeEntry(
            name: "Season 1", type: .season(seasonNumber: 1, parentSeriesID: retainedParent.tmdbID),
            tmdbID: 531_002
        )
        retainedSeason.parentSeriesEntry = retainedParent
        let deletedParent = AnimeEntry(name: "Deleted Parent", type: .series, tmdbID: 532_001)
        let deletedSeason = AnimeEntry(
            name: "Season 1", type: .season(seasonNumber: 1, parentSeriesID: deletedParent.tmdbID),
            tmdbID: 532_002
        )
        deletedSeason.parentSeriesEntry = deletedParent
        for entry in [retainedParent, retainedSeason, deletedParent, deletedSeason] {
            try store.repository.newEntry(entry)
        }

        #expect(store.deleteEntries([retainedParent, deletedParent, deletedSeason]))

        let storedEntries = try store.dataProvider.getAllModels(ofType: AnimeEntry.self)
        #expect(storedEntries.count == 2)
        #expect(storedEntries.contains { $0 === retainedParent })
        #expect(storedEntries.contains { $0 === retainedSeason })
        #expect(!retainedParent.onDisplay)
        #expect(retainedSeason.parentSeriesEntry === retainedParent)
        let tombstoneIDs = Set(
            store.syncChangeRecorder.dirtyQueueStore.load().entries.compactMap { entry in
                if case .delete(let pending) = entry { return pending.identity }
                return nil
            })
        #expect(tombstoneIDs == Set([deletedParent.libraryIdentity, deletedSeason.libraryIdentity]))
    }

    @Test @MainActor func testBatchDeletionRollsBackModelsAndQueueOnSaveFailure() throws {
        struct SaveFailure: Error {}
        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
        let entries = (1...2).map { AnimeEntry(name: "Entry \($0)", type: .movie, tmdbID: 520_000 + $0) }
        for entry in entries {
            try store.repository.newEntry(entry)
        }
        let initialQueue = store.syncChangeRecorder.dirtyQueueStore.load()
        var saves = 0
        let repository = LibraryRepository(
            dataProvider: store.dataProvider,
            syncChangeRecorder: store.syncChangeRecorder,
            transactionSaver: { _ in
                saves += 1
                throw SaveFailure()
            }
        )

        #expect(throws: SaveFailure.self) { try repository.deleteEntries(entries) }

        #expect(saves == 1)
        #expect(try repository.visibleLibraryEntries().count == 2)
        #expect(store.syncChangeRecorder.dirtyQueueStore.load() == initialQueue)
    }

    @Test @MainActor func testScrollBookmarkHoldsWhileSettlingAndFallsBackToNeighbors() {
        let ids = (1...5).map { LibraryEntryIdentity(entryType: .movie, tmdbID: $0) }
        let bookmark = LibraryScrollBookmark()

        // A restore or command holds the bookmark until the user scrolls.
        bookmark.record(ids[2], order: ids)
        bookmark.settle(on: ids[3], order: ids)
        bookmark.record(ids[1], order: ids)
        #expect(bookmark.entryID == ids[3])
        bookmark.userDidScroll()
        bookmark.record(ids[2], order: ids)
        #expect(bookmark.entryID == ids[2])

        // A removed entry restores to the one that takes its place, then the one before it.
        #expect(bookmark.target(in: ids) == ids[2])
        #expect(bookmark.target(in: [ids[0], ids[1], ids[3], ids[4]]) == ids[3])
        #expect(bookmark.target(in: [ids[0], ids[1]]) == ids[1])
        #expect(bookmark.target(in: []) == nil)
    }

    @Test @MainActor func testWatchStatusGroupingUsesCurrentSortWithinBuckets() throws {
        try withRestoredLibrarySortingPreferences {
            let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
            let scope = LibraryBrowseScope(store: store)
            scope.groupStrategy = .watchStatus
            scope.sortStrategy = .dateSaved
            scope.sortReversed = false
            store.hideDroppedByDefault = false

            let entries = [
                makeLibraryEntry(name: "Watched Early", tmdbID: 31, watchStatus: .watched, daySaved: 1),
                makeLibraryEntry(name: "Watching Early", tmdbID: 11, watchStatus: .watching, daySaved: 2),
                makeLibraryEntry(name: "Dropped", tmdbID: 41, watchStatus: .dropped, daySaved: 3),
                makeLibraryEntry(name: "Watching Late", tmdbID: 12, watchStatus: .watching, daySaved: 4),
                makeLibraryEntry(name: "Planned", tmdbID: 21, watchStatus: .planToWatch, daySaved: 5),
                makeLibraryEntry(name: "Watched Late", tmdbID: 32, watchStatus: .watched, daySaved: 6)
            ]

            #expect(scope.filterAndSort(entries).map(\.tmdbID) == [11, 12, 21, 31, 32, 41])
        }
    }

    @Test @MainActor func testScoreGroupingPlacesUnscoredEntriesLast() throws {
        try withRestoredLibrarySortingPreferences {
            let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
            let scope = LibraryBrowseScope(store: store)
            scope.groupStrategy = .score
            scope.sortStrategy = .dateSaved
            scope.sortReversed = false

            let entries = [
                makeLibraryEntry(name: "Unscored", tmdbID: 61, daySaved: 1),
                makeLibraryEntry(name: "Score Five Early", tmdbID: 51, daySaved: 2, score: 5),
                makeLibraryEntry(name: "Score Three", tmdbID: 31, daySaved: 3, score: 3),
                makeLibraryEntry(name: "Score Two", tmdbID: 21, daySaved: 4, score: 2),
                makeLibraryEntry(name: "Score Five Late", tmdbID: 52, daySaved: 5, score: 5),
                makeLibraryEntry(name: "Score Four", tmdbID: 41, daySaved: 6, score: 4),
                makeLibraryEntry(name: "Score One", tmdbID: 11, daySaved: 7, score: 1),
                makeLibraryEntry(name: "Score Four and a Half", tmdbID: 45, daySaved: 8, score: 4)
            ]
            entries.last?.setEntryScore(EntryScore(halves: 9))

            #expect(scope.filterAndSort(entries).map(\.tmdbID) == [51, 52, 45, 41, 31, 21, 11, 61])
        }
    }

    @Test @MainActor func testFavoriteGroupingKeepsBucketOrderWhenReversed() throws {
        try withRestoredLibrarySortingPreferences {
            let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
            let scope = LibraryBrowseScope(store: store)
            scope.groupStrategy = .favorite
            scope.sortStrategy = .dateSaved
            scope.sortReversed = false

            let favoriteEarly = makeLibraryEntry(
                name: "Favorite Early",
                tmdbID: 71,
                daySaved: 1,
                favorite: true
            )
            let otherEarly = makeLibraryEntry(name: "Other Early", tmdbID: 81, daySaved: 2)
            let favoriteLate = makeLibraryEntry(
                name: "Favorite Late",
                tmdbID: 72,
                daySaved: 3,
                favorite: true
            )
            let otherLate = makeLibraryEntry(name: "Other Late", tmdbID: 82, daySaved: 4)
            let entries = [favoriteEarly, otherEarly, favoriteLate, otherLate]

            #expect(scope.filterAndSort(entries).map(\.tmdbID) == [71, 72, 81, 82])

            scope.sortReversed = true
            #expect(scope.filterAndSort(entries).map(\.tmdbID) == [72, 71, 82, 81])
        }
    }

    @Test @MainActor func testNoGroupingMatchesCurrentFlatSortBehavior() throws {
        try withRestoredLibrarySortingPreferences {
            let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
            let scope = LibraryBrowseScope(store: store)
            scope.groupStrategy = .none
            scope.sortStrategy = .dateSaved
            scope.sortReversed = true

            let entries = [
                makeLibraryEntry(name: "Favorite", tmdbID: 91, daySaved: 1, favorite: true),
                makeLibraryEntry(name: "Watched", tmdbID: 92, watchStatus: .watched, daySaved: 4),
                makeLibraryEntry(name: "Watching", tmdbID: 93, watchStatus: .watching, daySaved: 2),
                makeLibraryEntry(name: "Scored", tmdbID: 94, daySaved: 3, score: 5)
            ]

            let expected = Array(entries.sorted(by: LibraryStore.AnimeSortStrategy.dateSaved.compare).reversed())
            #expect(scope.filterAndSort(entries).map(\.tmdbID) == expected.map(\.tmdbID))
        }
    }

    @Test @MainActor func testAlphabeticalSortUsesEntryNames() throws {
        try withRestoredLibrarySortingPreferences {
            let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
            let scope = LibraryBrowseScope(store: store)
            scope.groupStrategy = .none
            scope.sortStrategy = .alphabetical
            scope.sortReversed = false

            let entries = [
                makeLibraryEntry(name: "Naruto", tmdbID: 101, daySaved: 4),
                makeLibraryEntry(name: "Bleach", tmdbID: 102, daySaved: 3),
                makeLibraryEntry(name: "Attack on Titan", tmdbID: 103, daySaved: 2),
                makeLibraryEntry(name: "Bleach", tmdbID: 104, daySaved: 1)
            ]

            #expect(scope.filterAndSort(entries).map(\.tmdbID) == [103, 104, 102, 101])
        }
    }

    @Test @MainActor func testLibraryOnDisplayRespectsFiltersAndHiddenDroppedState() throws {
        let hideDroppedKey = String.libraryHideDroppedByDefault
        let defaults = UserDefaults.standard
        let originalHideDropped = defaults.object(forKey: hideDroppedKey)

        defer {
            if let originalHideDropped {
                defaults.set(originalHideDropped, forKey: hideDroppedKey)
            } else {
                defaults.removeObject(forKey: hideDroppedKey)
            }
        }

        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
        let scope = LibraryBrowseScope(store: store)
        let favorite = makeLibraryEntry(
            name: "Favorite",
            tmdbID: 201,
            daySaved: 1,
            favorite: true
        )
        let plain = makeLibraryEntry(name: "Plain", tmdbID: 202, daySaved: 2)
        let dropped = makeLibraryEntry(
            name: "Dropped",
            tmdbID: 203,
            watchStatus: .dropped,
            daySaved: 3
        )

        try store.repository.newEntry(favorite)
        try store.repository.newEntry(plain)
        try store.repository.newEntry(dropped)
        try store.refreshLibrary()

        scope.filters = [.favorited]
        #expect(scope.entriesOnDisplay.contains { $0.tmdbID == favorite.tmdbID })
        #expect(!scope.entriesOnDisplay.contains { $0.tmdbID == plain.tmdbID })
        #expect(!scope.entriesOnDisplay.contains { $0.tmdbID == dropped.tmdbID })

        // The cached display list follows unsaved entry edits, not only saves.
        store.repository.toggleFavorite(plain)
        #expect(scope.entriesOnDisplay.contains { $0.tmdbID == plain.tmdbID })
        // Sidebar counts follow the same records.
        #expect(scope.displayCounts.filters[LibraryStore.AnimeFilter.favorited.id] == 2)
        store.repository.toggleFavorite(plain)
        #expect(scope.displayCounts.filters[LibraryStore.AnimeFilter.favorited.id] == 1)
        #expect(!scope.entriesOnDisplay.contains { $0.tmdbID == plain.tmdbID })

        // Edits to child models can miss observation, so the entry's tracking clock alone
        // must invalidate the list.
        let computeCount = scope.displayComputeCount
        let rowBuilds = scope.rowBuildCount
        favorite.markTrackingModified()
        _ = scope.entriesOnDisplay
        #expect(scope.displayComputeCount == computeCount + 1)
        #expect(scope.rowBuildCount == rowBuilds + 1)

        scope.filters = []
        store.hideDroppedByDefault = true
        #expect(!scope.entriesOnDisplay.contains { $0.tmdbID == dropped.tmdbID })
        // A hidden dropped entry counts only under Dropped.
        #expect(scope.displayCounts.all == 2)
        #expect(scope.displayCounts.filters[LibraryStore.AnimeFilter.dropped.id] == 1)

        // Resetting filters for a search jump opts into Dropped without changing the preference.
        scope.filters = [.favorited]
        scope.resetFiltersToReveal(plain.libraryIdentity)
        #expect(scope.filters.isEmpty)
        scope.filters = [.favorited]
        scope.resetFiltersToReveal(dropped.libraryIdentity)
        #expect(scope.filters == [.dropped])
        #expect(store.hideDroppedByDefault)
        scope.filters = []

        store.hideDroppedByDefault = false
        #expect(scope.entriesOnDisplay.contains { $0.tmdbID == dropped.tmdbID })
    }

    @Test @MainActor func testDisplayUpdatesRebuildOnlyTheChangedEntry() throws {
        try withRestoredLibrarySortingPreferences {
            let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
            let scope = LibraryBrowseScope(store: store)
            let entries = ["Alpha", "Bravo", "Charlie"].enumerated().map { index, name in
                let entry = makeLibraryEntry(name: name, tmdbID: 501 + index, daySaved: index + 1)
                entry.detail = AnimeEntryDetail(language: "en-US", title: name, runtimeMinutes: 90)
                return entry
            }
            for entry in entries { try store.repository.newEntry(entry) }
            scope.sortStrategy = .alphabetical
            scope.sortReversed = false
            scope.filters = [.planToWatch]
            let order = scope.displayIDs
            #expect(order == entries.map(\.libraryIdentity))

            // A row-only value rebuilds that row and keeps the order without re-sorting.
            var rowBuilds = scope.rowBuildCount
            entries[0].detail?.runtimeMinutes = 120
            #expect(scope.displayItems.first?.snapshot.primaryMetadata.contains { $0.contains("120") } == true)
            #expect(scope.rowBuildCount == rowBuilds + 1)
            #expect(scope.displayIDs == order)

            // A sort value moves the entry; the other rows are reused.
            rowBuilds = scope.rowBuildCount
            entries[0].name = "Zulu"
            #expect(scope.displayIDs == [entries[1], entries[2], entries[0]].map(\.libraryIdentity))
            #expect(scope.rowBuildCount <= rowBuilds + 1)

            // A filter input hides the entry.
            entries[1].watchStatus = .watched
            #expect(scope.displayIDs == [entries[2], entries[0]].map(\.libraryIdentity))

            // A refetch can hand out new child-model instances, so it must not leave rows
            // observing the old ones.
            try store.refreshLibrary()
            _ = scope.displayItems
            entries[2].detail?.runtimeMinutes = 150
            #expect(scope.displayItems.first?.snapshot.primaryMetadata.contains { $0.contains("150") } == true)
        }
    }

    @Test @MainActor func testActiveCategoryNarrowsLibraryBeforeFilters() throws {
        let defaults = UserDefaults(suiteName: #function)!
        defer { defaults.removePersistentDomain(forName: #function) }
        let store = LibraryStore(
            dataProvider: DataProvider(inMemory: true),
            preferences: LibraryPreferences(defaults: defaults)
        )
        let scope = LibraryBrowseScope(store: store)
        let favoriteMember = makeLibraryEntry(name: "Member", tmdbID: 301, daySaved: 1, favorite: true)
        let plainMember = makeLibraryEntry(name: "Plain Member", tmdbID: 302, daySaved: 2)
        let outsider = makeLibraryEntry(name: "Outsider", tmdbID: 303, daySaved: 3, favorite: true)
        for entry in [favoriteMember, plainMember, outsider] {
            try store.repository.newEntry(entry)
        }
        try store.refreshLibrary()

        store.categoriesEnabled = true
        let category = try #require(store.createCategory(named: " Isekai "))
        #expect(category.name == "Isekai")
        LibraryBatchAction.category(category.id, isMember: true, knownCategoryIDs: store.knownCategoryIDs)
            .apply(to: [favoriteMember, plainMember])

        scope.activeCategoryID = category.id
        #expect(Set(scope.entriesOnDisplay.map(\.tmdbID)) == [301, 302])
        // Search duplicate detection still sees entries the category hides.
        #expect(store.containsEntry(outsider.libraryIdentity))
        scope.filters = [.favorited]
        #expect(scope.entriesOnDisplay.map(\.tmdbID) == [301])
        // A search jump leaves the category itself, so only the filters decide whether it can land.
        #expect(scope.canRevealEntry(outsider.libraryIdentity))
        #expect(!scope.canRevealEntry(plainMember.libraryIdentity))

        // Turning the feature off shows All again but keeps memberships.
        scope.filters = []
        store.categoriesEnabled = false
        #expect(scope.activeCategoryID == nil)
        #expect(scope.entriesOnDisplay.count == 3)
        #expect(favoriteMember.categoryIDs == [category.id])

        // Deleting a category leaves stale IDs; the next membership write drops them.
        store.categoriesEnabled = true
        let other = try #require(store.createCategory(named: "Comfort"))
        scope.activeCategoryID = category.id
        store.deleteCategory(category.id)
        #expect(scope.activeCategoryID == nil)
        #expect(store.categoryEntryCounts[category.id] == nil)
        LibraryBatchAction.category(other.id, isMember: true, knownCategoryIDs: store.knownCategoryIDs)
            .apply(to: [favoriteMember])
        #expect(favoriteMember.categoryIDs == [other.id])
        #expect(plainMember.categoryIDs == [category.id])
    }

    // Each window owns its browse state; preferences only seed new windows (docs-ai 028).
    @Test @MainActor func testWindowScopesAreIndependentAndSeedFromPreferences() throws {
        let defaults = UserDefaults(suiteName: #function)!
        defer { defaults.removePersistentDomain(forName: #function) }
        let store = LibraryStore(
            dataProvider: DataProvider(inMemory: true),
            preferences: LibraryPreferences(defaults: defaults)
        )
        store.defaultFilters = [.favorited]
        store.sortStrategy = .dateSaved
        let favorite = makeLibraryEntry(name: "Favorite", tmdbID: 501, daySaved: 1, favorite: true)
        let plain = makeLibraryEntry(name: "Plain", tmdbID: 502, daySaved: 2)
        try store.repository.newEntry(favorite)
        try store.repository.newEntry(plain)
        try store.refreshLibrary()

        let first = LibraryBrowseScope(store: store)
        let second = LibraryBrowseScope(store: store)
        #expect(first.filters == [.favorited])
        #expect(first.sortStrategy == .dateSaved)

        // Narrowing or revealing in one window leaves the other alone.
        second.resetFiltersToReveal(plain.libraryIdentity)
        #expect(second.entriesOnDisplay.count == 2)
        #expect(first.entriesOnDisplay.map(\.tmdbID) == [501])

        // A window's sort choice seeds the next window without re-sorting open ones.
        first.sortStrategy = .alphabetical
        #expect(store.sortStrategy == .alphabetical)
        #expect(second.sortStrategy == .dateSaved)
        #expect(LibraryBrowseScope(store: store).sortStrategy == .alphabetical)

        // A preference change from elsewhere, such as iCloud, does not rewrite open windows.
        store.sortStrategy = .dateFinished
        store.reloadPersistedPreferences()
        #expect(first.sortStrategy == .alphabetical)

        // Restored scene state wins over preferences.
        let restored = LibraryBrowseScope(store: store, restoring: first.state)
        #expect(restored.state == first.state)
    }

    @Test @MainActor func testCategoryNamesAndOrder() throws {
        let defaults = UserDefaults(suiteName: #function)!
        defer { defaults.removePersistentDomain(forName: #function) }
        let store = LibraryStore(
            dataProvider: DataProvider(inMemory: true),
            preferences: LibraryPreferences(defaults: defaults)
        )
        let first = try #require(store.createCategory(named: "First"))
        let second = try #require(store.createCategory(named: "Second"))
        let third = try #require(store.createCategory(named: "Third"))

        #expect(store.createCategory(named: "first") == nil)
        #expect(store.createCategory(named: "   ") == nil)
        #expect(!store.renameCategory(second.id, to: "FIRST"))
        #expect(store.renameCategory(second.id, to: "Second Pick"))

        store.moveCategory(third.id, to: first.id)
        #expect(store.categories.map(\.id) == [third.id, first.id, second.id])
        store.moveCategory(third.id, to: second.id)
        #expect(store.categories.map(\.id) == [first.id, second.id, third.id])

        // Definitions and their order persist through preferences.
        let reloaded = LibraryPreferences(defaults: defaults).load().categories
        #expect(reloaded.map(\.name) == ["First", "Second Pick", "Third"])
    }
}
