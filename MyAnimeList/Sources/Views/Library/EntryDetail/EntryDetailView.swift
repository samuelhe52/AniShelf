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

#if os(iOS)
    import UIKit
#endif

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
    /// The local x coordinate where the physical right display half starts, when the
    /// foldable's hinge makes that relevant.
    let trailingHalfStart: CGFloat?

    var panelWidth: CGFloat {
        switch panelStyle {
        case .floating:
            return min(size.width * 0.54, 440)
        case .floatingCompactCover:
            return min(
                size.width * 0.62,
                440,
                max(size.width - Self.compactCoverInfoColumnMinimum, 0)
            )
        case .floatingRightHalf:
            var width = min(size.width * 0.54, 440, size.width / 2 - 24)
            if let trailingHalfStart {
                // A partially folded inner display aligns the panel with the vertical
                // system bar at the trailing edge instead of leaving the usual margin.
                width = min(width, max(size.width - trailingHalfStart, 0))
            }
            return width
        }
    }
    /// The expanded panel runs to the top edge; the toolbar overlays its content.
    var expandedTopInset: CGFloat { 0 }
    var expandedHeight: CGFloat { max(size.height - expandedTopInset, 1) }
    var collapsedHeight: CGFloat { min(size.height * 0.47, expandedHeight) }
    var expansionDistance: CGFloat { max(expandedHeight - collapsedHeight, 0) }
    var compactCollapsedHeight: CGFloat { min(48, expandedHeight) }

    var supportsCompactPhoneSheetPresentation: Bool {
        switch panelStyle {
        case .floating, .floatingCompactCover:
            true
        case .floatingRightHalf:
            false
        }
    }

    func panelHeight(progress: CGFloat) -> CGFloat {
        collapsedHeight + min(max(progress, 0), 1) * expansionDistance
    }

    func panelHeight(progress: CGFloat, compactPhoneSheet: Bool) -> CGFloat {
        let collapsedHeight = compactPhoneSheet ? compactCollapsedHeight : self.collapsedHeight
        let expansionDistance = max(expandedHeight - collapsedHeight, 0)
        return collapsedHeight + min(max(progress, 0), 1) * expansionDistance
    }

    func initialExpansionDistance(compactPhoneSheet: Bool) -> CGFloat {
        guard compactPhoneSheet else { return 0 }
        return max(expandedHeight * 0.75 - compactCollapsedHeight, 0)
    }

    func expansionDistance(compactPhoneSheet: Bool) -> CGFloat {
        let collapsedHeight = compactPhoneSheet ? compactCollapsedHeight : self.collapsedHeight
        return max(expandedHeight - collapsedHeight, 0)
    }
}

