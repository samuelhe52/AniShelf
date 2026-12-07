//
//  MacLibrarySelectionTests.swift
//  AniShelf
//
//  Created by Claude Code on behalf of Samuel He on 2026/10/16.
//

#if os(macOS)
    import DataProvider
    import Testing

    @testable import MyAnimeList

    @MainActor
    struct MacLibrarySelectionTests {
        private let layout = (1...5).map { LibraryEntryIdentity(entryType: .movie, tmdbID: $0) }

        @Test func clicksReplaceToggleAndExtendFromTheAnchor() {
            let selection = MacLibrarySelection()

            selection.click(layout[1], .replace, layoutIDs: layout)
            selection.click(layout[3], .toggle, layoutIDs: layout)
            #expect(selection.ids == [layout[1], layout[3]])
            #expect(selection.anchor == layout[3])

            // ⇧-click spans from the last plain or ⌘-click, in either direction.
            selection.click(layout[0], .extend, layoutIDs: layout)
            #expect(selection.ids == Set(layout[0...3]))
            #expect(selection.anchor == layout[3])

            selection.click(layout[3], .toggle, layoutIDs: layout)
            #expect(selection.ids == Set(layout[0...2]))
        }

        // Find keeps both its filtered items and their snippets across window updates.
        @Test func findResultFollowsEditsToMatchedText() async throws {
            let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
            var scopeState = LibraryBrowseScope.seedState(from: store)
            scopeState.groupStrategy = .none
            scopeState.sortStrategy = .alphabetical
            scopeState.sortReversed = false
            let scope = LibraryBrowseScope(store: store, restoring: scopeState)
            let lantern = makeLibraryEntry(name: "Lantern Tale", tmdbID: 101, daySaved: 1)
            let harbor = makeLibraryEntry(name: "Harbor Song", tmdbID: 102, daySaved: 2)
            lantern.notes = "Lantern tonight"
            try store.repository.newEntry(lantern)
            try store.repository.newEntry(harbor)
            try store.refreshLibrary()
            let find = MacLibraryFind()

            find.text = "LANTERN"
            try await Task.sleep(for: .milliseconds(400))  // The query follows typing after 200 ms.
            let titleResult = find.visibleResult(in: scope)
            #expect(titleResult.items.map(\.id) == [lantern.libraryIdentity])
            #expect(titleResult.matches[lantern.libraryIdentity]?.field == .name)
            #expect(titleResult.matches[lantern.libraryIdentity]?.highlight == 0..<7)

            harbor.notes = "Lantern festival episode"
            let notesResult = find.visibleResult(in: scope)
            #expect(notesResult.items.map(\.id) == [harbor.libraryIdentity, lantern.libraryIdentity])
            #expect(notesResult.matches[harbor.libraryIdentity]?.field == .notes)
            #expect(notesResult.matches[harbor.libraryIdentity]?.snippet == "Lantern festival episode")

            lantern.name = "Renamed"
            let renamedResult = find.visibleResult(in: scope)
            #expect(renamedResult.items.map(\.id) == notesResult.items.map(\.id))
            #expect(renamedResult.matches[lantern.libraryIdentity]?.field == .notes)
            #expect(renamedResult.matches[lantern.libraryIdentity]?.snippet == "Lantern tonight")

            lantern.notes = ""
            #expect(find.visibleResult(in: scope).items.map(\.id) == [harbor.libraryIdentity])

            // Each entry's registration outlives the query that made it.
            find.text = "festival"
            try await Task.sleep(for: .milliseconds(400))
            #expect(find.visibleResult(in: scope).items.map(\.id) == [harbor.libraryIdentity])
            lantern.notes = "Festival night"
            #expect(
                find.visibleResult(in: scope).items.map(\.id) == [harbor.libraryIdentity, lantern.libraryIdentity])

            find.clear()
            let clearedResult = find.visibleResult(in: scope)
            #expect(clearedResult.items.map(\.id) == scope.displayIDs)
            #expect(clearedResult.matches.isEmpty)
        }

        @Test func extendWithoutAnAnchorSelectsOnlyTheClickedEntry() {
            let selection = MacLibrarySelection()

            selection.click(layout[2], .extend, layoutIDs: layout)

            #expect(selection.ids == [layout[2]])
            #expect(selection.single == layout[2])
        }

        @Test func arrowMovesStartAtTheFirstEntryAndStopAtEdges() {
            let selection = MacLibrarySelection()

            #expect(selection.move(by: 1, in: layout) == layout[0])
            #expect(selection.move(by: -1, in: layout) == nil)
            #expect(selection.ids == [layout[0]])

            // A batch collapses to one entry, moving from where the last click was.
            selection.click(layout[2], .replace, layoutIDs: layout)
            selection.click(layout[4], .extend, layoutIDs: layout)
            #expect(selection.move(by: 1, in: layout) == layout[3])
            #expect(selection.ids == [layout[3]])
        }

        @Test func pruningKeepsOnlyVisibleEntriesAndDropsAStaleAnchor() {
            let selection = MacLibrarySelection()
            selection.select([layout[0]])
            selection.click(layout[2], .toggle, layoutIDs: layout)

            selection.prune(keeping: [layout[0], layout[1]])

            #expect(selection.ids == [layout[0]])
            #expect(selection.anchor == layout[0])

            selection.prune(keeping: [])
            #expect(selection.isEmpty)
            #expect(selection.anchor == nil)
        }
    }
#endif
