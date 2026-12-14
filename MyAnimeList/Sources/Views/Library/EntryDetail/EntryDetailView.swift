//
//  EntryDetailView.swift
//  MyAnimeList
//
//  Created by Samuel He on 8/1/25.
//

import DataProvider
import Foundation
import LibrarySync
import SwiftUI

fileprivate enum EntryDetailLandscapePanelStyle {
    case floating
    case floatingCompactCover
    case floatingRightHalf
}

fileprivate struct EntryDetailLandscapeMetrics {
    /// The compact cover keeps room for the title and four action buttons when the system
    /// reserves a vertical bar on one side of the small display.
    private static let compactCoverInfoColumnMinimum: CGFloat = 244

    let size: CGSize
    let panelStyle: EntryDetailLandscapePanelStyle

    var panelWidth: CGFloat {
        switch panelStyle {
        case .floating:
            min(size.width * 0.54, 440)
        case .floatingCompactCover:
            min(
                size.width * 0.62,
                440,
                max(size.width - Self.compactCoverInfoColumnMinimum, 0)
            )
        case .floatingRightHalf:
            min(size.width * 0.54, 440, size.width / 2 - 24)
        }
    }
    /// The expanded panel runs to the top edge; the toolbar overlays its content.
    var expandedTopInset: CGFloat { 0 }
    var expandedHeight: CGFloat { max(size.height - expandedTopInset, 1) }
    var collapsedHeight: CGFloat { min(size.height * 0.47, expandedHeight) }
    var expansionDistance: CGFloat { max(expandedHeight - collapsedHeight, 0) }

    func panelHeight(progress: CGFloat) -> CGFloat {
        collapsedHeight + min(max(progress, 0), 1) * expansionDistance
    }
}

#if os(iOS)
    /// The full-screen and iPhone-like landscape pages keep their Done and expand/collapse
    /// controls visible while the detail column scrolls.
    fileprivate struct EntryDetailFullScreenToolbarMinimizationModifier: ViewModifier {
        let keepsButtonsVisible: Bool

        func body(content: Content) -> some View {
            if #available(iOS 27.0, *), keepsButtonsVisible {
                content.toolbarMinimizationBehavior(.never, for: .navigationBar)
            } else {
                content
            }
        }
    }
#endif