/// A short frosted band at the top of the tabletop detail feed.
///
/// The content fades into it as it scrolls underneath, so the feed does not meet the artwork
/// with a hard edge.
fileprivate struct EntryDetailProgressiveTopBlur: View {
    let height: CGFloat

    var body: some View {
        ZStack(alignment: .top) {
            Rectangle()
                .fill(.ultraThinMaterial)
                .frame(height: height)
                .mask(blurMask)

            Rectangle()
                .fill(.ultraThinMaterial)
                .frame(height: height * 0.65)
                .mask(blurMask)
                .opacity(0.8)

            Rectangle()
                .fill(.thinMaterial)
                .frame(height: height * 0.45)
                .mask(blurMask)
                .opacity(0.75)
        }
        .frame(height: height, alignment: .top)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var blurMask: some View {
        LinearGradient(
            stops: [
                .init(color: .black, location: 0),
                .init(color: .black.opacity(0.55), location: 0.45),
                .init(color: .clear, location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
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

    fileprivate struct EntryDetailHingeFoldObserver: ViewModifier {
        @Binding var isPartiallyOpen: Bool
        @Binding var hasHinge: Bool

        func body(content: Content) -> some View {
            if #available(iOS 27.1, *) {
                content.onHingeChange { _, context in
                    let isPartiallyOpenNow = context.hinge?.status == .partiallyOpen
                    let hasHingeNow = context.hinge != nil
                    if isPartiallyOpen != isPartiallyOpenNow {
                        isPartiallyOpen = isPartiallyOpenNow
                    }
                    if hasHinge != hasHingeNow {
                        hasHinge = hasHingeNow
                    }
                }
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
        @Environment(\.windowSceneIdentifier) private var windowSceneIdentifier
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
        @State private var landscapeLatestScrollDistance: CGFloat = 0
        @State private var isLandscapePanelCollapsed = true
        @State private var isLandscapePanelPresented = false
        @State private var isLandscapeImmersive = false
        @State private var isHingePartiallyOpen = false
        @State private var hasPhysicalHinge = false
        @State private var isTabletopFeedScrolled = false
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

    private static let tabletopHeaderHeight: CGFloat = 44
    private static let tabletopTopBlurHeight: CGFloat = 56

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

    /// Compact landscape panels are used by standard phones, not foldable displays.
    private var usesCompactPhoneLandscapePanel: Bool {
        #if os(iOS)
            UIDevice.current.userInterfaceIdiom == .phone
                && usesLandscapePhoneLayout && !hasPhysicalHinge
        #else
            false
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

    #if os(iOS)
        private var detailWindowScene: UIWindowScene? {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            return windowSceneIdentifier.flatMap { identifier in
                scenes.first { $0.session.persistentIdentifier == identifier }
            }
                ?? scenes.first { $0.activationState == .foregroundActive }
        }
    #endif

    /// The physical window width, used to find the hinge when the compact foldable display
    /// reserves part of a landscape window for its vertical bar.
    private var physicalWindowWidth: CGFloat? {
        #if os(iOS)
            guard let scene = detailWindowScene else { return nil }
            if let keyWindow = scene.windows.first(where: \.isKeyWindow) {
                return keyWindow.bounds.width
            }
            return scene.windows.map(\.bounds.width).max()
        #else
            return nil
        #endif
    }

    #if os(iOS)
        private var windowTopSafeAreaInset: CGFloat {
            guard let scene = detailWindowScene else { return 0 }
            let window = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first
            return window?.safeAreaInsets.top ?? 0
        }
    #endif

    /// On a partially folded inner display in landscape, the physical fold sits farther
    /// right than the middle of the compacted layout width.
    private func physicalTrailingHalfStart(
        for size: CGSize,
        panelStyle: EntryDetailLandscapePanelStyle
    ) -> CGFloat? {
        #if os(iOS)
            guard panelStyle == .floatingRightHalf, isHingePartiallyOpen,
                let physicalWidth = physicalWindowWidth, physicalWidth > size.width
            else { return nil }

            var leadingVerticalBarInset: CGFloat = 0
            if #available(iOS 27.1, *), environment.toolbarVerticalEdge == .leading {
                leadingVerticalBarInset = physicalWidth - size.width
            }
            return physicalWidth / 2 - leadingVerticalBarInset
        #else
            return nil
        #endif
    }

    /// A partially folded inner display can use its two physical halves as a tabletop:
    /// artwork above, detail feed below.
    private var usesPhonePartiallyOpenFullScreen: Bool {
        #if os(iOS)
            detailHost == .fullScreen && UIDevice.current.userInterfaceIdiom == .phone
                && isHingePartiallyOpen
        #else
            false
        #endif
    }

    private func usesTabletopPortraitLayout(for size: CGSize) -> Bool {
        usesPhonePartiallyOpenFullScreen && size.height > size.width
    }

    /// Full-screen portrait pages, including iPad, keep the title and actions leading at the top.
    private func placesFullScreenInfoAtTop(for size: CGSize) -> Bool {
        detailHost == .fullScreen && size.height > size.width
    }

    /// iPad portrait keeps the full-screen title block clear of the status bar.
    ///
    /// The iPhone Duo's inner portrait display has no leading status item, matching the
    /// tabletop layout.
    private func fullScreenInfoTopPadding(for size: CGSize) -> CGFloat {
        guard placesFullScreenInfoAtTop(for: size) else { return 20 }
        #if os(iOS)
            return 20 + (UIDevice.current.userInterfaceIdiom == .pad ? windowTopSafeAreaInset : 0)
        #else
            return 20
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
                        landscapeLatestScrollDistance = 0
                        isLandscapePanelCollapsed = true
                        isLandscapePanelPresented = false
                        isLandscapeImmersive = false
                        portraitRevealOpacity = usesLandscapePhoneLayout ? 0 : 1
                    #endif
                }
                #if os(iOS)
                    .onChange(of: usesLandscapePhoneLayout, initial: true) { _, isLandscape in
                        if isLandscape {
                            portraitRevealOpacity = 0
                            if usesCompactPhoneLandscapePanel {
                                landscapeExpansionProgress = 0
                                landscapeLatestScrollDistance = 0
                                isLandscapePanelCollapsed = true
                                session.scrollPosition.scrollTo(y: 0)
                            }
                        } else {
                            isLandscapeImmersive = false
                            withAnimation(.easeOut(duration: 0.16)) {
                                portraitRevealOpacity = 1
                            }
                        }
                    }
                    .task(id: session.instanceID) {
                        isLandscapePanelPresented = false
                        if usesCompactPhoneLandscapePanel {
                            isLandscapePanelCollapsed = true
                            session.scrollPosition.scrollTo(y: 0)
                        }
                        try? await Task.sleep(for: .milliseconds(220))
                        guard !Task.isCancelled else { return }
                        withAnimation(.spring(response: 0.55, dampingFraction: 0.86)) {
                            isLandscapePanelPresented = true
                        }
                    }
                #endif
                #if os(iOS)
                    .modifier(
                        EntryDetailHingeFoldObserver(
                            isPartiallyOpen: $isHingePartiallyOpen,
                            hasHinge: $hasPhysicalHinge
                        )
                    )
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
                    if usesPhonePartiallyOpenFullScreen {
                        GeometryReader { geometry in
                            if usesTabletopPortraitLayout(for: geometry.size) {
                                tabletopPortraitPageContent(proxy, size: geometry.size)
                            } else {
                                landscapePageContent(proxy)
                            }
                        }
                        .transition(.identity)
                    } else if usesFullBleedDetailLayout {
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

        /// A partially folded inner display uses its top physical half for the still and title,
        /// and its bottom half for the normal detail feed.
        private func tabletopPortraitPageContent(
            _ proxy: ScrollViewProxy,
            size: CGSize
        ) -> some View {
            let topHeight = size.height / 2

            return VStack(spacing: 0) {
                ZStack(alignment: .topLeading) {
                    EntryDetailHeroArtwork(
                        image: session.model.heroImage
                            ?? session.entry.backdropImage
                            ?? session.entry.posterImage(.posterFull),
                        accentColor: session.entry.favorite ? .orange : .blue
                    )
                    .frame(width: size.width, height: topHeight)
                    .clipped()

                    // Keeps the system chrome legible without darkening the title block.
                    LinearGradient(
                        colors: [.black.opacity(0.32), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: topHeight * 0.45)
                    .allowsHitTesting(false)

                    VStack(alignment: .leading, spacing: 16) {
                        EntryDetailHeroTextBlock(
                            logoImage: session.model.logoImage,
                            displayTitle: session.model.displayTitle,
                            subtitleText: session.model.subtitleText,
                            metadataLineItems: session.model.metadataLineItems,
                            genreNames: session.model.genreNames,
                            alignment: .leading,
                            tone: .system,
                            showsSupportingTextBackdrop: true,
                            singleLineSupportingText: true
                        )
                        .frame(maxWidth: 340, alignment: .leading)

                        quickActionsRow(isCentered: false)
                    }
                    .padding(.leading, 20)
                    .padding(.top, 20)
                    .padding(.trailing, 20)
                }
                .frame(width: size.width, height: topHeight, alignment: .topLeading)
                .clipped()

                ScrollView(showsIndicators: false) {
                    detailsContent(proxy)
                        .padding(.horizontal, 16)
                        .padding(.top, Self.tabletopHeaderHeight + 16)
                        .padding(.bottom, 40)
                        .frame(maxWidth: 1_000)
                        .frame(maxWidth: .infinity)
                }
                .supportedSwipeActionsContainer()
                .scrollPosition($session.scrollPosition)
                .coordinateSpace(name: scrollCoordinateSpaceName)
                .preferredNavigationBarScrollEdgeEffect()
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    geometry.contentOffset.y + geometry.contentInsets.top
                } action: { _, offset in
                    let isScrolled = offset > 0.5
                    if isTabletopFeedScrolled != isScrolled {
                        isTabletopFeedScrolled = isScrolled
                    }
                }
                .overlay(alignment: .top) {
                    VStack(spacing: 0) {
                        Text(EntryDetailL10n.tabletopDetails)
                            .font(.headline.weight(.bold))
                            .frame(
                                maxWidth: .infinity,
                                minHeight: Self.tabletopHeaderHeight,
                                alignment: .center
                            )
                            .accessibilityAddTraits(.isHeader)
                    }
                    .background(alignment: .top) {
                        EntryDetailProgressiveTopBlur(height: Self.tabletopTopBlurHeight)
                            .opacity(isTabletopFeedScrolled ? 1 : 0)
                            .animation(
                                .easeOut(duration: 0.16),
                                value: isTabletopFeedScrolled
                            )
                    }
                    .allowsHitTesting(false)
                }
            }
            .background(Color.platformSystemGroupedBackground)
            .environment(\.entryDetailReveal, EntryDetailRevealAction(proxy))
        }

        /// A landscape iPhone keeps the still full screen, puts the existing title at the
        /// top-leading edge and actions at the bottom-leading edge, and presents the
        /// portrait-width detail cards as a scrolling column at the trailing edge.
        private func landscapePageContent(_ proxy: ScrollViewProxy) -> some View {
            GeometryReader { geometry in
                let panelStyle = landscapePanelStyle(for: geometry.size)
                let metrics = EntryDetailLandscapeMetrics(
                    size: geometry.size,
                    panelStyle: panelStyle,
                    trailingHalfStart: physicalTrailingHalfStart(
                        for: geometry.size,
                        panelStyle: panelStyle
                    )
                )
                let panelIsPresented = isLandscapePanelPresented
                let isCompactCover = usesCompactPhoneLandscapeLayout(for: geometry.size)
                let compactPhoneSheet =
                    usesCompactPhoneLandscapePanel
                    && metrics.supportsCompactPhoneSheetPresentation
                let panelCollapsedHeight =
                    compactPhoneSheet
                    ? metrics.compactCollapsedHeight
                    : metrics.collapsedHeight
                let panelExpansionDistance = metrics.expansionDistance(
                    compactPhoneSheet: compactPhoneSheet
                )
                let initialExpansionDistance = metrics.initialExpansionDistance(
                    compactPhoneSheet: compactPhoneSheet
                )

                HStack(alignment: .bottom, spacing: 0) {
                    landscapeInfoColumn(size: geometry.size)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(
                            .leading,
                            detailHost == .fullScreen ? 0 : (isCompactCover ? 12 : 16)
                        )
                        .padding(.trailing, isCompactCover ? 6 : 10)
                        .padding(.top, fullScreenInfoTopPadding(for: geometry.size))
                        .padding(.bottom, 36)

                    landscapeDetailsPanel(
                        proxy,
                        metrics: metrics,
                        compactPhoneSheet: compactPhoneSheet,
                        isCollapsed: isLandscapePanelCollapsed,
                        expansionDistance: panelExpansionDistance,
                        initialExpansionDistance: initialExpansionDistance
                    )
                    .frame(
                        width: metrics.panelWidth,
                        height: metrics.expandedHeight,
                        alignment: .bottom
                    )
                    .offset(
                        y: panelIsPresented
                            ? (compactPhoneSheet && isLandscapePanelCollapsed ? -36 : 0)
                            : panelCollapsedHeight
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
                .padding(.leading, detailHost == .fullScreen ? 24 : 0)
                .padding(
                    .trailing,
                    detailHost == .fullScreen && metrics.trailingHalfStart == nil ? 24 : 0
                )
            }
            .background {
                landscapeBackdrop.ignoresSafeArea()
            }
            .onDisappear {
                if usesCompactPhoneLandscapePanel {
                    landscapeExpansionProgress = 0
                    landscapeLatestScrollDistance = 0
                    isLandscapePanelCollapsed = true
                }
            }
            .environment(\.entryDetailReveal, EntryDetailRevealAction(proxy))
        }

        private var landscapeBackdrop: some View {
            let heroImage =
                session.model.heroImage
                ?? session.entry.backdropImage
                ?? session.entry.posterImage(.posterFull)

            return ZStack {
                EntryDetailImmersiveBackdrop(image: heroImage)
                    .id(heroImage)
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
            let placesInfoAtTop = placesFullScreenInfoAtTop(for: size)
            return VStack(alignment: .leading, spacing: 0) {
                if detailHost == .fullScreen && !placesInfoAtTop {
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
                    singleLineSupportingText: placesInfoAtTop,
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
            metrics: EntryDetailLandscapeMetrics,
            compactPhoneSheet: Bool,
            isCollapsed: Bool,
            expansionDistance: CGFloat,
            initialExpansionDistance: CGFloat
        ) -> some View {
            let collapsedHeight =
                compactPhoneSheet
                ? metrics.compactCollapsedHeight
                : metrics.collapsedHeight
            let panelHeight = metrics.panelHeight(
                progress: landscapeExpansionProgress,
                compactPhoneSheet: compactPhoneSheet
            )
            let cornerRadius = compactPhoneSheet && isCollapsed ? panelHeight / 2 : 30

            return ZStack(alignment: .bottom) {
                Color.clear
                    .frame(width: metrics.panelWidth, height: panelHeight)
                    .popupGlassPanel(cornerRadius: cornerRadius)
                    .opacity(compactPhoneSheet && isCollapsed ? 0.78 : 1)

                landscapeDetailsColumn(
                    proxy,
                    metrics: metrics,
                    compactPhoneSheet: compactPhoneSheet,
                    isCollapsed: isCollapsed,
                    expansionDistance: expansionDistance,
                    initialExpansionDistance: initialExpansionDistance
                )
                .frame(
                    width: metrics.panelWidth,
                    height: metrics.expandedHeight,
                    alignment: .bottom
                )
                .opacity(compactPhoneSheet && isCollapsed ? 0 : 1)
                .allowsHitTesting(!compactPhoneSheet || !isCollapsed)
                .mask(alignment: .bottom) {
                    RoundedRectangle(
                        cornerRadius: cornerRadius,
                        style: .continuous
                    )
                    .frame(width: metrics.panelWidth, height: panelHeight)
                }

                if compactPhoneSheet && isCollapsed {
                    Button {
                        withAnimation(.spring(response: 0.48, dampingFraction: 0.86)) {
                            isLandscapePanelCollapsed = false
                            session.scrollPosition.scrollTo(y: initialExpansionDistance)
                        }
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "info.circle")
                                .font(.system(size: 22))
                                .foregroundStyle(.secondary)
                                .frame(width: 24, height: 24)

                            Text(EntryDetailL10n.expandToViewDetails)
                                .font(.headline)
                                .lineLimit(1)

                            Spacer(minLength: 0)

                            Image(systemName: "chevron.up")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 18)
                        .frame(width: metrics.panelWidth, height: collapsedHeight)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(EntryDetailL10n.expandToViewDetails))
                }

                if !compactPhoneSheet || !isCollapsed {
                    Color.clear
                        .frame(width: metrics.panelWidth, height: panelHeight)
                        .overlay(alignment: .top) {
                            landscapePanelGrabber
                        }
                        .allowsHitTesting(false)
                }
            }
            .frame(
                width: metrics.panelWidth,
                height: metrics.expandedHeight,
                alignment: .bottom
            )
        }

        private func landscapeDetailsColumn(
            _ proxy: ScrollViewProxy,
            metrics: EntryDetailLandscapeMetrics,
            compactPhoneSheet: Bool,
            isCollapsed: Bool,
            expansionDistance: CGFloat,
            initialExpansionDistance: CGFloat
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
            .scrollDisabled(compactPhoneSheet && isCollapsed)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, offset in
                let distance = max(offset, 0)
                landscapeLatestScrollDistance = distance
                let progress = expansionDistance > 0 ? distance / expansionDistance : 0
                landscapeExpansionProgress = min(max(progress, 0), 1)
            }
            .onScrollPhaseChange { oldPhase, phase in
                guard compactPhoneSheet,
                    oldPhase.isUserScroll,
                    phase == .idle,
                    !isCollapsed
                else { return }

                let collapseThreshold = max(initialExpansionDistance * 0.2, 24)
                if landscapeLatestScrollDistance <= collapseThreshold {
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.88)) {
                        isLandscapePanelCollapsed = true
                        session.scrollPosition.scrollTo(y: 0)
                    }
                } else if landscapeLatestScrollDistance < initialExpansionDistance {
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.88)) {
                        session.scrollPosition.scrollTo(y: initialExpansionDistance)
                    }
                }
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
