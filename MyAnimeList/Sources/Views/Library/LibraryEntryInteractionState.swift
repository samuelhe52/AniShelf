//
//  LibraryEntryInteractionState.swift
//  MyAnimeList
//
//  Created by Samuel He on 2025/10/13.
//

#if !os(macOS)
    import DataProvider
    import Observation
    import SwiftUI

    struct LibraryEntryDetailHostPolicy: Equatable, Sendable {
        let host: LibraryEntryDetailHost
        let activation: LibraryEntryDetailActivation
        let allowsExpansion: Bool

        /// - Parameters:
        ///   - horizontalSizeClass: The library's width class, which also sets detail activation.
        ///   - adaptsInspectorNatively: Whether size-class changes come from a posture change the
        ///     native inspector adapts to on its own, as on iPhone Duo where the system places a
        ///     vertical bar. Detail then stays in the inspector, which SwiftUI presents as a sheet at
        ///     compact width, instead of migrating to the app's sheet (docs-ai 031). iPad window
        ///     resizing does not reliably re-present a native inspector, so it keeps the migration.
        ///   - isCompactHeightPhone: Phones at compact height already show immersive detail.
        init(
            horizontalSizeClass: PlatformHorizontalSizeClass?, adaptsInspectorNatively: Bool = false,
            isCompactHeightPhone: Bool = false
        ) {
            host = horizontalSizeClass == .regular || adaptsInspectorNatively ? .inspector : .sheet
            activation = horizontalSizeClass == .regular ? .singleTap : .userPreference
            allowsExpansion = horizontalSizeClass == .regular && !isCompactHeightPhone
        }
    }

    struct LibraryEntryDetailEditRequest: Equatable, Sendable {
        let id = UUID()
        let entryIdentity: LibraryEntryIdentity
        var hostPresentationID: UUID?
    }

    /// What the detail host presents: an entry's detail, or a timeline episode's card.
    ///
    /// Both share the host's sheet, inspector column and migration between them. Restoration,
    /// persistence and edit requests concern entries only.
    enum LibraryDetailItem: Hashable, Sendable {
        case entry(LibraryEntryIdentity)
        /// The card of a timeline row, with the entry detail its Open pushed onto it.
        case timelineEpisode(AiringTimelineRow.ID, pushedEntry: LibraryEntryIdentity? = nil)

        /// The entry whose detail session the item shows: the entry, or the one the card pushed.
        var detailEntryIdentity: LibraryEntryIdentity? {
            switch self {
            case .entry(let identity): identity
            case .timelineEpisode(_, let pushedEntry): pushedEntry
            }
        }

        var timelineRowID: AiringTimelineRow.ID? {
            guard case .timelineEpisode(let rowID, _) = self else { return nil }
            return rowID
        }
    }

    struct LibraryEntryDetailPresentation: Identifiable, Equatable, Sendable {
        let id = UUID()
        var item: LibraryDetailItem
        var entryIdentity: LibraryEntryIdentity? { item.detailEntryIdentity }
    }

    struct LibraryEntryDetailHostPresentation: Identifiable, Equatable, Sendable {
        let id = UUID()
        var detailPresentationID: UUID
        var item: LibraryDetailItem
        let host: LibraryEntryDetailHost
        var isHostPresented = true
        var entryIdentity: LibraryEntryIdentity? { item.detailEntryIdentity }
    }

    /// The one sheet the iOS library presents: entry detail or an entry workflow.
    enum LibraryEntrySheetRoute: Identifiable, Equatable, Sendable {
        case detail(LibraryEntryDetailHostPresentation)
        case workflow(LibraryEntryWorkflowPresentation)

        var id: UUID {
            switch self {
            case .detail(let presentation): presentation.id
            case .workflow(let presentation): presentation.id
            }
        }
    }

    /// The iOS library's entry interaction: detail presented as a sheet or an iPad inspector,
    /// the multi-selection mode, and the focused entry.
    ///
    /// The Mac inspector follows the window
    /// selection instead (`MacLibrarySelection`).
    @Observable
    @MainActor
    final class LibraryEntryInteractionState {
        let actions: LibraryEntryActionState
        var focusedEntryID: LibraryEntryIdentity?
        var isMultiSelecting: Bool = false
        var selectedEntryIDs: Set<LibraryEntryIdentity> = [] {
            didSet { LibraryBenchmarkSignposts.selectionDidChange() }
        }
        private(set) var detailEditRequest: LibraryEntryDetailEditRequest?
        private(set) var desiredDetailHost: LibraryEntryDetailHost
        private(set) var detailPresentation: LibraryEntryDetailPresentation?
        private(set) var detailHostPresentation: LibraryEntryDetailHostPresentation?
        private(set) var canExpandDetail: Bool
        private(set) var expandedPresentationID: UUID?
        // A compact sheet must wait for the cover's dismissal animation, not just its binding.
        private(set) var isExpandedCoverOnScreen = false
        private(set) var isInteractivelyResizing = false
        private(set) var isDetailDormantUntilInspector = false
        private(set) var retiringDetailHostPresentationID: UUID?
        private var visibleDetailHostPresentationID: UUID?

        init(initialDetailHost: LibraryEntryDetailHost = .sheet) {
            actions = LibraryEntryActionState()
            desiredDetailHost = initialDetailHost
            canExpandDetail = initialDetailHost == .inspector
            // A newer workflow supersedes a pending edit without retiring the detail.
            actions.willPresentWorkflow = { [weak self] in self?.detailEditRequest = nil }
        }

        var activeSheetRoute: LibraryEntrySheetRoute? {
            if let workflowPresentation = actions.workflowPresentation {
                return .workflow(workflowPresentation)
            }
            if let detailSheetPresentation {
                return .detail(detailSheetPresentation)
            }
            return nil
        }

        var selectedEntryCount: Int {
            selectedEntryIDs.count
        }

        func focus(_ entry: AnimeEntry) {
            focusedEntryID = entry.libraryIdentity
        }

        func sheetRouteDidDismiss(_ route: LibraryEntrySheetRoute) {
            switch route {
            case .detail(let presentation):
                guard actions.workflowPresentation == nil else { return }
                detailHostDidDismiss(presentation)
            case .workflow(let presentation):
                actions.workflowPresentationDidDismiss(presentation)
            }
        }

        func dismissPresentationsForWidgetRoute() {
            dismissDetails()
            if let workflow = actions.workflowPresentation {
                actions.workflowPresentationDidDismiss(workflow)
            }
        }

        func enterMultiSelection() {
            isMultiSelecting = true
        }

        func exitMultiSelection() {
            isMultiSelecting = false
            selectedEntryIDs.removeAll()
        }

        func toggleSelection(for entryID: LibraryEntryIdentity) {
            if selectedEntryIDs.contains(entryID) {
                selectedEntryIDs.remove(entryID)
            } else {
                selectedEntryIDs.insert(entryID)
            }
        }

        func isSelected(_ entryID: LibraryEntryIdentity) -> Bool {
            selectedEntryIDs.contains(entryID)
        }
    }

    extension LibraryEntryInteractionState {
        /// The entry whose detail session the host shows, including one pushed from an episode card.
        var presentedDetailEntryID: LibraryEntryIdentity? {
            detailPresentation?.item.detailEntryIdentity
        }

        /// The library entry a window restores in its inspector.
        ///
        /// Timeline episodes and entries pushed from episode cards are transient.
        var restorableDetailEntryID: LibraryEntryIdentity? {
            guard case .entry(let identity) = detailPresentation?.item else { return nil }
            return identity
        }

        var presentedTimelineRowID: AiringTimelineRow.ID? {
            detailPresentation?.item.timelineRowID
        }

        var detailSheetPresentation: LibraryEntryDetailHostPresentation? {
            guard detailHostPresentation?.host == .sheet,
                detailHostPresentation?.isHostPresented == true
            else { return nil }
            return detailHostPresentation
        }

        var inspectorPresentation: LibraryEntryDetailHostPresentation? {
            guard detailHostPresentation?.host == .inspector,
                detailHostPresentation?.isHostPresented == true
            else { return nil }
            return detailHostPresentation
        }

        var hasPendingDetailHostMigration: Bool {
            detailPresentation != nil
                && (detailHostPresentation?.host != desiredDetailHost
                    || detailHostPresentation?.isHostPresented != true)
        }

        func openDetails(for entry: AnimeEntry) {
            if detailEditRequest?.entryIdentity != entry.libraryIdentity {
                detailEditRequest = nil
            }
            focus(entry)
            present(.entry(entry.libraryIdentity))
        }

        /// Presents a timeline row's episode card in place of whatever the host shows.
        func presentTimelineEpisode(_ rowID: AiringTimelineRow.ID) {
            detailEditRequest = nil
            present(.timelineEpisode(rowID))
        }

        private func present(_ item: LibraryDetailItem) {
            expandedPresentationID = nil
            isDetailDormantUntilInspector = false
            let presentation = LibraryEntryDetailPresentation(item: item)
            detailPresentation = presentation

            // Keep an outgoing native host alive until its disappearance callback.
            if retiringDetailHostPresentationID == nil {
                if detailHostPresentation?.isHostPresented == true {
                    detailHostPresentation?.detailPresentationID = presentation.id
                    detailHostPresentation?.item = item
                } else {
                    detailHostPresentation = LibraryEntryDetailHostPresentation(
                        detailPresentationID: presentation.id,
                        item: item,
                        host: desiredDetailHost
                    )
                }
            }
            retargetDetailEditRequest()
        }

        /// Pushes an entry's detail onto the presented episode card.
        ///
        /// A later host migration rebuilds the card with the entry still pushed.
        func pushTimelineEntry(_ entry: AnimeEntry) {
            guard case .timelineEpisode(let rowID, _) = detailPresentation?.item else { return }
            focus(entry)
            updatePresentedItem(.timelineEpisode(rowID, pushedEntry: entry.libraryIdentity))
        }

        /// Returns from a pushed entry to the episode card.
        ///
        /// A retiring host cannot pop the entry in its replacement.
        func popTimelineEntry(ifHostPresentationID hostPresentationID: UUID) {
            guard isCurrentDetailHostPresentation(hostPresentationID),
                case .timelineEpisode(let rowID, .some) = detailPresentation?.item
            else { return }
            updatePresentedItem(.timelineEpisode(rowID, pushedEntry: nil))
        }

        /// Follows the presented episode to its row in a refreshed schedule.
        ///
        /// A row that is gone closes the card, unless the card pushed an entry: editing that entry,
        /// such as marking it watched, can take the row away, and should not close the page.
        func retargetTimelineEpisode(to rowID: AiringTimelineRow.ID?) {
            guard case .timelineEpisode(let currentRowID, let pushedEntry) = detailPresentation?.item,
                rowID != currentRowID
            else { return }
            if let rowID {
                updatePresentedItem(.timelineEpisode(rowID, pushedEntry: pushedEntry))
            } else if pushedEntry == nil {
                dismissDetails()
            }
        }

        /// Changes the item in place: the same presentation, and the same host, which may be retiring.
        private func updatePresentedItem(_ item: LibraryDetailItem) {
            detailPresentation?.item = item
            if detailHostPresentation?.detailPresentationID == detailPresentation?.id {
                detailHostPresentation?.item = item
            }
        }

        func expandDetail(_ presentationID: UUID) {
            guard let inspector = inspectorPresentation, case .entry = inspector.item,
                inspector.detailPresentationID == presentationID, canExpandDetail
            else { return }
            expandedPresentationID = presentationID
        }

        func collapseDetail() {
            expandedPresentationID = nil
        }

        func expandedCoverDidAppear() {
            isExpandedCoverOnScreen = true
        }

        func expandedCoverDidDismiss(migrationBlocked: Bool) {
            isExpandedCoverOnScreen = false
            reconcileDetailHostIfPossible(migrationBlocked: migrationBlocked)
        }

        func dismissDetails() {
            collapseDetail()
            detailPresentation = nil
            detailHostPresentation = nil
            detailEditRequest = nil
            isDetailDormantUntilInspector = false
            retiringDetailHostPresentationID = nil
            visibleDetailHostPresentationID = nil
        }

        func dismissDetails(ifHostPresentationID hostPresentationID: UUID) {
            guard detailHostPresentation?.id == hostPresentationID,
                retiringDetailHostPresentationID != hostPresentationID
            else { return }
            dismissDetails()
        }

        func requestDetailHost(
            _ host: LibraryEntryDetailHost,
            allowsExpansion: Bool = true,
            migrationBlocked: Bool,
            rootPresentationActive: Bool = false
        ) {
            desiredDetailHost = host
            // A folded Duo keeps the same native inspector as its compact sheet.
            canExpandDetail = host == .inspector && allowsExpansion

            if rootPresentationActive, expandedPresentationID == nil,
                host == .sheet,
                detailPresentation != nil,
                detailHostPresentation?.host == .inspector
            {
                isDetailDormantUntilInspector = true
                if visibleDetailHostPresentationID == detailHostPresentation?.id {
                    retiringDetailHostPresentationID = detailHostPresentation?.id
                }
                detailHostPresentation?.isHostPresented = false
                retargetDetailEditRequest()
                return
            }

            if isDetailDormantUntilInspector {
                guard host == .inspector else { return }
                isDetailDormantUntilInspector = false
            }

            reconcileDetailHostIfPossible(migrationBlocked: migrationBlocked)
        }

        func interactiveResizeDidChange(
            _ isResizing: Bool,
            migrationBlocked: Bool
        ) {
            isInteractivelyResizing = isResizing
            if !isResizing {
                reconcileDetailHostIfPossible(migrationBlocked: migrationBlocked)
            }
        }

        func reconcileDetailHostIfPossible(migrationBlocked: Bool) {
            // Let a nested sheet or prompt finish before removing its presenter.
            guard !migrationBlocked, !isDetailDormantUntilInspector else { return }
            if !canExpandDetail, expandedPresentationID != nil {
                // On the cover the column is gone. Let the native sheet animate
                // instead of trying to zoom back to a source outside the window.
                withTransaction(\.disablesAnimations, desiredDetailHost == .inspector) {
                    collapseDetail()
                }
            }
            guard !isInteractivelyResizing, !isExpandedCoverOnScreen else { return }
            reconcileDetailHostPresentation()
        }

        func detailHostDidDismiss(_ presentation: LibraryEntryDetailHostPresentation) {
            guard detailHostPresentation?.id == presentation.id else { return }
            if isInteractivelyResizing
                || isDetailDormantUntilInspector
                || hasPendingDetailHostMigration
            {
                detailHostPresentation?.isHostPresented = false
            } else {
                dismissDetails()
            }
        }

        func isCurrentDetailHostPresentation(_ presentationID: UUID) -> Bool {
            detailHostPresentation?.id == presentationID && retiringDetailHostPresentationID != presentationID
        }

        func detailHostDidAppear(_ presentation: LibraryEntryDetailHostPresentation) {
            guard detailHostPresentation?.id == presentation.id else { return }
            visibleDetailHostPresentationID = presentation.id
        }

        func detailHostDidDisappear(
            _ presentation: LibraryEntryDetailHostPresentation,
            migrationBlocked: Bool
        ) {
            if visibleDetailHostPresentationID == presentation.id {
                visibleDetailHostPresentationID = nil
            }
            guard retiringDetailHostPresentationID == presentation.id else { return }
            retiringDetailHostPresentationID = nil
            reconcileDetailHostIfPossible(migrationBlocked: migrationBlocked)
        }

        /// A native disappearance callback may be lost when SwiftUI replaces its host hierarchy.
        ///
        /// Only recover the retirement that timed out; late callbacks cannot affect a newer host.
        func recoverDetailHostRetirement(_ presentationID: UUID, migrationBlocked: Bool) {
            guard retiringDetailHostPresentationID == presentationID,
                let presentation = detailHostPresentation,
                presentation.id == presentationID
            else { return }
            detailHostDidDisappear(presentation, migrationBlocked: migrationBlocked)
        }

        private func reconcileDetailHostPresentation() {
            guard let detailPresentation else {
                detailHostPresentation = nil
                return
            }

            guard retiringDetailHostPresentationID == nil else { return }
            if let presentation = detailHostPresentation,
                presentation.host != desiredDetailHost,
                visibleDetailHostPresentationID == presentation.id
            {
                retiringDetailHostPresentationID = presentation.id
                detailHostPresentation?.isHostPresented = false
                retargetDetailEditRequest()
                return
            }

            if detailHostPresentation?.detailPresentationID == detailPresentation.id,
                detailHostPresentation?.host == desiredDetailHost,
                detailHostPresentation?.isHostPresented == true
            {
                return
            }

            detailHostPresentation = LibraryEntryDetailHostPresentation(
                detailPresentationID: detailPresentation.id,
                item: detailPresentation.item,
                host: desiredDetailHost
            )
            retargetDetailEditRequest()
        }

        private func retargetDetailEditRequest() {
            guard detailEditRequest?.entryIdentity == restorableDetailEntryID else { return }
            detailEditRequest?.hostPresentationID =
                retiringDetailHostPresentationID == nil ? detailHostPresentation?.id : nil
        }

        func setEditingEntry(_ entry: AnimeEntry) {
            openDetails(for: entry)
            detailEditRequest = LibraryEntryDetailEditRequest(
                entryIdentity: entry.libraryIdentity,
                hostPresentationID: retiringDetailHostPresentationID == nil ? detailHostPresentation?.id : nil
            )
        }

        func consumeDetailEditRequest(_ requestID: UUID, fromHostPresentationID: UUID) {
            guard detailEditRequest?.id == requestID,
                detailEditRequest?.hostPresentationID == fromHostPresentationID,
                detailHostPresentation?.id == fromHostPresentationID
            else { return }
            detailEditRequest = nil
        }
    }
#endif