struct EntryDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppReviewPromptController.self) private var appReview
    @Environment(LibraryStore.self) private var store: LibraryStore?
    private let airingReminders = AiringReminderCoordinator.shared

    @AppStorage(.preferredAnimeInfoLanguage) private var preferredLanguage: Language = .english
    @AppStorage(.useCurrentLocaleForAnimeInfoLanguage) private var followsSystemLanguage: Bool =
        Language.followsSystemPreference()
    @AppStorage(.defaultPosterLanguage) private var posterLanguage: PosterLanguagePreference = .originalLanguage
    @AppStorage(.libraryScoringEnabled) private var scoringEnabled = true
    @AppStorage(.episodeProgressTrackingEnabled) private var episodeProgressTrackingEnabled = false
    @AppStorage(.broadcastScheduleEnabled) private var broadcastScheduleEnabled = true
    @AppStorage(.entryDetailFullScreenPresentation) private var prefersFullScreenPresentation = false
    @AppStorage(.showProductionCompanyInsteadOfRuntime)
    private var showProductionCompanyInsteadOfRuntime = false
    #if os(macOS)
        @AppStorage(.macEntryDetailHeaderStyle) private var macHeaderStyle: MacEntryDetailHeaderStyle = .compact
        @Environment(\.macInspectorPosterFlight) private var posterFlight
    #else
        @Environment(\.verticalSizeClass) private var verticalSizeClass
        @Environment(\.horizontalSizeClass) private var horizontalSizeClass
        @Environment(\.self) private var environment
    #endif

    @Bindable private var session: EntryDetailSession
    private let detailHost: LibraryEntryDetailHost
    private let onClose: ((LibraryEntryIdentity) -> Void)?
    private let editingRequestID: UUID?
    private let onEditingRequestHandled: ((UUID) -> Void)?
    private let hostPresentationID: UUID?
    private let isCurrentHostPresentation: ((UUID) -> Bool)?
    /// Pushed onto another page, such as a timeline episode card: the system Back button leaves,
    /// and `onClose` goes back.
    private let isPushed: Bool
    /// This large-screen scene can switch between the inspector and full-screen modes.
    private let fullScreenPresentationAvailable: Bool

    @State private var conversionTask: Task<Void, Never>?
    @State private var conversionTaskID: UUID?
    @State private var isConfirmingDiscard = false
    #if os(iOS)
        // A sheet covers the library window's HUD.
        @State private var refreshToast = ToastCenter()
        @State private var landscapeExpansionProgress: CGFloat = 0
        @State private var isLandscapePanelPresented = false
        @State private var isLandscapeImmersive = false
        @State private var portraitRevealOpacity: Double = 1
    #else
        private var refreshToast: ToastCenter { .global }
    #endif

    private var currentLanguage: Language { followsSystemLanguage ? .current : preferredLanguage }
    /// The hero shows the title logo and centers the quick actions below it.
    private var showsHero: Bool {
        #if os(macOS)
            macHeaderStyle == .cinematic
        #else
            true
        #endif
    }

    /// Standard iPhones and the iPhone Duo cover display in landscape.
    ///
    /// The page chooses its layout from its geometry, while toolbar and safe-area chrome
    /// follow the trait state.
    private var usesLandscapePhoneLayout: Bool {
        #if os(iOS)
            guard UIDevice.current.userInterfaceIdiom == .phone, verticalSizeClass == .compact else {
                return false
            }
            if #available(iOS 27.1, *), environment.toolbarVerticalEdge != nil {
                // The inner display in landscape keeps the wider inspector/full-screen modes.
                return horizontalSizeClass == .compact
            }
            return true
        #else
            return false
        #endif
    }

    /// The iPhone landscape page and iPad full-screen detail share the full-bleed layout.
    private var usesFullBleedDetailLayout: Bool {
        detailHost == .fullScreen || usesLandscapePhoneLayout
    }

    private func landscapePanelStyle(for size: CGSize) -> EntryDetailLandscapePanelStyle {
        #if os(iOS)
            // On iPhone Duo in landscape, keep the floating panel in the trailing half
            // instead of letting it extend toward the artwork.
            if detailHost == .fullScreen,
                UIDevice.current.userInterfaceIdiom == .phone,
                size.width > size.height
            {
                return .floatingRightHalf
            }
        #endif
        if usesCompactPhoneLandscapeLayout(for: size) {
            return .floatingCompactCover
        }
        return .floating
    }

    private func usesCompactPhoneLandscapeLayout(for size: CGSize) -> Bool {
        #if os(iOS)
            UIDevice.current.userInterfaceIdiom == .phone && size.width < 760
        #else
            false
        #endif
    }

    private var showsFullScreenDetailToggle: Bool {
        #if os(iOS)
            detailHost == .fullScreen
                || (detailHost == .inspector && fullScreenPresentationAvailable && !isPushed)
        #else
            false
        #endif
    }

    private var hasEpisodesSection: Bool {
        switch session.entry.type {
        case .series: !session.model.seasonCards.isEmpty
        case .season: !session.model.episodeCards.isEmpty
        case .movie: false
        }
    }
    private let scrollCoordinateSpaceName = "EntryDetailScroll"
    #if os(macOS)
        // About 52 points sit under the window toolbar.
        private let heroHeight: CGFloat = 412
    #else
        private let heroHeight: CGFloat = 420
    #endif

    init(
        session: EntryDetailSession,
        detailHost: LibraryEntryDetailHost,
        onClose: ((LibraryEntryIdentity) -> Void)? = nil,
        editingRequestID: UUID? = nil,
        onEditingRequestHandled: ((UUID) -> Void)? = nil,
        hostPresentationID: UUID? = nil,
        isCurrentHostPresentation: ((UUID) -> Bool)? = nil,
        isPushed: Bool = false,
        fullScreenPresentationAvailable: Bool = false
    ) {
        self.session = session
        self.detailHost = detailHost
        self.onClose = onClose
        self.editingRequestID = editingRequestID
        self.onEditingRequestHandled = onEditingRequestHandled
        self.hostPresentationID = hostPresentationID
        self.isCurrentHostPresentation = isCurrentHostPresentation
        self.isPushed = isPushed
        self.fullScreenPresentationAvailable = fullScreenPresentationAvailable
    }

    var body: some View {
        if session.canRenderEntry {
            pageWithPrompts
                #if os(iOS)
                    .modifier(GlobalToastsModifier(center: refreshToast, messageOffset: detailHost == .sheet ? 76 : 20))
                #endif
                .environment(session)
                .task(id: "\(session.instanceID)-\(currentLanguage.rawValue)-\(showsHero)") {
                    await session.loadDetails(
                        language: currentLanguage,
                        includesTitleLogo: showsHero
                    ) {
                        await store?.restoreMissingParentSeries(for: session.entry)
                    }
                }
                .onChange(of: store?.lastEntryRefresh) { _, refresh in
                    guard let refresh, refresh.language == currentLanguage, session.canRenderEntry,
                        refresh.entryID == session.entry.id || refresh.parentID == session.entry.id
                    else { return }
                    session.applyManualRefresh(language: currentLanguage)
                }
                .onChange(of: session.entry.supportsEpisodeNotes) { hadOwner, hasOwner in
                    // Adopt the restored parent's episode state as the Discard baseline.
                    guard !hadOwner, hasOwner else { return }
                    session.originalUserInfo.episodeNotes = session.entry.episodeNotes
                    session.originalUserInfo.episodeBookmarks = session.entry.episodeBookmarks
                }
                .task(id: broadcastActivationTaskID) {
                    session.broadcast.update(broadcastActivationTaskID.activation)
                }
                .onChange(of: session.instanceID) {
                    cancelConversionTask()
                    #if os(iOS)
                        landscapeExpansionProgress = 0
                        isLandscapePanelPresented = false
                        isLandscapeImmersive = false
                        portraitRevealOpacity = usesLandscapePhoneLayout ? 0 : 1
                    #endif
                }
                #if os(iOS)
                    .onChange(of: usesLandscapePhoneLayout, initial: true) { _, isLandscape in
                        if isLandscape {
                            portraitRevealOpacity = 0
                        } else {
                            isLandscapeImmersive = false
                            withAnimation(.easeOut(duration: 0.16)) {
                                portraitRevealOpacity = 1
                            }
                        }
                    }
                    .task(id: session.instanceID) {
                        isLandscapePanelPresented = false
                        try? await Task.sleep(for: .milliseconds(220))
                        guard !Task.isCancelled else { return }
                        withAnimation(.spring(response: 0.55, dampingFraction: 0.86)) {
                            isLandscapePanelPresented = true
                        }
                    }
                #endif
                .onDisappear {
                    cancelConversionTask()
                }
        }
    }

    /// The scrolling page and its chrome.
    private var page: some View {
        ZStack {
            #if os(macOS)
                macPage
            #else
                iOSPage
                    .id(session.instanceID)
                    .transition(.opacity)
            #endif
        }
        .animation(Self.entryReplacementAnimation, value: session.instanceID)
        .heroIgnoresTopSafeArea(showsHero)
        .ignoresSafeArea(edges: usesFullBleedDetailLayout ? .bottom : [])
        .hiddenNavigationBarBackground()
        #if !os(macOS)
            // On the Mac the inspector's root view owns Hide Inspector.
            .animation(.default) { page in
                page.toolbar { toolbarContent }
            }
            // Leaving with unsaved changes asks, through the X; Back would keep them silently.
            .navigationBarBackButtonHidden(isPushed && hasUnsavedUserInfoChanges)
            .modifier(
                EntryDetailFullScreenToolbarMinimizationModifier(
                    keepsButtonsVisible: detailHost == .fullScreen || usesLandscapePhoneLayout
                )
            )
        #endif
        .presentationDragIndicator(usesLandscapePhoneLayout ? .hidden : .visible)
        .interactiveDismissDisabled(hasUnsavedUserInfoChanges)
        #if os(iOS)
            // A blocked swipe asks the same question as the X button.
            .onSheetDismissAttempt {
                if hasUnsavedUserInfoChanges { isConfirmingDiscard = true }
            }
        #endif
    }

    /// The page with its sheets and the season conversion dialogs.
    private var pageWithSheets: some View {
        page
            .sheet(item: activeSheetBinding, onDismiss: session.activeSheetDidDismiss) { activeSheet in
                activeSheetContent(activeSheet)
            }
            .confirmationDialog(
                EntryDetailL10n.convertToWhichSeason,
                isPresented: showSeasonPickerBinding,
                titleVisibility: .visible
            ) {
                if session.conversion.isFetchingSeasons {
                    ProgressView()
                } else if session.conversion.seasonNumberOptions.isEmpty {
                    Button(EntryDetailL10n.noSeasonsAvailable, role: .cancel) {}
                } else {
                    ForEach(session.conversion.seasonNumberOptions, id: \.self) { seasonNumber in
                        Button("Season \(seasonNumber)") {
                            startConversionTask {
                                await convertSeriesToSeason(seasonNumber: seasonNumber)
                            }
                        }
                    }
                }
                Button(EntryDetailL10n.cancel, role: .cancel) {}
            }
            .alert(
                EntryDetailL10n.siblingSeasonExists,
                isPresented: showSiblingSeasonWarningBinding
            ) {
                Button(EntryDetailL10n.convertAnyway, role: .destructive) {
                    startConversionTask {
                        await convertSeasonToSeries()
                    }
                }
                Button(EntryDetailL10n.cancel, role: .cancel) {}
            } message: {
                Text(EntryDetailL10n.siblingSeasonExistsMessage)
            }
    }

    /// The page with the tracking prompts that follow status and progress changes.
    private var pageWithPrompts: some View {
        pageWithSheets
            .alert(
                EntryDetailL10n.markAsWatchedPromptTitle,
                isPresented: isEpisodeProgressCompletionPromptPresented,
                presenting: session.presentation.episodeProgressCompletionPrompt
            ) { _ in
                Button(EntryDetailL10n.markAsWatched) {
                    updatePresentation { $0.episodeProgressCompletionPrompt = nil }
                    requestWatchStatusChange(.watched)
                }
                Button(EntryDetailL10n.notNow, role: .cancel) {
                    updatePresentation { $0.episodeProgressCompletionPrompt = nil }
                }
            } message: { prompt in
                Text(prompt.localizedMessage)
            }
            .alert(
                EntryDetailL10n.updateDatesPromptTitle,
                isPresented: isDateUpdateSuggestionPresented,
                presenting: session.presentation.dateUpdateSuggestion
            ) { suggestion in
                Button(EntryDetailL10n.dateSuggestionActionTitle(for: suggestion)) {
                    updatePresentation { $0.dateUpdateSuggestion = nil }
                    withAnimation(.default) {
                        session.entry.applyDateUpdateSuggestion(suggestion)
                    }
                    schedulePendingWatchedReviewOpportunity()
                }
                Button(EntryDetailL10n.later, role: .cancel) {
                    updatePresentation { $0.dateUpdateSuggestion = nil }
                    schedulePendingWatchedReviewOpportunity()
                }
            } message: { suggestion in
                Text(EntryDetailL10n.dateSuggestionMessage(for: suggestion))
            }
            .alert(
                EntryDetailL10n.rewatchPromptTitle,
                isPresented: showRewatchPromptBinding
            ) {
                Button(EntryDetailL10n.startRewatch) {
                    resolveRewatchPrompt(isRewatching: true)
                }
                Button(EntryDetailL10n.notARewatch, role: .cancel) {
                    resolveRewatchPrompt(isRewatching: false)
                }
            } message: {
                Text(rewatchPromptMessage)
            }
    }

    private var broadcastActivation: EntryDetailBroadcastModel.Activation {
        EntryDetailBroadcastModel.Activation(
            isEnabled: broadcastScheduleEnabled,
            entryType: session.entry.type,
            seriesStatus: session.entry.detail?.status
        )
    }

    private var broadcastActivationTaskID: BroadcastActivationTaskID {
        BroadcastActivationTaskID(
            sessionInstanceID: session.instanceID,
            activation: broadcastActivation
        )
    }

    private struct BroadcastActivationTaskID: Equatable {
        let sessionInstanceID: UUID
        let activation: EntryDetailBroadcastModel.Activation
    }

    // MARK: - Hero

    /// The iPad inspector cross-fades to another entry, and the timeline's episode card to another
    /// episode.
    ///
    /// The Mac inspector swaps instantly, as Mail and Finder do; a fade there also draws its
    /// material cards flat dark.
    static var entryReplacementAnimation: Animation? {
        #if os(macOS)
            nil
        #else
            .easeInOut(duration: 0.18)
        #endif
    }

    private var fetchedDetailAnimation: Animation {
        .smooth(duration: 0.25)
    }

    private let editingSectionRevealDelay: Duration = .milliseconds(150)

    @discardableResult
    @MainActor
    private func revealEditingSection(using proxy: ScrollViewProxy) async -> Bool {
        session.isEditingDetails = true
        do {
            try await Task.sleep(for: editingSectionRevealDelay)
        } catch {
            return false
        }
        guard !Task.isCancelled else { return false }

        withAnimation(.spring(response: 0.6, dampingFraction: 0.86)) {
            proxy.scrollTo(
                EntryDetailScrollTarget.editingSection,
                anchor: .center
            )
        }
        return true
    }

    @MainActor
    private func handleEditingRequest(using proxy: ScrollViewProxy) async {
        let requestID = editingRequestID
        guard let requestID else { return }
        guard await revealEditingSection(using: proxy) else { return }
        onEditingRequestHandled?(requestID)
    }

    // MARK: - Quick Actions

    private func quickActionsRow(
        isCentered: Bool? = nil,
        rowSpacing: CGFloat? = nil
    ) -> some View {
        EntryDetailQuickActionsRow(
            entry: session.entry,
            openInLinks: EntryOpenInLinks(
                entry: session.entry,
                homepageURL: session.model.primaryLinkURL ?? session.entry.linkToDetails
            ),
            isFavorite: session.entry.favorite,
            isCentered: isCentered ?? showsHero,
            showsConvertAction: session.entry.type != .movie,
            conversionInProgress: session.conversion.inProgress || store?.refreshingEntryID != nil,
            convertMenuTitle: { convertMenuTitle },
            dropActionTitle: dropActionTitle,
            dropActionSystemImage: dropActionSystemImage,
            dropActionIsDestructive: session.entry.watchStatus != .dropped,
            broadcastPhase: session.broadcast.phase,
            airingReminderContext: EntryDetailAiringReminderContext(
                entryIdentity: session.entryIdentity,
                displayTitle: session.model.displayTitle,
                seasonNumber: session.entry.type.seasonNumber,
                resolvedShow: session.broadcast.resolvedShow
            ),
            hasAiringReminder: airingReminders.snapshot.subscription(
                for: session.entryIdentity.rawID
            ) != nil,
            onShare: { updatePresentation { $0.activeSheet = .sharing } },
            onToggleFavorite: toggleFavorite,
            onChangePoster: { updatePresentation { $0.activeSheet = .changePoster } },
            canRefreshMetadata: store?.canRefreshMetadata(for: session.entry) == true,
            onRefreshMetadata: {
                guard let store, !session.conversion.inProgress else { return }
                let entry = session.entry
                Task { await store.refreshMetadata(for: entry, toast: refreshToast) }
            },
            onPresentBroadcastValidation: presentBroadcastValidation,
            onRetryBroadcast: session.broadcast.retryAutomaticResolution,
            onConvert: {
                startConversionTask {
                    await handleConvertTap()
                }
            },
            onToggleDroppedStatus: toggleDroppedStatus,
            rowSpacing: rowSpacing
        )
    }

    // MARK: - Sheets

    @ViewBuilder
    private func activeSheetContent(_ activeSheet: EntryDetailSheet) -> some View {
        switch activeSheet {
        case .broadcastValidation:
            EntryDetailBroadcastValidationSheet(
                model: session.broadcast,
                searchTitle: session.entry.broadcastTitleFallbackName,
                displayTitle: session.model.displayTitle
            )
            .presentationBackground(Color.platformSystemGroupedBackground)
            .macSheetFrame(width: 600, height: 620)
        case .changePoster:
            NavigationStack {
                PosterSelectionView(
                    tmdbID: session.entry.tmdbID,
                    type: session.entry.type,
                    originalPosterLanguageCode: session.entry.originalLanguageCode
                        ?? session.entry.parentSeriesEntry?.originalLanguageCode
                ) { url in
                    if url != session.entry.posterURL || !session.entry.usingCustomPoster {
                        session.entry.updateCustomPosterURL(url)
                    }
                }
                .navigationTitle(EntryDetailL10n.changePoster)
            }
        case .sharing:
            AnimeSharingSheet(entry: session.entry)
        }
    }

    // MARK: - Shared Hero

    private var heroSection: some View {
        EntryDetailHeroSection(
            image: session.model.heroImage
                ?? session.entry.backdropImage
                ?? session.entry.posterImage(.posterFull),
            logoImage: session.model.logoImage,
            displayTitle: session.model.displayTitle,
            subtitleText: session.model.subtitleText,
            metadataLineItems: session.model.metadataLineItems,
            genreNames: session.model.genreNames,
            accentColor: session.entry.favorite ? .orange : .blue,
            pageBackground: detailHost.pageBackground,
            scrollCoordinateSpaceName: scrollCoordinateSpaceName,
            height: heroHeight
        )
    }

    // MARK: - iOS Page

    #if !os(macOS)
        /// The page swaps layouts without a system slide transition.
        ///
        /// After rotation to portrait, a very short fade lifts the new layout into place.
        private var iOSPage: some View {
            ScrollViewReader { proxy in
                Group {
                    if usesFullBleedDetailLayout {
                        landscapePageContent(proxy)
                            .transition(.identity)
                    } else {
                        portraitPageContent(proxy)
                            .opacity(portraitRevealOpacity)
                            .transition(.identity)
                    }
                }
                .task(id: editingRequestID) {
                    await handleEditingRequest(using: proxy)
                }
            }
            .animation(fetchedDetailAnimation, value: session.model.fetchedDetailRevision)
        }

        private func portraitPageContent(_ proxy: ScrollViewProxy) -> some View {
            ScrollView(showsIndicators: false) {
                // The scroll layout can evaluate this closure even after its parent
                // has stopped presenting the session.
                if session.canRenderEntry {
                    iOSPageContent(proxy)
                        .environment(\.entryDetailReveal, EntryDetailRevealAction(proxy))
                }
            }
            .supportedSwipeActionsContainer()
            .scrollPosition($session.scrollPosition)
            .coordinateSpace(name: scrollCoordinateSpaceName)
            .preferredNavigationBarScrollEdgeEffect()
        }

        /// The iOS page: a hero with the title and quick actions, then the detail cards.
        private func iOSPageContent(_ proxy: ScrollViewProxy) -> some View {
            VStack(spacing: 0) {
                heroSection

                VStack(alignment: .leading, spacing: 20) {
                    quickActionsRow()
                        .padding(.top, -20)
                        .padding(.bottom, 4)
                    detailsContent(proxy)
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 40)
                .frame(maxWidth: 1_000)
                .frame(maxWidth: .infinity)
            }
        }

        /// A landscape iPhone keeps the still full screen, puts the existing title at the
        /// top-leading edge and actions at the bottom-leading edge, and presents the
        /// portrait-width detail cards as a scrolling column at the trailing edge.
        private func landscapePageContent(_ proxy: ScrollViewProxy) -> some View {
            GeometryReader { geometry in
                let panelStyle = landscapePanelStyle(for: geometry.size)
                let metrics = EntryDetailLandscapeMetrics(
                    size: geometry.size,
                    panelStyle: panelStyle
                )
                let panelIsPresented = isLandscapePanelPresented
                let isCompactCover = usesCompactPhoneLandscapeLayout(for: geometry.size)

                HStack(alignment: .bottom, spacing: 0) {
                    landscapeInfoColumn(size: geometry.size)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(
                            .leading,
                            detailHost == .fullScreen ? 0 : (isCompactCover ? 12 : 16)
                        )
                        .padding(.trailing, isCompactCover ? 6 : 10)
                        .padding(.top, 20)
                        .padding(.bottom, 36)

                    landscapeDetailsPanel(proxy, metrics: metrics)
                        .frame(
                            width: metrics.panelWidth,
                            height: metrics.expandedHeight,
                            alignment: .bottom
                        )
                        .offset(
                            y: panelIsPresented ? 0 : metrics.collapsedHeight
                        )
                        .opacity(
                            panelIsPresented && !isLandscapeImmersive ? 1 : 0
                        )
                        .allowsHitTesting(
                            panelIsPresented && !isLandscapeImmersive
                        )
                        .accessibilityHidden(isLandscapeImmersive)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.horizontal, detailHost == .fullScreen ? 24 : 0)
            }
            .background {
                landscapeBackdrop.ignoresSafeArea()
            }
            .environment(\.entryDetailReveal, EntryDetailRevealAction(proxy))
        }

        private var landscapeBackdrop: some View {
            ZStack {
                EntryDetailHeroArtwork(
                    image: session.model.heroImage
                        ?? session.entry.backdropImage
                        ?? session.entry.posterImage(.posterFull),
                    accentColor: session.entry.favorite ? .orange : .blue
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Keep the existing top scrim behind the toolbar and grabber.
                LinearGradient(
                    colors: [.black.opacity(0.42), .clear],
                    startPoint: .top,
                    endPoint: UnitPoint(x: 0.5, y: 0.22)
                )
            }
            .overlay {
                // Pulling the right column up dims its backdrop, as Notification Center does.
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.3),
                        .init(color: .black.opacity(0.12), location: 0.48),
                        .init(color: .black.opacity(0.6), location: 1)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .opacity(landscapeExpansionProgress * (isLandscapeImmersive ? 0 : 1))
                .allowsHitTesting(false)
            }
            .clipped()
            .contentShape(Rectangle())
            .onLongPressGesture(
                minimumDuration: 0.4,
                maximumDistance: 12,
                perform: {
                    withAnimation(.smooth(duration: 0.18)) {
                        isLandscapeImmersive = true
                    }
                },
                onPressingChanged: { pressing in
                    guard !pressing else { return }
                    withAnimation(.smooth(duration: 0.18)) {
                        isLandscapeImmersive = false
                    }
                }
            )
        }

        private func landscapeInfoColumn(size: CGSize) -> some View {
            let isCompactCover = usesCompactPhoneLandscapeLayout(for: size)
            return VStack(alignment: .leading, spacing: 0) {
                if detailHost == .fullScreen {
                    Spacer(minLength: 16)
                }

                EntryDetailHeroTextBlock(
                    logoImage: session.model.logoImage,
                    displayTitle: session.model.displayTitle,
                    subtitleText: session.model.subtitleText,
                    metadataLineItems: session.model.metadataLineItems,
                    genreNames: session.model.genreNames,
                    alignment: .leading,
                    tone: .system,
                    showsSupportingTextBackdrop: true,
                    supportingTextOpacity: isLandscapeImmersive ? 0 : 1,
                    logoHeight: isCompactCover ? 66 : 78
                )
                .frame(maxWidth: 340, alignment: .leading)

                if detailHost == .fullScreen {
                    Spacer().frame(height: 20)
                } else {
                    Spacer(minLength: 16)
                }

                quickActionsRow(
                    isCentered: false,
                    rowSpacing: isCompactCover ? 6 : nil
                )
                .controlSize(
                    usesCompactPhoneLandscapeLayout(for: size) ? .mini : .regular
                )
                .opacity(isLandscapeImmersive ? 0 : 1)
                .allowsHitTesting(!isLandscapeImmersive)
                .accessibilityHidden(isLandscapeImmersive)
            }
            .frame(maxWidth: 340, maxHeight: .infinity, alignment: .topLeading)
        }

        private var landscapePanelGrabber: some View {
            Capsule()
                .fill(.primary.opacity(0.32))
                .frame(width: 36, height: 5)
                .padding(.top, 8)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }

        private func landscapeDetailsPanel(
            _ proxy: ScrollViewProxy,
            metrics: EntryDetailLandscapeMetrics
        ) -> some View {
            let panelHeight = metrics.panelHeight(progress: landscapeExpansionProgress)

            return ZStack(alignment: .bottom) {
                Color.clear
                    .frame(width: metrics.panelWidth, height: panelHeight)
                    .popupGlassPanel(cornerRadius: 30)

                landscapeDetailsColumn(
                    proxy,
                    expansionDistance: metrics.expansionDistance
                )
                .frame(
                    width: metrics.panelWidth,
                    height: metrics.expandedHeight,
                    alignment: .bottom
                )
                .mask(alignment: .bottom) {
                    RoundedRectangle(
                        cornerRadius: 30,
                        style: .continuous
                    )
                    .frame(width: metrics.panelWidth, height: panelHeight)
                }

                Color.clear
                    .frame(width: metrics.panelWidth, height: panelHeight)
                    .overlay(alignment: .top) {
                        landscapePanelGrabber
                    }
                    .allowsHitTesting(false)
            }
            .frame(
                width: metrics.panelWidth,
                height: metrics.expandedHeight,
                alignment: .bottom
            )
        }

        private func landscapeDetailsColumn(
            _ proxy: ScrollViewProxy,
            expansionDistance: CGFloat
        ) -> some View {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    Color.clear
                        .frame(height: expansionDistance)

                    VStack(alignment: .leading, spacing: 20) {
                        detailsContent(proxy)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 40)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .supportedSwipeActionsContainer()
            .scrollPosition($session.scrollPosition)
            .preferredNavigationBarScrollEdgeEffect()
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, offset in
                let progress =
                    expansionDistance > 0 ? offset / expansionDistance : 0
                landscapeExpansionProgress = min(max(progress, 0), 1)
            }
        }
    #endif

    // MARK: - Mac Inspector

    #if os(macOS)
        private var macPage: some View {
            ScrollViewReader { proxy in
                macPageContent(proxy)
                    .task(id: editingRequestID) {
                        await handleEditingRequest(using: proxy)
                    }
            }
            .animation(fetchedDetailAnimation, value: session.model.fetchedDetailRevision)
            // The Mac inspector keeps this tree across entries: rebuilding it on every
            // selection made the List lag (docs-ai 041). A switch updates it in place,
            // without the animations its entry values would otherwise trigger.
            .transaction(value: session.instanceID) { transaction in
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
            .transition(.opacity)
        }

        private func macPageContent(_ proxy: ScrollViewProxy) -> some View {
            ScrollView(showsIndicators: false) {
                // The scroll layout can evaluate this closure even after its parent
                // has stopped presenting the session.
                if session.canRenderEntry {
                    macInspectorContent(proxy)
                }
            }
            .supportedSwipeActionsContainer()
            .scrollPosition($session.scrollPosition)
            .coordinateSpace(name: scrollCoordinateSpaceName)
            .preferredNavigationBarScrollEdgeEffect()
        }

        /// Either header sits above the same native Mac controls and grouped cards.
        private func macInspectorContent(_ proxy: ScrollViewProxy) -> some View {
            VStack(alignment: .leading, spacing: 0) {
                switch macHeaderStyle {
                case .compact:
                    MacEntryDetailHeader(
                        posterImage: session.entry.posterImage(.posterThumbnail),
                        displayTitle: session.model.displayTitle,
                        subtitleText: session.model.subtitleText,
                        metadataLineItems: session.model.metadataLineItems,
                        genreNames: session.model.genreNames
                    ) {
                        quickActionsRow()
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 16)
                case .cinematic:
                    heroSection
                        .onAppear {
                            // No poster is visible in this mode; a batch must not fly one
                            // from the compact header's last recorded position.
                            posterFlight?.sourceFrame = nil
                        }
                }

                VStack(alignment: .leading, spacing: 12) {
                    if macHeaderStyle == .cinematic {
                        // Overlaps the hero's fade, as on iOS.
                        quickActionsRow()
                            .padding(.top, -20)
                            .padding(.bottom, 4)
                    }
                    detailsContent(proxy)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 24)
            }
            .environment(\.popupPanelStyle, .grouped)
        }
    #endif

    // MARK: - Details Content

    @ViewBuilder
    private func detailsContent(_ proxy: ScrollViewProxy) -> some View {
        if !session.model.statCards.isEmpty {
            EntryDetailStatGrid(
                availableCards: session.model.statCards,
                productionCompanies: session.model.productionCompanies,
                entryType: session.entry.type,
                showProductionCompanyInsteadOfRuntime: showProductionCompanyInsteadOfRuntime,
                canJumpToEpisodes: hasEpisodesSection,
                onJumpToEpisodes: {
                    withAnimation(.spring(response: 0.6, dampingFraction: 0.86)) {
                        proxy.scrollTo(EntryDetailScrollTarget.episodesSection, anchor: .top)
                    }
                }
            )
        }

        editingSection

        sectionCard(EntryDetailL10n.overview, systemImage: "text.alignleft") {
            Text(session.model.overviewText)
                .font(.body)
                .foregroundStyle(.primary)
                .lineSpacing(4)
                .frame(maxWidth: .infinity, alignment: .leading)
        }

        if !session.model.characterCards.isEmpty {
            PopupDisclosureCard(
                session.model.characterSectionTitle,
                systemImage: "person.2.fill",
                isExpanded: $session.isCharacterExpanded
            ) {
                horizontalCards(session.model.characterCards) { card in
                    PersonCardView(card: card)
                }
            }
        }

        if !session.model.staffCards.isEmpty {
            PopupDisclosureCard(
                EntryDetailL10n.staff,
                systemImage: "person.2.fill",
                isExpanded: $session.isStaffExpanded
            ) {
                horizontalCards(session.model.staffCards) { card in
                    PersonCardView(card: card)
                }
            }
        }

        switch session.entry.type {
        case .series:
            if !session.model.seasonCards.isEmpty {
                LazyVStack(spacing: 18) {
                    ForEach(session.model.seasonCards) { season in
                        SeriesSeasonEpisodeGroupView(
                            season: season,
                            entry: session.entry,
                            seriesTMDbID: session.entry.tmdbID,
                            language: currentLanguage,
                            watchStatus: session.entry.watchStatus,
                            episodeProgressSummary: episodeProgressTrackingEnabled
                                ? session.entry.episodeProgressSummary(
                                    forSeason: season.seasonNumber
                                ) : nil,
                            collapseByDefault: session.model.collapseSeriesSeasonsByDefault,
                            sectionTitle: season.id == session.model.seasonCards.first?.id
                                ? EntryDetailL10n.episodes
                                : nil,
                            sectionSystemImage: season.id == session.model.seasonCards.first?.id
                                ? "play.rectangle.on.rectangle.fill"
                                : nil
                        )
                        .id("\(season.id)-\(session.model.collapseSeriesSeasonsByDefault)")
                    }
                }
                .id(EntryDetailScrollTarget.episodesSection)
            }
        case .season:
            if !session.model.episodeCards.isEmpty {
                sectionCard(EntryDetailL10n.episodes, systemImage: "play.rectangle.on.rectangle.fill") {
                    LazyVStack(spacing: 10) {
                        ForEach(session.model.episodeCards) { episode in
                            EpisodeRowView(
                                card: episode,
                                previewContext: .init(
                                    seriesTMDbID: session.entry.type.parentSeriesID
                                        ?? session.entry.tmdbID,
                                    seasonNumber: session.entry.type.seasonNumber ?? 0,
                                    language: currentLanguage
                                ),
                                isWatched: episodeProgressTrackingEnabled
                                    && EntryDetailEpisodePresentation.isEpisodeWatched(
                                        episode.episodeNumber,
                                        inSeason: session.entry.type.seasonNumber ?? 0,
                                        watchStatus: session.entry.watchStatus,
                                        summary: session.entry.episodeProgressSummary(
                                            forSeason: session.entry.type.seasonNumber ?? 0
                                        )
                                    ),
                                entry: session.entry
                            )
                        }
                    }
                }
                #if os(macOS)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                #else
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                #endif
                .id(EntryDetailScrollTarget.episodesSection)
            }
        case .movie:
            EmptyView()
        }

        if let errorMessage = session.model.loadError {
            sectionCard(EntryDetailL10n.tmdb) {
                ContentUnavailableView(
                    String(localized: EntryDetailL10n.couldNotLoadDetails),
                    systemImage: "wifi.exclamationmark",
                    description: Text(errorMessage)
                )
                .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private var editingSection: some View {
        EntryDetailTrackingSection(
            entry: session.entry,
            originalNotes: session.originalUserInfo.notes,
            originalEpisodeNotes: session.originalUserInfo.episodeNotes,
            scoringEnabled: scoringEnabled,
            episodeProgressTrackingEnabled: episodeProgressTrackingEnabled,
            onWatchStatusSelected: requestWatchStatusChange,
            onEpisodeProgressCompletionSuggested: handleEpisodeProgressCompletionSuggestion,
            isEditingDetails: $session.isEditingDetails
        )
        .id(EntryDetailScrollTarget.editingSection)
    }

    @ViewBuilder
    private func sectionCard<Content: View>(
        _ title: LocalizedStringResource,
        systemImage: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        PopupSectionCard(title, systemImage: systemImage) {
            content()
        }
    }

    @ViewBuilder
    private func horizontalCards<Data: RandomAccessCollection, Content: View>(
        _ data: Data,
        @ViewBuilder content: @escaping (Data.Element) -> Content
    ) -> some View where Data.Element: Identifiable {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(data) { element in
                    content(element)
                }
            }
            .padding(.horizontal, 2)
        }
    }

    // MARK: - Toolbar

    private var trailingToolbarPlacement: ToolbarItemPlacement {
        #if os(iOS)
            detailHost == .fullScreen ? .topBarTrailing : .sheetTrailing
        #else
            .sheetTrailing
        #endif
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        // There is nothing to cancel until something changes.
        if hasUnsavedUserInfoChanges {
            ToolbarItem(placement: .cancellationAction) {
                EntryDetailCancelButton(isConfirmingDiscard: $isConfirmingDiscard) {
                    discardUserEdits()
                    closePresentation()
                }
            }
        }
        #if os(iOS)
            if showsFullScreenDetailToggle {
                ToolbarItem(placement: trailingToolbarPlacement) {
                    Button(action: toggleFullScreenPresentation) {
                        Image(
                            systemName: detailHost == .fullScreen
                                ? "arrow.down.right.and.arrow.up.left"
                                : "arrow.up.left.and.arrow.down.right"
                        )
                    }
                    .accessibilityLabel(
                        Text(
                            detailHost == .fullScreen
                                ? EntryDetailL10n.exitFullScreen
                                : EntryDetailL10n.expandToFullScreen
                        )
                    )
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                }
                .sharedBackgroundVisibility(.hidden)
            }
        #endif
        // Pushed, Back stands in for the checkmark until there is something to save.
        if !isPushed || hasUnsavedUserInfoChanges {
            if showsFullScreenDetailToggle {
                ToolbarItem(placement: trailingToolbarPlacement) {
                    EntryDetailDoneButton(action: saveAndDismissIfNeeded)
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                }
                .sharedBackgroundVisibility(.hidden)
            } else {
                ToolbarItem(placement: trailingToolbarPlacement) {
                    EntryDetailDoneButton(action: saveAndDismissIfNeeded)
                }
            }
        }
    }

    // MARK: - Actions

    #if os(iOS)
        private func toggleFullScreenPresentation() {
            // The library migrates the host as this preference changes.
            prefersFullScreenPresentation.toggle()
        }
    #endif

    private func toggleFavorite() {
        session.toggleFavorite()
    }

    private func toggleDroppedStatus() {
        requestWatchStatusChange(session.entry.watchStatus == .dropped ? .watching : .dropped)
    }

    private func presentBroadcastValidation() {
        updatePresentation { $0.activeSheet = .broadcastValidation }
        session.broadcast.startTitleFallback(named: session.entry.broadcastTitleFallbackName)
    }

    private var dropActionTitle: LocalizedStringResource {
        session.entry.watchStatus == .dropped
            ? EntryDetailL10n.undrop : EntryDetailL10n.markAsDropped
    }

    private var dropActionSystemImage: String {
        session.entry.watchStatus == .dropped ? "arrow.uturn.backward.circle" : "xmark.circle"
    }

    private var hasUnsavedUserInfoChanges: Bool {
        session.entry.userInfoHasChanges(comparedTo: session.originalUserInfo)
    }

    private var isEpisodeProgressCompletionPromptPresented: Binding<Bool> {
        Binding(
            get: { session.presentation.episodeProgressCompletionPrompt != nil },
            set: { isPresented in
                if !isPresented {
                    updatePresentation { presentation in
                        presentation.episodeProgressCompletionPrompt = nil
                    }
                }
            }
        )
    }

    private var showRewatchPromptBinding: Binding<Bool> {
        Binding(
            get: { session.presentation.showRewatchPrompt },
            set: { isPresented in
                if !isPresented {
                    updatePresentation { presentation in
                        presentation.showRewatchPrompt = false
                    }
                }
            }
        )
    }

    private var isDateUpdateSuggestionPresented: Binding<Bool> {
        Binding(
            get: { session.presentation.dateUpdateSuggestion != nil },
            set: { isPresented in
                if !isPresented {
                    updatePresentation { presentation in
                        presentation.dateUpdateSuggestion = nil
                    }
                }
            }
        )
    }

    private var activeSheetBinding: Binding<EntryDetailSheet?> {
        Binding(
            get: { session.presentation.activeSheet },
            set: { activeSheet in
                updatePresentation { presentation in
                    presentation.activeSheet = activeSheet
                }
            }
        )
    }

    private var showSeasonPickerBinding: Binding<Bool> {
        Binding(
            get: { session.presentation.showSeasonPicker },
            set: { isPresented in
                updatePresentation { presentation in
                    presentation.showSeasonPicker = isPresented
                }
            }
        )
    }

    private var showSiblingSeasonWarningBinding: Binding<Bool> {
        Binding(
            get: { session.presentation.showSiblingSeasonWarning },
            set: { isPresented in
                updatePresentation { presentation in
                    presentation.showSiblingSeasonWarning = isPresented
                }
            }
        )
    }

    private func updatePresentation(
        _ update: (inout EntryDetailPresentationState) -> Void
    ) {
        session.updatePresentation(
            from: hostPresentationID,
            ifCurrent: isCurrentHostPresentation,
            update
        )
    }

    private func saveAndDismissIfNeeded() {
        if hasUnsavedUserInfoChanges {
            saveUserEdits()
        }
        closePresentation()
    }

    private func requestWatchStatusChange(_ status: AnimeEntry.WatchStatus) {
        guard session.entry.watchStatus != status else { return }

        let mayBeRewatch = session.entry.watchStatus == .watched && status == .watching
        let creditsCompletion =
            status == .watched
            && (session.entry.type == .series || session.entry.type == .movie)

        withAnimation(.default) {
            _ = session.entry.updateWatchStatus(status)
        }
        if mayBeRewatch {
            // The date suggestion follows once the user answers the rewatch prompt.
            updatePresentation { $0.showRewatchPrompt = true }
            return
        }
        updatePresentation {
            $0.dateUpdateSuggestion = session.entry.dateUpdateSuggestion(forTargetStatus: status)
        }
        if creditsCompletion {
            appReview.record(.entryWatched(entryID: session.entry.libraryIdentity), scheduleRequest: false)
            session.hasPendingWatchedReviewOpportunity = true
            if session.presentation.dateUpdateSuggestion == nil {
                schedulePendingWatchedReviewOpportunity()
            }
        }
    }

    private func resolveRewatchPrompt(isRewatching: Bool) {
        if isRewatching {
            withAnimation(.default) {
                session.startRewatch()
            }
        }
        updatePresentation {
            $0.showRewatchPrompt = false
            $0.dateUpdateSuggestion = session.entry.dateUpdateSuggestion(forTargetStatus: .watching)
        }
    }

    private var rewatchPromptMessage: LocalizedStringResource {
        session.entry.type == .movie
            ? EntryDetailL10n.rewatchPromptMovieMessage
            : EntryDetailL10n.rewatchPromptEpisodeMessage
    }

    private func schedulePendingWatchedReviewOpportunity() {
        guard session.hasPendingWatchedReviewOpportunity else { return }
        session.hasPendingWatchedReviewOpportunity = false
        appReview.scheduleRequestIfEligible()
    }

    private func handleEpisodeProgressCompletionSuggestion(
        _ prompt: AnimeEntryEpisodeProgressCompletionPrompt
    ) {
        updatePresentation { $0.episodeProgressCompletionPrompt = prompt }
    }

    private var convertMenuTitle: LocalizedStringResource {
        switch session.entry.type {
        case .series:
            EntryDetailL10n.convertToSeason
        case .season:
            EntryDetailL10n.convertToSeries
        case .movie:
            preconditionFailure("Movies do not expose conversion actions.")
        }
    }

    private func saveUserEdits() {
        do {
            try session.saveUserEdits()
        } catch {
            ToastCenter.global.completionState = .failed(message: error.localizedDescription)
        }
    }

    private func discardUserEdits() {
        do {
            try session.discardUserEdits()
        } catch {
            ToastCenter.global.completionState = .failed(message: error.localizedDescription)
        }
        #if !os(macOS)
            // The Mac inspector keeps Tracking open; it is the inspector's main content.
            withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) {
                session.isEditingDetails = false
            }
        #endif
    }

    private func handleConvertTap() async {
        guard !session.conversion.inProgress else { return }
        switch session.entry.type {
        case .series:
            await presentSeasonPicker()
        case .season:
            if hasSiblingSeasonEntry {
                updatePresentation { $0.showSiblingSeasonWarning = true }
            } else {
                await convertSeasonToSeries()
            }
        case .movie:
            return
        }
    }

    private var hasSiblingSeasonEntry: Bool {
        session.model.hasSiblingSeasonEntry(for: session.entry)
    }

    private func presentSeasonPicker() async {
        session.conversion.isFetchingSeasons = true
        session.conversion.inProgress = true
        defer {
            session.conversion.isFetchingSeasons = false
            session.conversion.inProgress = false
        }
        do {
            session.conversion.seasonNumberOptions = try await session.model.seasonNumberOptions(
                for: session.entry,
                language: currentLanguage
            )
            guard !Task.isCancelled else { return }
            updatePresentation { $0.showSeasonPicker = true }
        } catch {
            guard !Task.isCancelled, !Self.isCancellation(error) else { return }
            ToastCenter.global.completionState = .failed(message: error.localizedDescription)
        }
    }

    private func convertSeasonToSeries() async {
        guard case .season(_, _) = session.entry.type else { return }
        session.conversion.inProgress = true
        defer { session.conversion.inProgress = false }
        do {
            try await session.model.convertSeasonToSeries(
                session.entry,
                language: currentLanguage,
                posterLanguage: posterLanguage
            )
            guard !Task.isCancelled else { return }
            ToastCenter.global.completionState = .completed(EntryDetailL10n.convertedToSeries)
            closePresentation()
        } catch {
            guard !Task.isCancelled, !Self.isCancellation(error) else { return }
            ToastCenter.global.completionState = .failed(message: error.localizedDescription)
        }
    }

    private func convertSeriesToSeason(seasonNumber: Int) async {
        session.conversion.inProgress = true
        defer { session.conversion.inProgress = false }
        do {
            try await session.model.convertSeriesToSeason(
                session.entry,
                seasonNumber: seasonNumber,
                language: currentLanguage,
                posterLanguage: posterLanguage
            )
            guard !Task.isCancelled else { return }
            ToastCenter.global.completionState = .completed(EntryDetailL10n.convertedToSeason)
            closePresentation()
        } catch {
            guard !Task.isCancelled, !Self.isCancellation(error) else { return }
            ToastCenter.global.completionState = .failed(message: error.localizedDescription)
        }
    }

    private func startConversionTask(
        _ operation: @escaping @MainActor () async -> Void
    ) {
        guard conversionTask == nil, store?.refreshingEntryID == nil else { return }

        let taskID = UUID()
        conversionTaskID = taskID
        conversionTask = Task { @MainActor in
            await operation()
            guard conversionTaskID == taskID else { return }
            conversionTask = nil
            conversionTaskID = nil
        }
    }

    private func cancelConversionTask() {
        conversionTask?.cancel()
        conversionTask = nil
        conversionTaskID = nil
    }

    private func closePresentation() {
        if let onClose {
            onClose(session.entryIdentity)
        } else {
            dismiss()
        }
    }

    private static func isCancellation(_ error: Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }
}

/// The sheet's X, shown only with unsaved edits. It asks before discarding them; a blocked
/// swipe presents the same dialog.
fileprivate struct EntryDetailCancelButton: View {
    @Binding var isConfirmingDiscard: Bool
    let discard: () -> Void

    var body: some View {
        Button {
            isConfirmingDiscard = true
        } label: {
            SheetCloseLabel(title: EntryDetailL10n.cancel)
        }
        .accessibilityLabel(Text(EntryDetailL10n.cancel))
        .confirmationDialog(
            EntryDetailL10n.discardChanges,
            isPresented: $isConfirmingDiscard,
            titleVisibility: .hidden
        ) {
            Button(EntryDetailL10n.discardChanges, role: .destructive, action: discard)
            Button(EntryDetailL10n.keepEditing, role: .cancel) {}
        } message: {
            Text(EntryDetailL10n.discardChangesMessage)
        }
    }
}

/// The sheet's checkmark: saves and closes.
fileprivate struct EntryDetailDoneButton: View {
    let action: () -> Void

    var body: some View {
        // A plain glass button; the system confirm role draws a tinted, prominent one.
        Button(action: action) {
            SheetConfirmLabel(title: EntryDetailL10n.done)
        }
    }
}
