//
//  MacLibraryView+Actions.swift
//  AniShelf
//
//  Created by Claude Code on behalf of Samuel He on 2026/10/15.
//

#if os(macOS)
    import DataProvider
    import SwiftUI

    extension MacLibraryView {
        /// The inspector's content: this window's selection, or the timeline's episode.
        ///
        /// The library's inspector stays mounted under the episode, as its page does under the
        /// timeline, and keeps the column's width and toggle.
        var inspector: some View {
            let showsTimeline = scope.showsAiringTimeline
            return ZStack {
                MacLibraryInspector(
                    store: store,
                    selection: selection,
                    displayItems: visibleDisplayItems,
                    detailSessionStore: detailSessionStore,
                    editRequest: $editRequest,
                    scoringEnabled: scoringEnabled,
                    applyBatchAction: applyBatchAction,
                    deleteEntries: deleteEntries,
                    isPresented: inspectorBinding
                )
                .macLibraryPageShown(!showsTimeline)
                if showsTimeline || hasOpenedAiringTimeline {
                    MacAiringTimelineInspector(selection: timelineSelection, openEntry: openDetails)
                        .macLibraryPageShown(showsTimeline)
                }
            }
            // On the stack, not one of its pages: inside one, the column lost its minimum.
            .inspectorColumnWidth(min: 340, ideal: 400, max: 560)
        }

        var windowTitle: Text {
            switch scope.macLibraryScope {
            case .all:
                Text("All Anime")
            case .airingTimeline:
                Text("Recently Airing")
            case .filter(let id):
                if let filter = LibraryStore.AnimeFilter(preferenceID: id) {
                    filter.id == LibraryStore.AnimeFilter.planToWatch.id
                        ? Text("Plan to Watch") : Text(filter.name)
                } else {
                    Text("Library")
                }
            case .category:
                Text(verbatim: scope.activeCategory?.name ?? "")
            case nil:
                scope.filters.count > 1 ? Text("\(scope.filters.count) Filters") : Text("Library")
            }
        }

        /// Reads the selection, so only call it from a view that depends on the selection.
        ///
        /// On the timeline, the library's selection stays out of the menus.
        var commandActions: MacLibraryCommandActions {
            let isLibraryShown = !scope.showsAiringTimeline
            let selectionCount = isLibraryShown ? selection.ids.count : 0
            return MacLibraryCommandActions(
                addAnime: { openSearch(mode: .tmdb) },
                findInLibrary: {
                    scope.showsAiringTimeline = false
                    isLibraryFindFocused = true
                },
                isLibraryShown: isLibraryShown,
                viewStyle: Binding(
                    get: { libraryViewStyle },
                    set: { style in
                        // A view style is the library's: choosing one on the timeline shows it.
                        scope.showsAiringTimeline = false
                        withAnimation(LibraryViewTransitions.libraryViewStyleAnimation()) {
                            libraryViewStyle = style
                        }
                    }
                ),
                isInspectorPresented: isInspectorShown,
                toggleInspector: toggleInspector,
                hasSelection: selectionCount > 0,
                hasBatchSelection: selectionCount > 1,
                selectAll: selectAllDisplayedEntries,
                clearSelection: { selection.select([]) },
                openCategoryManager: openCategoryManager,
                refreshAllMetadata: { showRefreshAllMetadataAlert = true },
                isRefreshingAllMetadata: store.isRefreshingAllMetadata,
                targetEntry: isLibraryShown
                    ? selection.single.flatMap { store.repository.existingEntry(identity: $0) } : nil,
                openDetails: openDetails,
                editEntry: editDetails,
                toggleFavorite: { entry in
                    store.repository.toggleFavorite(entry)
                    if entry.favorite {
                        ToastCenter.global.favorited = true
                    } else {
                        ToastCenter.global.unFavorited = true
                    }
                },
                shareEntry: { actions.presentWorkflow(.sharing($0.libraryIdentity)) },
                switchPoster: { actions.presentWorkflow(.posterSelection($0.libraryIdentity)) },
                deleteEntry: { actions.prepareDeletion(for: $0) },
                deleteSelection: { pendingBatchDeletion = selectedEntries }
            )
        }

        /// The selected entries in layout order.
        private var selectedEntries: [AnimeEntry] {
            let ids = selection.ids
            return visibleDisplayItems.filter { ids.contains($0.id) }.map(\.entry)
        }

        /// Selects an entry and shows it in the inspector, as double-click, Show Details, and
        /// an airing reminder do.
        ///
        /// Scope and Find give way when they hide the entry.
        func revealInInspector(_ id: LibraryEntryIdentity) {
            if !visibleDisplayItems.contains(where: { $0.id == id }) {
                find.clear()
                scope.leaveCategoryToReveal(id)
                if !scope.canRevealEntry(id) { scope.resetFiltersToReveal(id) }
            }
            showInInspector(id)
            browse.requestScroll(to: id)
        }

        /// Makes an entry the selection and shows the inspector, on the library page.
        func showInInspector(_ id: LibraryEntryIdentity) {
            scope.showsAiringTimeline = false
            selection.select([id])
            if !isInspectorShown {
                withAnimation { isInspectorShown = true }
            }
        }

        func selectAllDisplayedEntries() {
            selection.select(Set(visibleDisplayItems.map(\.id)))
        }

        func applyBatchAction(_ entries: [AnimeEntry], _ action: LibraryBatchAction) {
            guard !entries.isEmpty else { return }
            // A desktop selection stays until the user changes it, as in Finder, so several
            // actions can apply to it. Entries the action moves out of scope leave it.
            action.apply(to: entries)
            pruneSelection()
            if entries.count >= 3 { appReview.record(.multiSelectAction) }
        }

        func deleteEntries(_ entries: [AnimeEntry]) {
            guard !entries.isEmpty else { return }
            // The page keeps its position; entries after the deleted ones move up into place.
            guard store.deleteEntries(entries) else { return }
            pruneSelection()
        }

        /// Returns the selection to save for this window's restoration, and remembers a single
        /// selection as the last-inspected entry, which a window without saved state opens on.
        func persistSelection(_ ids: Set<LibraryEntryIdentity>) -> String {
            if ids != lastAppliedSelection { selectionAcceptsRestoration = false }
            if ids.isEmpty {
                persistedLastInspectorDetailEntryIdentity = nil
            } else if ids.count == 1, let id = ids.first {
                persistedLastInspectorDetailEntryIdentity = id.rawID
            }
            return Self.storedSelectionValue(ids)
        }

        /// Records that the user changed the Find text, after which restored text no longer applies.
        func findTextDidChange(_ text: String) {
            // Restoring Find is not typing: a cold widget launch may already show the timeline.
            guard !findAcceptsRestoration || text != lastAppliedFindText else { return }
            findAcceptsRestoration = false
            // Find searches the library, so typing on the timeline shows the library.
            if !text.isEmpty, scope.showsAiringTimeline { scope.showsAiringTimeline = false }
        }

        /// Restores this window's Find text and selection, falling back to the last-inspected
        /// entry for a window that has never saved a selection.
        func restoreWindowState(storedFindText: String, storedSelection: String?) {
            if findAcceptsRestoration, find.text.isEmpty, !storedFindText.isEmpty {
                find.text = storedFindText
            }
            lastAppliedFindText = find.text
            if selection.isEmpty {
                if let storedSelection {
                    pendingRestoredSelection = Self.rawIDs(in: storedSelection)
                    selectVisible(pendingRestoredSelection ?? [])
                } else if let rawID = persistedLastInspectorDetailEntryIdentity {
                    selectVisible([rawID])
                }
            }
            lastAppliedSelection = selection.ids
        }

        /// Applies Find text restored after the window appeared; once the user has typed, the
        /// live text replaces it instead.
        ///
        /// Returns the text to store in its place, if any.
        func restoreFindText(_ text: String) -> String? {
            guard find.text != text else { return nil }
            if findAcceptsRestoration {
                lastAppliedFindText = text
                find.text = text
                return nil
            }
            return find.text
        }

        /// Applies a selection restored after the window appeared; once the user has changed the
        /// selection, the live selection replaces it instead.
        ///
        /// Returns the selection to store in its place, if any.
        func restoreSelection(fromStored stored: String) -> String? {
            let rawIDs = Self.rawIDs(in: stored)
            // An echo of this window's own save, which may hold only the part of a restored
            // selection shown so far, must not replace the pending restoration.
            guard rawIDs != Set(selection.ids.map(\.rawID)) else { return nil }
            if acceptsSelectionRestoration {
                pendingRestoredSelection = rawIDs
                applyPendingRestoredSelection()
                return nil
            }
            return Self.storedSelectionValue(selection.ids)
        }

        /// Whether a restored selection may still apply: the user has changed none of the
        /// selection, the scope, or Find, all of which decide what the selection can show.
        ///
        /// The live comparison also catches a click whose persistence has not run yet.
        private var acceptsSelectionRestoration: Bool {
            selectionAcceptsRestoration && selection.ids == lastAppliedSelection
                && findAcceptsRestoration && scope.acceptsSceneRestoration
        }

        /// Reselects the restored entries this window now shows, as its restored scope and Find
        /// settle.
        ///
        /// Returns `false`, leaving ordinary pruning, once restoration has closed or when nothing
        /// is pending.
        @discardableResult
        func applyPendingRestoredSelection() -> Bool {
            guard acceptsSelectionRestoration, let pendingRestoredSelection else { return false }
            selectVisible(pendingRestoredSelection)
            lastAppliedSelection = selection.ids
            return true
        }

        /// Selects the entries with these raw IDs that this window shows.
        private func selectVisible(_ rawIDs: Set<String>) {
            let ids = Set(visibleDisplayItems.lazy.map(\.id).filter { rawIDs.contains($0.rawID) })
            if ids != selection.ids { selection.select(ids) }
        }

        private static func rawIDs(in stored: String) -> Set<String> {
            Set(stored.split(separator: "\n").map(String.init))
        }

        private static func storedSelectionValue(_ ids: Set<LibraryEntryIdentity>) -> String {
            ids.map(\.rawID).sorted().joined(separator: "\n")
        }
    }

    /// The window state that depends on the selection.
    ///
    /// Kept out of `MacLibraryView`'s body so a click does not recompute the library's display items.
    struct MacLibrarySelectionObservers: ViewModifier {
        let selection: MacLibrarySelection
        let makeCommandActions: () -> MacLibraryCommandActions?

        func body(content: Content) -> some View {
            content
                .focusedSceneValue(\.macLibraryCommands, makeCommandActions())
        }
    }

    /// Owns the window's saved Find text and selection, and observes the live values to save them.
    ///
    /// `MacLibraryView` keeps the restoration rules. Holding the scene storage here keeps every
    /// keystroke and selection change from updating the whole window, whose body filters the
    /// library for Find.
    struct MacLibrarySceneStorage: ViewModifier {
        @SceneStorage("libraryFind") private var storedFindText = ""
        /// Newline-separated raw IDs; `nil` until the window first saves one, so a new window
        /// falls back to the last-inspected entry.
        @SceneStorage("librarySelection") private var storedSelection: String?

        let find: MacLibraryFind
        let selection: MacLibrarySelection
        let restoreWindowState: (_ storedFindText: String, _ storedSelection: String?) -> Void
        let findTextDidChange: (String) -> Void
        let restoreFindText: (String) -> String?
        let restoreSelection: (String) -> String?
        let persistSelection: (Set<LibraryEntryIdentity>) -> String

        func body(content: Content) -> some View {
            content
                .onAppear { restoreWindowState(storedFindText, storedSelection) }
                .onChange(of: find.text) { _, text in
                    findTextDidChange(text)
                    storedFindText = text
                }
                // Scene storage is restored a moment after the window appears.
                .onChange(of: storedFindText) { _, text in
                    if let replacement = restoreFindText(text) { storedFindText = replacement }
                }
                .onChange(of: storedSelection) { _, stored in
                    guard let stored, let replacement = restoreSelection(stored) else { return }
                    storedSelection = replacement
                }
                .onChange(of: selection.ids) { _, ids in storedSelection = persistSelection(ids) }
        }
    }

    /// The window subtitle: the selection count during a batch selection, else the entry count.
    struct MacLibrarySubtitle: ViewModifier {
        let selection: MacLibrarySelection
        let visibleCount: Int
        let showsAiringTimeline: Bool

        func body(content: Content) -> some View {
            // One modifier for both pages: branching on the page would rebuild the content.
            let selectedCount = selection.ids.count
            content.navigationSubtitle(
                showsAiringTimeline
                    ? AiringTimelineSummary.text ?? Text(verbatim: "")
                    : selectedCount > 1 ? Text("\(selectedCount) Selected") : Text("\(visibleCount) Anime")
            )
        }
    }

    extension View {
        /// Shows or hides one of a window's pages that stay mounted. A hidden page takes no
        /// clicks and is gone from accessibility.
        func macLibraryPageShown(_ isShown: Bool) -> some View {
            opacity(isShown ? 1 : 0)
                .allowsHitTesting(isShown)
                .accessibilityHidden(!isShown)
        }
    }
#endif
