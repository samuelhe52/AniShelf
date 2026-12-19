//
//  LibraryView.swift
//  MyAnimeList
//
//  Created by Samuel He on 2024/12/8.
//

import DataProvider
import SwiftUI

#if !os(macOS)
    /// The iOS and iPadOS library root.
    ///
    /// Entry detail opens as a sheet or an inspector,
    /// and batch actions use the multi-selection mode. The Mac root is `MacLibraryView`.
    struct LibraryView: View {
        // MARK: - Stored Properties

        @Environment(LibraryStore.self) var store
        @Environment(LibraryBrowseScope.self) var scope
        @Environment(\.platformHorizontalSizeClass) private var horizontalSizeClass
        @Environment(\.verticalSizeClass) private var verticalSizeClass
        @State private var widgetRequest: WidgetRouteCoordinator.Request?
        @Environment(\.isLandscapePhone) private var isLandscapePhone
        @Environment(\.isCompactHeightPhone) private var isCompactHeightPhone
        @AppStorage(.libraryGalleryImmersive) private var prefersImmersiveGallery = false
        @AppStorage(.libraryGalleryStyle) private var galleryStyle: LibraryGalleryStyle = .carousel
        @Environment(AppReviewPromptController.self) var appReview

        @State var interaction = LibraryEntryInteractionState()
        @State var detailSessionStore = EntryDetailSessionStore()
        @State var browse = LibraryBrowseState()

        // UI state
        @State private var showProfileSettings = false
        @State private var showCategoryManager = false
        @State private var isReorderingCategories = false
        @State private var inspectorDetailWorkspaceState = LibraryInspectorDetailWorkspaceState()
        /// The detail sheet still on screen, including its dismissal animation.
        @State private var detailSheetOnScreenID: UUID?
        @Namespace private var expansionZoom
        /// The inspector column's presentation, which the system can change on its own across
        /// size-class transitions; `syncInspectorColumn` reconciles it with the detail host.
        @State private var isInspectorColumnPresented = false
        /// Whether the native inspector adapts across size-class changes, as on iPhone Duo.
        @State private var adaptsInspectorNatively = false

        // Persistent UI preference
        @AppStorage(.libraryScoringEnabled) var scoringEnabled = true
        /// The last-inspected entry across windows, which a window without its own saved
        /// inspector entry restores.
        @AppStorage(.libraryLastInspectorDetailEntryIdentity)
        var sharedLastInspectorDetailEntryIdentity: String?
        /// This window's inspector entry; `nil` until the window saves one, and empty once it
        /// closes its inspector.
        @SceneStorage("libraryInspectorDetailEntryIdentity")
        var sceneInspectorDetailEntryIdentity: String?

        /// This window's view style.
        var libraryViewStyle: LibraryViewStyle {
            get { scope.viewStyle }
            nonmutating set { scope.viewStyle = newValue }
        }

        // MARK: - Body

        var body: some View {
            ZStack {
                GeometryReader { geometry in
                    // The phone gallery pages over the same long edge in both orientations.
                    let insets = UIDevice.current.userInterfaceIdiom == .phone ? geometry.safeAreaInsets : EdgeInsets()
                    libraryNavigation(
                        windowSize: CGSize(
                            width: geometry.size.width + insets.leading + insets.trailing,
                            height: geometry.size.height + insets.top + insets.bottom
                        )
                    )
                }
                .opacity(showProfileSettings ? 0 : 1)
                .allowsHitTesting(!showProfileSettings)
                .accessibilityHidden(showProfileSettings)

                if showProfileSettings {
                    LibraryProfileSettingsView {
                        closeProfileSettings()
                    }
                    .transition(profileSettingsTransition)
                    .zIndex(1)
                }
            }
            .animation(profileSettingsAnimation, value: showProfileSettings)
            .libraryDetailHostCoordination(
                store: store,
                interaction: interaction,
                detailSessionStore: detailSessionStore,
                horizontalSizeClass: horizontalSizeClass,
                isSearching: browse.isSearching,
                isShowingProfileSettings: showProfileSettings,
                isShowingTimeline: libraryViewStyle == .airing,
                workspaceState: $inspectorDetailWorkspaceState,
                persistedLastInspectorDetailEntryIdentity: persistedInspectorDetailEntryIdentity,
                adaptsInspectorNatively: $adaptsInspectorNatively
            )
            .libraryWindowBehaviors(
                store: store,
                browse: browse,
                openRoutedEntry: { entry in
                    showProfileSettings = false
                    openDetails(entry)
                }
            )
            .modifier(WidgetRouteHandler(open: openWidgetRoute))
            .task(id: widgetRequest?.token) { [widgetRequest] in
                guard let widgetRequest, case .episode(let episode) = widgetRequest.route else { return }
                await openWidgetEpisode(episode, requestToken: widgetRequest.token)
            }
            .onChange(of: scope.displayIDs) { pruneSelection() }
            .onChange(of: libraryViewStyle) { old, new in
                // The timeline's episodes take the detail host: an entry left open from the
                // library would sit beside a page that does not show it, and an episode card
                // beside one that does not list it.
                if (new == .airing && widgetRequest == nil)
                    || new != .airing && interaction.presentedTimelineRowID != nil
                {
                    interaction.dismissDetails()
                }
                if new != .airing { widgetRequest = nil }
            }
        }

        /// This window's inspector entry, falling back to the shared last-inspected entry for a
        /// window that has not saved one; writes update both.
        private var persistedInspectorDetailEntryIdentity: Binding<String?> {
            Binding(
                get: {
                    guard let sceneInspectorDetailEntryIdentity else {
                        return sharedLastInspectorDetailEntryIdentity
                    }
                    return sceneInspectorDetailEntryIdentity.isEmpty ? nil : sceneInspectorDetailEntryIdentity
                },
                set: { identity in
                    sceneInspectorDetailEntryIdentity = identity ?? ""
                    sharedLastInspectorDetailEntryIdentity = identity
                }
            )
        }

        private func libraryNavigation(windowSize: CGSize) -> some View {
            let detailSession = detailSessionStore.session(
                for: interaction.presentedDetailEntryID
            )
            // A size-class change can move detail from the sheet to the inspector while the sheet
            // is still animating away. Presenting the inspector during that dismissal makes SwiftUI
            // report a spurious inspector dismissal and leave an empty column (docs-ai 031), so the
            // inspector waits for the sheet to leave.
            let inspectorPresentation = visibleInspectorPresentation
            // Keep native inspector content mounted throughout its outgoing transition.
            let inspectorContentPresentation = interaction.detailHostPresentation.flatMap {
                $0.host == .inspector ? $0 : nil
            }
            let retiringPresentationID = interaction.retiringDetailHostPresentationID
            let presentedSheetRoute = interaction.activeSheetRoute
            let activeSheetRoute = Binding<LibraryEntrySheetRoute?>(
                get: { interaction.activeSheetRoute },
                set: { route in
                    guard route == nil, let presentedSheetRoute else { return }
                    interaction.sheetRouteDidDismiss(presentedSheetRoute)
                }
            )

            return
                libraryBrowserStack(windowSize: windowSize)
                .environment(\.libraryEntryDetailActivation, currentDetailActivation)
                .inspector(
                    isPresented: Binding(
                        get: { isInspectorColumnPresented },
                        set: { isPresented in
                            isInspectorColumnPresented = isPresented
                            syncInspectorColumn(systemPresented: isPresented, presentation: inspectorPresentation)
                        }
                    )
                ) {
                    if let inspectorContentPresentation,
                        canHost(inspectorContentPresentation, session: detailSession)
                    {
                        detailHostContent(presentation: inspectorContentPresentation, session: detailSession)
                            .presentationBackground(inspectorContentPresentation.host.pageBackground)
                            .inspectorColumnWidth(min: 400, ideal: 480, max: 520)
                    }
                }
                .onChange(of: inspectorPresentation?.id, initial: true) {
                    isInspectorColumnPresented = inspectorPresentation != nil
                }
                .sheet(item: activeSheetRoute) { route in
                    sheetContent(for: route, detailSession: detailSession)
                }
                .fullScreenCover(
                    item: expandedDetail,
                    onDismiss: {
                        interaction.expandedCoverDidDismiss(migrationBlocked: detailHostMigrationBlocked)
                    }
                ) { presentation in
                    if let detailSession {
                        NavigationStack {
                            entryDetail(
                                session: detailSession, presentation: presentation,
                                onCollapse: { interaction.collapseDetail() }
                            )
                        }
                        .navigationTransition(.zoom(sourceID: presentation.detailPresentationID, in: expansionZoom))
                        .background {
                            ExpansionAppearance {
                                interaction.expandedCoverDidAppear()
                                // The panel has its own position. Zoom back to the inspector artwork.
                                detailSession.scrollPosition = ScrollPosition(edge: .top)
                            }
                        }
                    }
                }
                .task(id: retiringPresentationID) {
                    guard let retiringPresentationID else { return }
                    // Normal migration finishes on native disappearance. Bound the wait in case
                    // SwiftUI drops that callback while rebuilding the presentation hierarchy.
                    do {
                        try await Task.sleep(for: .seconds(2))
                    } catch {
                        return
                    }
                    guard interaction.retiringDetailHostPresentationID == retiringPresentationID else { return }
                    if detailSheetOnScreenID == retiringPresentationID {
                        detailSheetOnScreenID = nil
                    }
                    interaction.recoverDetailHostRetirement(
                        retiringPresentationID,
                        migrationBlocked: detailHostMigrationBlocked
                    )
                }
                .libraryEntryActionOverlays(
                    state: interaction.actions,
                    deleteEntry: { store.deleteEntry($0) },
                    resolveEntry: { store.repository.existingEntry(identity: $0) }
                )
        }

        private var expandedDetail: Binding<LibraryEntryDetailHostPresentation?> {
            Binding(
                get: {
                    guard let id = interaction.expandedPresentationID,
                        let presentation = interaction.detailHostPresentation,
                        presentation.detailPresentationID == id
                    else { return nil }
                    return presentation
                },
                set: { if $0 == nil { interaction.collapseDetail() } }
            )
        }

        private var visibleInspectorPresentation: LibraryEntryDetailHostPresentation? {
            guard detailSheetOnScreenID == nil else { return nil }
            // On Duo the native inspector would try to present a compact sheet
            // from the controller already presenting the expansion. Hide the column
            // once covered. Restore it for the reverse zoom, or after dismissal
            // if folding, without retiring the detail session.
            if UIDevice.current.userInterfaceIdiom == .phone, interaction.isExpandedCoverOnScreen,
                interaction.expandedPresentationID != nil || !interaction.canExpandDetail
            {
                return nil
            }
            return interaction.inspectorPresentation
        }

        /// Reconciles a presentation change the system made to the inspector column.
        ///
        /// Across a size-class change, such as folding or unfolding iPhone Duo, SwiftUI can
        /// dismiss the inspector before `horizontalSizeClass` reaches this view, and can restore a
        /// column it remembers after the detail has closed. Both are handled after the change
        /// settles: a dismissal still current then closes the detail, and otherwise the column
        /// follows the detail host, so a restored column with no detail behind it is released
        /// instead of staying empty.
        ///
        /// A natively adapting inspector briefly reports `false` and then `true` while it turns into
        /// a sheet, so its dismissals wait until the presentation has stayed closed.
        private func syncInspectorColumn(
            systemPresented: Bool,
            presentation: LibraryEntryDetailHostPresentation?
        ) {
            let settlesNativeAdaptation = !systemPresented && adaptsInspectorNatively
            Task { @MainActor in
                if settlesNativeAdaptation {
                    try? await Task.sleep(for: .milliseconds(400))
                    guard !isInspectorColumnPresented else { return }
                }
                let current = visibleInspectorPresentation
                if !systemPresented, !interaction.isExpandedCoverOnScreen,
                    let presentation, current?.id == presentation.id
                {
                    interaction.detailHostDidDismiss(presentation)
                    return
                }
                isInspectorColumnPresented = current != nil
            }
        }

        @ViewBuilder
        private func sheetContent(
            for route: LibraryEntrySheetRoute,
            detailSession: EntryDetailSession?
        ) -> some View {
            switch route {
            case .detail(let presentation):
                if canHost(presentation, session: detailSession) {
                    detailHostContent(
                        presentation: presentation,
                        session: detailSession
                    )
                    .presentationBackground(detailSheetBackground(for: presentation))
                    .onAppear { detailSheetOnScreenID = presentation.id }
                    .onDisappear {
                        if detailSheetOnScreenID == presentation.id {
                            detailSheetOnScreenID = nil
                        }
                    }
                }
            case .workflow(let presentation):
                LibraryEntryWorkflowSheet(store: store, presentation: presentation)
            }
        }

        // The sheet and navigation stack resize in different phases of rotation.
        // Keep the exposed part dark until the portrait page fades in.
        private func detailSheetBackground(for presentation: LibraryEntryDetailHostPresentation) -> Color {
            if UIDevice.current.userInterfaceIdiom == .phone, case .entry = presentation.item {
                return .black
            }
            return presentation.host.pageBackground
        }

        /// Whether the host has something to draw: entry detail needs its session.
        private func canHost(_ presentation: LibraryEntryDetailHostPresentation, session: EntryDetailSession?) -> Bool {
            switch presentation.item {
            case .entry: session != nil
            case .timelineEpisode: true
            }
        }

        /// The detail host's content: entry detail, or a timeline episode's card.
        ///
        /// One container carries the appearance callbacks, so an item that changes kind in place,
        /// such as an entry opened over an episode card, does not report the host as gone.
        private func detailHostContent(
            presentation: LibraryEntryDetailHostPresentation,
            session: EntryDetailSession?
        ) -> some View {
            ZStack {
                switch presentation.item {
                case .entry:
                    if let session {
                        if presentation.host == .inspector {
                            NavigationStack {
                                // The cover appears before UIKit snapshots its zoom source.
                                // Retire the inspector page once the zoom has covered it.
                                if interaction.expandedPresentationID == presentation.detailPresentationID,
                                    interaction.isExpandedCoverOnScreen
                                {
                                    presentation.host.pageBackground.ignoresSafeArea()
                                } else {
                                    entryDetail(
                                        session: session, presentation: presentation,
                                        onExpand: interaction.canExpandDetail
                                            ? { interaction.expandDetail(presentation.detailPresentationID) }
                                            : nil
                                    )
                                }
                            }
                            .matchedTransitionSource(id: presentation.detailPresentationID, in: expansionZoom)
                        } else {
                            NavigationStack {
                                entryDetail(session: session, presentation: presentation)
                            }
                        }
                    }
                case .timelineEpisode(let rowID, let pushedEntry):
                    AiringTimelineEpisodePanel(
                        rowID: rowID,
                        pushedEntry: pushedEntry,
                        pushEntry: pushTimelineEntry,
                        popEntry: { interaction.popTimelineEntry(ifHostPresentationID: presentation.id) },
                        close: { interaction.dismissDetails(ifHostPresentationID: presentation.id) }
                    ) { identity in
                        HeldEntryDetailSession(session: detailSessionStore.session(for: identity)) { session in
                            entryDetail(session: session, presentation: presentation, isPushed: true)
                                // A pushed page is opaque white; the hero fades into the host's
                                // background, which in the sheet is grouped.
                                .containerBackground(presentation.host.pageBackground, for: .navigation)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear {
                interaction.detailHostDidAppear(presentation)
            }
            .onDisappear {
                interaction.detailHostDidDisappear(
                    presentation,
                    migrationBlocked: session?.blocksHostMigration == true
                )
            }
        }

        /// Entry detail at the host's root, or pushed onto a timeline episode's card, where closing
        /// goes back to the card and edit requests, which concern entry items, do not reach it.
        private func entryDetail(
            session: EntryDetailSession,
            presentation: LibraryEntryDetailHostPresentation,
            isPushed: Bool = false,
            onExpand: (() -> Void)? = nil,
            onCollapse: (() -> Void)? = nil
        ) -> some View {
            EntryDetailView(
                session: session,
                detailHost: presentation.host,
                onClose: { _ in
                    if isPushed {
                        interaction.popTimelineEntry(ifHostPresentationID: presentation.id)
                    } else {
                        interaction.dismissDetails(ifHostPresentationID: presentation.id)
                    }
                },
                editingRequestID: isPushed
                    ? nil
                    : detailEditingRequestID(
                        for: session.entryIdentity,
                        hostPresentationID: presentation.id
                    ),
                onEditingRequestHandled: { requestID in
                    interaction.consumeDetailEditRequest(
                        requestID,
                        fromHostPresentationID: presentation.id
                    )
                },
                hostPresentationID: presentation.id,
                isCurrentHostPresentation: {
                    interaction.isCurrentDetailHostPresentation($0)
                },
                isPushed: isPushed,
                onExpand: onExpand,
                onCollapse: onCollapse
            )
        }

        private var canToggleImmersion: Bool {
            libraryViewStyle == .gallery && galleryStyle == .carousel && isLandscapePhone
                && !browse.isSearching && !interaction.isMultiSelecting && !showProfileSettings
        }

        private var isImmersive: Bool { canToggleImmersion && prefersImmersiveGallery }

        private var immersionAction: (() -> Void)? {
            guard canToggleImmersion else { return nil }
            return { withAnimation(.smooth(duration: 0.35)) { prefersImmersiveGallery.toggle() } }
        }

        private func libraryBrowserStack(windowSize: CGSize) -> some View {
            NavigationStack {
                ZStack {
                    libraryView(windowSize: windowSize)
                }
                .safeAreaInset(edge: .top, spacing: 0) {
                    if showsCategoryStrip {
                        LibraryCategoryStrip(
                            openCategoryManager: openCategoryManager,
                            allowsCategoryActions: !interaction.isMultiSelecting,
                            isReordering: $isReorderingCategories
                        )
                    }
                }
                // The strip can appear from paths without an animation transaction, such as the
                // first category created from the selection menu or arriving through sync.
                .animation(.snappy, value: showsCategoryStrip)
                .toolbar {
                    LibraryToolbar(
                        store: store,
                        scope: scope,
                        interaction: interaction,
                        libraryViewStyle: libraryViewStyleBinding,
                        scoringEnabled: scoringEnabled,
                        isSearching: $browse.isSearching,
                        supportsMultiSelection: supportsMultiSelection,
                        showsCategoryStrip: showsCategoryStrip,
                        isReorderingCategories: $isReorderingCategories,
                        enterMultiSelection: enterMultiSelection,
                        exitMultiSelection: exitMultiSelection,
                        applyBatchAction: applyBatchAction,
                        deleteSelectedEntries: deleteSelectedEntries,
                        enterImmersion: immersionAction,
                        openProfileSettings: openProfileSettings,
                        openCategoryManager: openCategoryManager
                    )
                }
                .toolbarVisibility(isImmersive ? .hidden : .automatic, for: .navigationBar, .bottomBar)
                .toolbarBackgroundVisibility(canToggleImmersion ? .hidden : .automatic, for: .navigationBar, .bottomBar)
                .persistentSystemOverlays(isImmersive ? .hidden : .automatic)
                // Only an explicit toggle needs a bar animation. During rotation the system
                // already moves the bars with the window.
                .animation(.smooth(duration: 0.35), value: prefersImmersiveGallery)
                .environment(interaction)
                .environment(interaction.actions)
                .navigationTitle("")
                .inlineNavigationTitle()
                .onChange(of: showsCategoryStrip) {
                    if !showsCategoryStrip { isReorderingCategories = false }
                }
                .onChange(of: interaction.isMultiSelecting) {
                    isReorderingCategories = false
                }
                .onChange(of: browse.isSearching) {
                    if browse.isSearching { isReorderingCategories = false }
                }
                .sheet(isPresented: $showCategoryManager) {
                    LibraryCategoryManagerSheet { id in scope.activeCategoryID = id }
                        .presentationDetents([.medium, .large])
                }
                .libraryBrowseSearch(browse, scope: scope, appReview: appReview, reveal: { _ in })
                .allowsHitTesting(!showProfileSettings)
                .accessibilityHidden(showProfileSettings)
            }
            // The navigation content moves down immediately when the bars return.
            // Keep the exit button in window coordinates as it disappears.
            .overlay(alignment: .topTrailing) {
                if isImmersive, let toggleImmersion = immersionAction {
                    Button(
                        "Exit Immersive Mode", systemImage: "arrow.down.right.and.arrow.up.left",
                        action: toggleImmersion
                    )
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                    .padding([.top, .trailing], 12)
                    .transition(.scale.combined(with: .opacity).animation(.easeOut(duration: 0.15)))
                }
            }
        }

        private var showsCategoryStrip: Bool {
            // Stays during multi-selection; switching keeps only still-visible selections.
            // With no categories yet, the toolbar capsule menu stands in for a lone "All" chip.
            store.categoriesEnabled && store.categoryStripEnabled && !store.categories.isEmpty
                && supportsMultiSelection
        }

        // MARK: - Content

        @ViewBuilder
        private func libraryView(windowSize: CGSize) -> some View {
            let displayItems = scope.displayItems
            let layoutIDs = scope.displayIDs
            let detailActions = LibraryEntryDetailActions(
                open: openDetails,
                edit: editDetails
            )
            let scrollInputs = LibraryScrollInputs(
                definition: scope.displayDefinition,
                request: browse.scrollRequest
            )

            switch libraryViewStyle {
            case .gallery:
                LibraryEntryPage(id: .gallery, layoutIDs: layoutIDs) {
                    switch galleryStyle {
                    case .carousel:
                        LibraryGalleryView(
                            bookmark: browse.bookmark,
                            scrollInputs: scrollInputs,
                            displayIDs: layoutIDs,
                            detailActions: detailActions,
                            windowSize: windowSize,
                            isLandscapePhone: isLandscapePhone,
                            isImmersive: isImmersive,
                            toggleImmersion: immersionAction,
                            limitsPosterBias: horizontalSizeClass == .regular && verticalSizeClass == .regular
                        )
                        // The landscape shelf needs the full height.
                        .scenePadding(verticalSizeClass == .compact ? [] : .vertical)
                        .ignoresSafeArea(.keyboard, edges: .bottom)
                    case .classic:
                        LibraryClassicGalleryView(
                            bookmark: browse.bookmark,
                            scrollInputs: scrollInputs,
                            displayIDs: layoutIDs,
                            detailActions: detailActions
                        )
                        .scenePadding(.vertical)
                        .ignoresSafeArea(.keyboard, edges: .bottom)
                    }
                }
            case .list:
                LibraryEntryPage(id: .list, layoutIDs: layoutIDs) {
                    LibraryListView(
                        detailActions: detailActions,
                        displayItems: displayItems,
                        bookmark: browse.bookmark,
                        scrollInputs: scrollInputs,
                        highlightRequest: browse.highlightRequest
                    )
                    .safeAreaPadding(.bottom, 20)
                }
            case .grid:
                LibraryEntryPage(id: .grid, layoutIDs: layoutIDs) {
                    LibraryGridView(
                        detailActions: detailActions,
                        displayItems: displayItems,
                        bookmark: browse.bookmark,
                        scrollInputs: scrollInputs,
                        highlightRequest: browse.highlightRequest,
                        isInspectorPresented: interaction.inspectorPresentation != nil
                    )
                    .safeAreaPadding(.bottom, 20)
                }
            case .airing:
                // Not a layout of the browsed entries: the timeline picks its own shows.
                LibraryEntryPage(id: .airing, layoutIDs: []) {
                    AiringTimelinePage(
                        episodes: AiringTimelineEpisodePresenter(
                            rowID: interaction.presentedTimelineRowID,
                            highlightsRow: horizontalSizeClass == .regular,
                            isInspectorPresented: interaction.inspectorPresentation != nil,
                            present: { rowID in
                                widgetRequest = nil
                                presentTimelineEpisode(rowID)
                            },
                            retarget: { interaction.retargetTimelineEpisode(to: $0) }
                        )
                    )
                }
            }
        }

        private var libraryViewStyleBinding: Binding<LibraryViewStyle> {
            Binding(
                get: { libraryViewStyle },
                set: { newValue in
                    guard newValue != libraryViewStyle else { return }
                    // Hold the bookmark before the outgoing page's last callbacks can move it.
                    browse.bookmark.freeze()
                    withAnimation(libraryViewStyleAnimation) {
                        libraryViewStyle = newValue
                    }
                }
            )
        }

        private var libraryViewStyleAnimation: Animation {
            LibraryViewTransitions.libraryViewStyleAnimation()
        }

        private var profileSettingsAnimation: Animation {
            LibraryViewTransitions.profileSettingsAnimation()
        }

        private var profileSettingsTransition: AnyTransition {
            LibraryViewTransitions.profileSettingsTransition()
        }

        // MARK: - Entry Actions

        private var detailHostPolicy: LibraryEntryDetailHostPolicy {
            LibraryEntryDetailHostPolicy(
                horizontalSizeClass: horizontalSizeClass,
                adaptsInspectorNatively: adaptsInspectorNatively, isCompactHeightPhone: isCompactHeightPhone
            )
        }

        private var currentDetailActivation: LibraryEntryDetailActivation {
            guard let committedHost = interaction.detailHostPresentation?.host else {
                return detailHostPolicy.activation
            }
            // A natively adapted inspector is a sheet at compact width, so it keeps compact taps.
            if adaptsInspectorNatively {
                return detailHostPolicy.activation
            }
            return committedHost == .inspector ? .singleTap : .userPreference
        }

        private var detailHostMigrationBlocked: Bool {
            detailSessionStore.session(
                for: interaction.presentedDetailEntryID
            )?.blocksHostMigration == true
        }

        private var isRootPresentationActive: Bool {
            browse.isSearching
                || showProfileSettings
                || interaction.actions.workflowPresentation != nil
        }

        private func openWidgetRoute(_ request: WidgetRouteCoordinator.Request) {
            browse.isSearching = false
            showProfileSettings = false
            showCategoryManager = false
            exitMultiSelection()
            interaction.dismissPresentationsForWidgetRoute()
            switch request.route {
            case .timeline, .episode:
                widgetRequest = request
                libraryViewStyleBinding.wrappedValue = .airing
            case .library, .entry:
                widgetRequest = nil
                if libraryViewStyle == .airing { libraryViewStyleBinding.wrappedValue = .list }
                if case .entry(let id) = request.route,
                    let entry = store.library.first(where: { $0.libraryIdentity.rawID == id })
                {
                    presentEntryDetails(entry)
                }
            }
        }

        private func openWidgetEpisode(_ episode: WidgetRoute.Episode, requestToken: UUID) async {
            guard !Task.isCancelled, widgetRequest?.token == requestToken else { return }
            let row = await episode.resolve(in: store)
            guard !Task.isCancelled, widgetRequest?.token == requestToken, libraryViewStyle == .airing else { return }
            if let row {
                presentTimelineEpisode(row.id)
            } else if let entry = store.repository.existingEntry(identityRawID: episode.entryID) {
                presentEntryDetails(entry)
            }
        }

        func openDetails(_ entry: AnimeEntry) {
            widgetRequest = nil
            presentEntryDetails(entry)
        }

        private func presentEntryDetails(_ entry: AnimeEntry) {
            prepareAndConfigureDetailHost(for: entry)
            interaction.openDetails(for: entry)
        }

        private func presentTimelineEpisode(_ rowID: AiringTimelineRow.ID) {
            configureDetailHost()
            interaction.presentTimelineEpisode(rowID)
        }

        /// The episode card's Open: the entry's detail pushes onto the card.
        private func pushTimelineEntry(_ entry: AnimeEntry) {
            widgetRequest = nil
            LibraryDetailHostCoordination.prepareDetailSession(
                for: entry,
                detailSessionStore: detailSessionStore,
                repository: store.repository
            )
            interaction.pushTimelineEntry(entry)
        }

        func editDetails(_ entry: AnimeEntry) {
            widgetRequest = nil
            prepareAndConfigureDetailHost(for: entry)
            interaction.setEditingEntry(entry)
        }

        private func prepareAndConfigureDetailHost(for entry: AnimeEntry) {
            LibraryDetailHostCoordination.prepareDetailSession(
                for: entry,
                detailSessionStore: detailSessionStore,
                repository: store.repository
            )
            configureDetailHost()
        }

        private func configureDetailHost() {
            LibraryDetailHostCoordination.updateDetailHost(
                interaction: interaction,
                detailSessionStore: detailSessionStore,
                policy: detailHostPolicy,
                migrationBlocked: detailHostMigrationBlocked,
                rootPresentationActive: isRootPresentationActive
            )
        }

        private func detailEditingRequestID(
            for identity: LibraryEntryIdentity,
            hostPresentationID: UUID
        ) -> UUID? {
            guard interaction.detailEditRequest?.entryIdentity == identity,
                interaction.detailEditRequest?.hostPresentationID == hostPresentationID
            else { return nil }
            return interaction.detailEditRequest?.id
        }

        private func openProfileSettings() {
            isReorderingCategories = false
            withAnimation(profileSettingsAnimation) {
                showProfileSettings = true
            }
        }

        func openCategoryManager() {
            isReorderingCategories = false
            showCategoryManager = true
        }

        private func closeProfileSettings() {
            withAnimation(profileSettingsAnimation) {
                showProfileSettings = false
            }
        }
    }

    /// Keeps the session pushed entry detail opened with, so the page still draws while Back
    /// animates after the session store has let the session go.
    fileprivate struct HeldEntryDetailSession<Content: View>: View {
        let session: EntryDetailSession?
        @ViewBuilder let content: (EntryDetailSession) -> Content
        @State private var heldSession: EntryDetailSession?

        var body: some View {
            if let shown = session ?? heldSession {
                content(shown)
                    .onChange(of: session.map(ObjectIdentifier.init), initial: true) {
                        if let session { heldSession = session }
                    }
            }
        }
    }

    #Preview {
        // dataProvider could be changed to .forPreview for memory-only storage.
        // Uncomment the task below to generate template entries.
        @Previewable let store = LibraryStore(dataProvider: .forPreview)
        LibraryView()
            .onAppear {
                DataProvider.forPreview.generateEntriesForPreview()
            }
            .environment(LibraryBrowseScope(store: store))
            .environment(store)
    }

#endif
