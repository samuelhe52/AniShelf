//
//  MacLibraryView.swift
//  AniShelf
//
//  Created by Claude Code on behalf of Samuel He on 2026/10/17.
//

#if os(macOS)
    import DataProvider
    import SwiftUI

    extension LibraryViewStyle {
        /// The Mac has no Gallery: a shelf paged one poster at a time works against mouse and
        /// trackpad scrolling, and Grid with the inspector already shows the artwork.
        static let macCases: [LibraryViewStyle] = [.list, .grid]
    }

    /// The Mac library window: a sidebar of scopes, the List or Grid, and an inspector that
    /// follows the window's selection (`MacLibrarySelection`).
    ///
    /// The iOS root is `LibraryView`.
    struct MacLibraryView: View {
        @Environment(LibraryStore.self) var store
        @Environment(LibraryBrowseScope.self) var scope
        @Environment(AppReviewPromptController.self) var appReview
        @Environment(\.openWindow) var openWindow

        @State var actions = LibraryEntryActionState()
        @State var detailSessionStore = EntryDetailSessionStore()
        @State var browse = LibraryBrowseState()
        @State private var showCategoryManager = false
        @State private var searchInitialMode: SearchMode?
        /// The toolbar Find, which narrows this window's scope further.
        @State var find = MacLibraryFind()
        @State var isLibraryFindFocused = false
        @State private var sidebarVisibility: NavigationSplitViewVisibility = .automatic
        /// This window's selection.
        ///
        /// Only views that depend on it read it (see `MacLibrarySelection`).
        @State var selection = MacLibrarySelection()
        @State private var inspectorLayout = MacLibraryInspectorLayout()
        /// A widget can open the inspector before the window restores its old visibility.
        @SceneStorage("libraryInspectorShown") private var storedInspectorShown = true
        @State private var liveInspectorShown: Bool?

        var isInspectorShown: Bool {
            get { liveInspectorShown ?? storedInspectorShown }
            nonmutating set {
                liveInspectorShown = newValue
                storedInspectorShown = newValue
            }
        }

        var inspectorBinding: Binding<Bool> {
            Binding(get: { isInspectorShown }, set: { isInspectorShown = $0 })
        }

        /// Find text and selection as the window started or last restored them.
        ///
        /// Scene storage can arrive after the window appears; it applies until the user changes the
        /// value, and after that the live value replaces it.
        @State var lastAppliedFindText = ""
        @State var findAcceptsRestoration = true
        @State var lastAppliedSelection: Set<LibraryEntryIdentity> = []
        @State var selectionAcceptsRestoration = true
        /// The restored selection's raw IDs, reapplied while the restored scope settles.
        @State var pendingRestoredSelection: Set<String>?
        @State var editRequest: MacEntryEditRequest?
        @State var showRefreshAllMetadataAlert = false
        /// The batch the Delete menu command asked to delete, awaiting confirmation.
        @State var pendingBatchDeletion: [AnimeEntry]?
        /// The timeline's selected row, which the inspector shows while the timeline does.
        @State var timelineSelection = AiringTimelineSelection()
        /// Whether this window has shown the timeline, which then stays mounted.
        @State var hasOpenedAiringTimeline = false

        @AppStorage(.libraryScoringEnabled) var scoringEnabled = true
        @AppStorage(.libraryLastInspectorDetailEntryIdentity)
        var persistedLastInspectorDetailEntryIdentity: String?

        /// This window's view style.
        ///
        /// iOS-only styles seeded from iOS show as their nearest Mac style (see `macCases`).
        var libraryViewStyle: LibraryViewStyle {
            get {
                switch scope.viewStyle {
                case .gallery: .grid
                case .airing: .list
                case .list, .grid: scope.viewStyle
                }
            }
            nonmutating set { scope.viewStyle = newValue }
        }

        // MARK: - Body

        var body: some View {
            NavigationSplitView(columnVisibility: $sidebarVisibility) {
                MacLibrarySidebar(openCategoryManager: openCategoryManager)
            } detail: {
                // The inspector is attached to the library column inside the split view: attached
                // outside it, AppKit counted the inspector's width twice in the window's minimum.
                libraryBrowserStack
                    .inspector(isPresented: inspectorBinding) { inspector }
                    .environment(selection)
                    .environment(\.macLibraryInspectorLayout, inspectorLayout)
                    .navigationSplitViewColumnWidth(min: 520, ideal: 900)
            }
            // Escape clears the selection from anywhere in the window, except under the timeline,
            // which hides it. A focused field or open menu consumes Escape first.
            .onExitCommand {
                if !scope.showsAiringTimeline { selection.select([]) }
            }
            .onChange(of: storedInspectorShown) { _, shown in
                if let liveInspectorShown, liveInspectorShown != shown {
                    storedInspectorShown = liveInspectorShown
                }
            }
            .onChange(of: scope.showsAiringTimeline) { _, shows in
                if shows {
                    hasOpenedAiringTimeline = true
                } else {
                    timelineSelection.widgetRequest = nil
                }
            }
            .modifier(
                MacLibrarySelectionObservers(
                    selection: selection,
                    makeCommandActions: { commandActions }
                )
            )
            .modifier(
                MacLibrarySceneStorage(
                    find: find,
                    selection: selection,
                    restoreWindowState: restoreWindowState,
                    findTextDidChange: findTextDidChange,
                    restoreFindText: restoreFindText,
                    restoreSelection: { restoreSelection(fromStored: $0) },
                    persistSelection: persistSelection
                )
            )
            .onAppear { MacLibraryWindows.provideOpenWindow(openWindow) }
            .alert("Refresh all anime infos?", isPresented: $showRefreshAllMetadataAlert) {
                Button("Refresh") { LibraryProfileSettingsActions(store: store).refreshInfos() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This may take considerable time.")
            }
            .alert(
                "Delete Selected Anime?",
                isPresented: Binding(
                    get: { pendingBatchDeletion != nil },
                    set: { if !$0 { pendingBatchDeletion = nil } }
                ),
                presenting: pendingBatchDeletion
            ) { entries in
                Button("Delete", role: .destructive) { deleteEntries(entries) }
                Button("Cancel", role: .cancel) {}
            } message: { entries in
                Text("This will delete \(entries.count) selected anime from your library.")
            }
            .sheet(item: workflowPresentation) { presentation in
                LibraryEntryWorkflowSheet(store: store, presentation: presentation)
            }
            .libraryEntryActionOverlays(
                state: actions,
                deleteEntry: { store.deleteEntry($0) },
                resolveEntry: { store.repository.existingEntry(identity: $0) }
            )
            .libraryWindowBehaviors(
                store: store,
                browse: browse,
                openRoutedEntry: openDetails
            )
            #if !ANISHELF_LAB
                .modifier(WidgetRouteHandler(open: openWidgetRoute))
                .task(id: timelineSelection.widgetRequest?.token) { [request = timelineSelection.widgetRequest] in
                    guard let request, case .episode(let episode) = request.route, !Task.isCancelled else { return }
                    let row = await episode.resolve(in: store)
                    guard !Task.isCancelled, scope.showsAiringTimeline else { return }
                    timelineSelection.finishWidgetRequest(
                        request, row: AiringTimelineStore.shared.isEnabled ? row : nil
                    ) {
                        openWidgetEntry(episode.entryID)
                    }
                }
            #endif
        }

        private var workflowPresentation: Binding<LibraryEntryWorkflowPresentation?> {
            let presented = actions.workflowPresentation
            return Binding(
                get: { actions.workflowPresentation },
                set: { presentation in
                    guard presentation == nil, let presented else { return }
                    actions.workflowPresentationDidDismiss(presented)
                }
            )
        }

        /// The library page, and the timeline over it once opened.
        ///
        /// Both stay mounted and the hidden one gives way, so switching rebuilds neither: rebuilding
        /// the library's AppKit list, and adding or removing the inspector column, took about 300 ms.
        private var libraryBrowserStack: some View {
            let result = find.visibleResult(in: scope)
            let displayItems = result.items
            let showsTimeline = scope.showsAiringTimeline
            return NavigationStack {
                ZStack {
                    libraryPage(displayItems: displayItems, searchMatches: result.matches)
                        .overlay {
                            if !find.query.isEmpty, displayItems.isEmpty {
                                ContentUnavailableView(
                                    "No Results",
                                    systemImage: "magnifyingglass",
                                    description: Text("Try a different search term"))
                            }
                        }
                        .macLibraryPageShown(!showsTimeline)
                    if hasOpenedAiringTimeline || showsTimeline {
                        MacAiringTimelinePage(selection: timelineSelection, isActive: showsTimeline)
                            .macLibraryPageShown(showsTimeline)
                    }
                }
                .toolbar {
                    // Hidden, not removed: AppKit rebuilt the toolbar's item views on each switch.
                    MacLibraryToolbar(
                        scope: scope,
                        libraryViewStyle: libraryViewStyleBinding,
                        scoringEnabled: scoringEnabled,
                        addAnime: { openSearch(mode: .tmdb) }
                    )
                    .hidden(showsTimeline)
                }
                .environment(actions)
                // Find stays on the timeline (a toolbar search field cannot be hidden); using it
                // returns to the library.
                .modifier(MacLibraryFindField(find: find, isFocused: $isLibraryFindFocused))
                .navigationTitle(windowTitle)
                .modifier(
                    MacLibrarySubtitle(
                        selection: selection, visibleCount: displayItems.count, showsAiringTimeline: showsTimeline)
                )
                .animation(LibraryViewTransitions.libraryViewStyleAnimation(), value: libraryViewStyle)
                .sheet(isPresented: $showCategoryManager) {
                    MacLibraryCategoryManagerSheet { id in scope.macLibraryScope = .category(id) }
                        .presentationDetents([.medium, .large])
                }
                .libraryBrowseSearch(
                    browse,
                    scope: scope,
                    appReview: appReview,
                    initialMode: searchInitialMode,
                    reveal: revealSearchTarget
                )
            }
            // Find narrows the shared list per window, and saved or unsaved edits can change
            // what it matches, so prune against what this window shows, not the store's IDs.
            .onChange(of: displayItems.map(\.id)) { _, shownIDs in
                if !applyPendingRestoredSelection() {
                    selection.prune(keeping: Set(shownIDs))
                }
            }
        }

        @ViewBuilder
        private func libraryPage(
            displayItems: [LibraryEntryDisplayItem],
            searchMatches: [LibraryEntryIdentity: LibrarySearchMatch]
        ) -> some View {
            let layoutIDs = displayItems.map(\.id)
            let detailActions = LibraryEntryDetailActions(open: openDetails, edit: editDetails)
            let scrollInputs = LibraryScrollInputs(
                definition: scope.displayDefinition,
                findQuery: find.query,
                request: browse.scrollRequest
            )
            // `libraryViewStyle` never resolves to Gallery on the Mac.
            if libraryViewStyle == .list {
                LibraryEntryPage(id: .list, layoutIDs: layoutIDs) {
                    MacLibraryList(
                        detailActions: detailActions,
                        displayItems: displayItems,
                        searchMatches: searchMatches,
                        bookmark: browse.bookmark,
                        scrollInputs: scrollInputs,
                        highlightRequest: browse.highlightRequest
                    )
                    .safeAreaPadding(.bottom, 20)
                }
            } else {
                LibraryEntryPage(id: .grid, layoutIDs: layoutIDs) {
                    MacLibraryGrid(
                        detailActions: detailActions,
                        displayItems: displayItems,
                        bookmark: browse.bookmark,
                        scrollInputs: scrollInputs,
                        highlightRequest: browse.highlightRequest,
                        isInspectorPresented: isInspectorShown
                    )
                    .safeAreaPadding(.bottom, 20)
                }
            }
        }

        var libraryViewStyleBinding: Binding<LibraryViewStyle> {
            Binding(
                get: { libraryViewStyle },
                set: { style in
                    guard style != libraryViewStyle else { return }
                    // Hold the bookmark before the outgoing page's last callbacks can move it.
                    browse.bookmark.freeze()
                    withAnimation(LibraryViewTransitions.libraryViewStyleAnimation()) {
                        libraryViewStyle = style
                    }
                }
            )
        }

        // MARK: - Actions

        /// The entries this window shows: its scope, narrowed by the toolbar Find.
        var visibleDisplayItems: [LibraryEntryDisplayItem] {
            find.visibleResult(in: scope).items
        }

        /// Keeps the selection to the entries this window still shows.
        func pruneSelection() {
            selection.prune(keeping: Set(visibleDisplayItems.map(\.id)))
        }

        func openSearch(mode: SearchMode) {
            searchInitialMode = mode
            browse.isSearching = true
        }

        #if !ANISHELF_LAB
            private func openWidgetRoute(_ request: WidgetRouteCoordinator.Request) {
                browse.isSearching = false
                showCategoryManager = false
                if let workflow = actions.workflowPresentation {
                    actions.workflowPresentationDidDismiss(workflow)
                }
                timelineSelection.widgetRequest = nil
                switch request.route {
                case .library:
                    scope.showsAiringTimeline = false
                case .entry(let id):
                    scope.showsAiringTimeline = false
                    openWidgetEntry(id)
                case .timeline:
                    scope.showsAiringTimeline = true
                case .episode(let episode):
                    guard AiringTimelineStore.shared.isEnabled else {
                        openWidgetEntry(episode.entryID)
                        return
                    }
                    scope.showsAiringTimeline = true
                    isInspectorShown = true
                    timelineSelection.widgetRequest = request
                }
            }

            private func openWidgetEntry(_ id: String) {
                guard let entry = store.repository.existingEntry(identityRawID: id) else { return }
                // Late scene restoration must not hide or replace the requested entry.
                scope.acceptsSceneRestoration = false
                findAcceptsRestoration = false
                pendingRestoredSelection = nil
                // A restored Find may still be waiting for its debounce to apply.
                if find.text.trimmingCharacters(in: .whitespacesAndNewlines) != find.query { find.clear() }
                isInspectorShown = true
                openDetails(entry)
            }
        #endif

        func openDetails(_ entry: AnimeEntry) {
            revealInInspector(entry.libraryIdentity)
        }

        func editDetails(_ entry: AnimeEntry) {
            revealInInspector(entry.libraryIdentity)
            editRequest = MacEntryEditRequest(entryIdentity: entry.libraryIdentity)
        }

        func toggleInspector() {
            withAnimation { isInspectorShown.toggle() }
        }

        func openCategoryManager() {
            showCategoryManager = true
        }

        /// Makes the entry search found or added the selection, shown in the inspector.
        ///
        /// An
        /// explicit reveal wins over this window's Find text.
        private func revealSearchTarget(_ id: LibraryEntryIdentity) {
            if !find.query.isEmpty, !visibleDisplayItems.contains(where: { $0.id == id }) {
                find.clear()
            }
            showInInspector(id)
        }
    }
#endif
