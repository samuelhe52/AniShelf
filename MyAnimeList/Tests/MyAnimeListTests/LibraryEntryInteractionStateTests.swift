//
//  LibraryEntryInteractionStateTests.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/7/14.
//

import DataProvider
import SwiftUI
import Testing

@testable import MyAnimeList

struct LibraryEntryInteractionStateTests {
    @Test func repeatedLibraryScrollRequestsRemainDistinct() {
        let identity = LibraryEntryIdentity(entryType: .movie, tmdbID: 42)
        let first = LibraryScrollRequest(entryID: identity)
        let second = LibraryScrollRequest(entryID: identity)

        #expect(first.entryID == second.entryID)
        #expect(first != second)
    }

    #if !os(macOS)
        // iOS detail presentation and host migration; the Mac uses `MacLibrarySelection`.
        @Test @MainActor func focusAndPresentationStayIndependent() {
            let state = LibraryEntryInteractionState()
            let entry = AnimeEntry.template(id: 42)

            state.focus(entry)

            #expect(state.focusedEntryID == entry.libraryIdentity)
            #expect(state.presentedDetailEntryID == nil)

            state.openDetails(for: entry)

            #expect(state.focusedEntryID == entry.libraryIdentity)
            #expect(state.presentedDetailEntryID == entry.libraryIdentity)

            state.dismissDetails()

            #expect(state.focusedEntryID == entry.libraryIdentity)
            #expect(state.presentedDetailEntryID == nil)
        }

        @Test @MainActor func widgetRouteClearsTheWorkflowAndUnderlyingDetails() throws {
            let state = LibraryEntryInteractionState()
            let entry = AnimeEntry.template(id: 42)
            state.openDetails(for: entry)
            state.actions.presentWorkflow(.sharing(entry.libraryIdentity))
            guard case .workflow(let oldPresentation) = try #require(state.activeSheetRoute) else {
                Issue.record("Expected a workflow on top of the detail presentation.")
                return
            }

            state.dismissPresentationsForWidgetRoute()
            #expect(state.activeSheetRoute == nil)
            #expect(state.detailPresentation == nil)

            state.actions.presentWorkflow(.sharing(entry.libraryIdentity))
            state.sheetRouteDidDismiss(.workflow(oldPresentation))
            #expect(state.activeSheetRoute != nil)
        }

        // Selection must never invalidate the store's display cache; see docs-ai 023.
        @Test @MainActor func selectionTogglesReuseTheCachedDisplayList() throws {
            let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
            let scope = LibraryBrowseScope(store: store)
            let first = makeLibraryEntry(name: "First", tmdbID: 401, daySaved: 1)
            let second = makeLibraryEntry(name: "Second", tmdbID: 402, daySaved: 2)
            try store.repository.newEntry(first)
            try store.repository.newEntry(second)
            try store.refreshLibrary()
            let state = LibraryEntryInteractionState()

            _ = scope.displayItems
            let computeCount = scope.displayComputeCount

            state.enterMultiSelection()
            state.toggleSelection(for: first.libraryIdentity)
            state.toggleSelection(for: second.libraryIdentity)
            state.toggleSelection(for: first.libraryIdentity)
            _ = state.selectedEntryIDs.compactMap(scope.displayedEntry(for:))
            _ = scope.displayItems
            state.exitMultiSelection()
            _ = scope.displayIDs

            #expect(scope.displayComputeCount == computeCount)

            scope.sortReversed.toggle()
            _ = scope.displayItems
            _ = scope.displayItems
            #expect(scope.displayComputeCount == computeCount + 1)
        }

        @Test @MainActor func replacingAnInspectorDetailKeepsTheInspectorHostPresented() throws {
            let state = LibraryEntryInteractionState(initialDetailHost: .inspector)
            let first = AnimeEntry.template(id: 42)
            let second = AnimeEntry.template(id: 43)

            state.openDetails(for: first)
            let firstDetailPresentation = try #require(state.detailPresentation)
            let inspectorPresentation = try #require(state.inspectorPresentation)

            state.openDetails(for: second)

            #expect(state.focusedEntryID == second.libraryIdentity)
            #expect(state.presentedDetailEntryID == second.libraryIdentity)
            #expect(state.detailPresentation?.id != firstDetailPresentation.id)
            #expect(state.inspectorPresentation?.id == inspectorPresentation.id)
            #expect(state.inspectorPresentation?.entryIdentity == second.libraryIdentity)
            #expect(
                state.inspectorPresentation?.detailPresentationID
                    == state.detailPresentation?.id
            )
        }

        @Test @MainActor func expansionBelongsOnlyToTheCurrentInspectorEntry() throws {
            let state = LibraryEntryInteractionState(initialDetailHost: .inspector)
            let entry = AnimeEntry.template(id: 42)
            state.openDetails(for: entry)
            let inspector = try #require(state.inspectorPresentation)
            state.expandDetail(inspector.detailPresentationID)
            #expect(state.expandedPresentationID == inspector.detailPresentationID)
            state.collapseDetail()
            #expect(state.expandedPresentationID == nil)
            #expect(state.inspectorPresentation == inspector)

            state.expandDetail(inspector.detailPresentationID)
            state.presentTimelineEpisode(Self.firstRow)
            #expect(state.expandedPresentationID == nil)
            let episode = try #require(state.detailPresentation)
            state.expandDetail(episode.id)
            #expect(state.expandedPresentationID == nil)
            state.pushTimelineEntry(entry)
            state.expandDetail(episode.id)
            #expect(state.expandedPresentationID == nil)

            state.openDetails(for: entry)
            state.expandDetail(inspector.detailPresentationID)
            #expect(state.expandedPresentationID == nil)
            let current = try #require(state.detailPresentation)
            state.expandDetail(current.id)
            state.dismissDetails()
            #expect(state.expandedPresentationID == nil)
        }

        @Test @MainActor func compactMigrationWaitsForExpandedCoverAndDoesNotReexpand() throws {
            let state = LibraryEntryInteractionState(initialDetailHost: .inspector)
            state.openDetails(for: AnimeEntry.template(id: 42))
            let inspector = try #require(state.inspectorPresentation)
            state.detailHostDidAppear(inspector)
            state.expandDetail(inspector.detailPresentationID)
            state.expandedCoverDidAppear()
            // A library search behind the cover must not send the expanded entry dormant.
            state.requestDetailHost(.sheet, migrationBlocked: true, rootPresentationActive: true)
            #expect(state.expandedPresentationID == inspector.detailPresentationID)
            state.reconcileDetailHostIfPossible(migrationBlocked: false)
            #expect(state.expandedPresentationID == nil)
            #expect(state.inspectorPresentation == inspector)
            state.expandedCoverDidDismiss(migrationBlocked: false)
            #expect(state.retiringDetailHostPresentationID == inspector.id)
            state.detailHostDidDisappear(inspector, migrationBlocked: false)
            #expect(state.detailSheetPresentation?.detailPresentationID == inspector.detailPresentationID)
            state.expandDetail(inspector.detailPresentationID)
            #expect(state.expandedPresentationID == nil)
            state.requestDetailHost(.inspector, migrationBlocked: false)
            #expect(state.inspectorPresentation?.entryIdentity == inspector.entryIdentity)
            #expect(state.expandedPresentationID == nil)
        }

        @Test func detailHostPolicyUsesOnlyHorizontalSizeClass() {
            let regularPolicy = LibraryEntryDetailHostPolicy(horizontalSizeClass: .regular)
            let compactPolicy = LibraryEntryDetailHostPolicy(horizontalSizeClass: .compact)
            let unspecifiedPolicy = LibraryEntryDetailHostPolicy(horizontalSizeClass: nil)

            #expect(regularPolicy.host == .inspector)
            #expect(regularPolicy.activation == .singleTap)
            #expect(regularPolicy.allowsExpansion)
            let phone = LibraryEntryDetailHostPolicy(horizontalSizeClass: .regular, isCompactHeightPhone: true)
            #expect(!phone.allowsExpansion)
            #expect(compactPolicy.host == .sheet)
            #expect(compactPolicy.activation == .userPreference)
            #expect(unspecifiedPolicy.host == .sheet)
            #expect(unspecifiedPolicy.activation == .userPreference)
        }

        @Test func nativeInspectorAdaptationKeepsTheInspectorWithCompactActivation() {
            let compactPolicy = LibraryEntryDetailHostPolicy(
                horizontalSizeClass: .compact,
                adaptsInspectorNatively: true
            )

            #expect(compactPolicy.host == .inspector)
            #expect(compactPolicy.activation == .userPreference)
            #expect(!compactPolicy.allowsExpansion)
        }

        @Test @MainActor func foldingCollapsesExpansionWithoutRetiringTheNativeInspector() throws {
            let state = LibraryEntryInteractionState(initialDetailHost: .inspector)
            state.openDetails(for: AnimeEntry.template(id: 42))
            let inspector = try #require(state.inspectorPresentation)
            state.detailHostDidAppear(inspector)
            state.expandDetail(inspector.detailPresentationID)
            state.expandedCoverDidAppear()

            // The host is unchanged even when a prompt delays the collapse.
            state.requestDetailHost(.inspector, allowsExpansion: false, migrationBlocked: true)
            #expect(state.expandedPresentationID == inspector.detailPresentationID)
            state.reconcileDetailHostIfPossible(migrationBlocked: false)
            #expect(state.expandedPresentationID == nil)
            state.expandedCoverDidDismiss(migrationBlocked: false)
            state.expandDetail(inspector.detailPresentationID)
            #expect(state.expandedPresentationID == nil)
            #expect(state.inspectorPresentation == inspector)
            #expect(state.retiringDetailHostPresentationID == nil)

            state.requestDetailHost(.inspector, migrationBlocked: false)
            #expect(state.inspectorPresentation == inspector)
            #expect(state.expandedPresentationID == nil)
            state.expandDetail(inspector.detailPresentationID)
            #expect(state.expandedPresentationID == inspector.detailPresentationID)
        }

        @Test(arguments: [LibraryEntryDetailHost.inspector, .sheet])
        @MainActor func visibleHostMigrationWaitsForNativeDisappearance(initialHost: LibraryEntryDetailHost) throws {
            let state = LibraryEntryInteractionState(initialDetailHost: initialHost)
            let entry = AnimeEntry.template(id: 42)
            state.setEditingEntry(entry)
            let original = try #require(state.detailHostPresentation)
            let editRequest = try #require(state.detailEditRequest)
            state.detailHostDidAppear(original)
            let destination: LibraryEntryDetailHost = initialHost == .inspector ? .sheet : .inspector

            state.requestDetailHost(destination, migrationBlocked: false)

            #expect(state.retiringDetailHostPresentationID == original.id)
            #expect(state.detailHostPresentation?.id == original.id)
            #expect(state.detailHostPresentation?.isHostPresented == false)
            #expect(state.detailSheetPresentation == nil)
            #expect(state.inspectorPresentation == nil)
            #expect(state.presentedDetailEntryID == entry.libraryIdentity)
            #expect(!state.isCurrentDetailHostPresentation(original.id))
            state.consumeDetailEditRequest(editRequest.id, fromHostPresentationID: original.id)
            #expect(state.detailEditRequest?.id == editRequest.id)
            #expect(state.detailEditRequest?.hostPresentationID == nil)
            state.dismissDetails(ifHostPresentationID: original.id)
            #expect(state.presentedDetailEntryID == entry.libraryIdentity)

            state.detailHostDidDisappear(original, migrationBlocked: false)
            let replacement = try #require(state.detailHostPresentation)
            #expect(replacement.host == destination)
            #expect(replacement.id != original.id)
            #expect(replacement.isHostPresented)
            #expect(state.detailEditRequest?.hostPresentationID == replacement.id)
            state.detailHostDidAppear(replacement)
            state.detailHostDidDisappear(original, migrationBlocked: false)
            #expect(state.detailHostPresentation == replacement)
        }

        @Test @MainActor func retirementUsesTheLatestDestinationAndEntry() throws {
            let state = LibraryEntryInteractionState(initialDetailHost: .inspector)
            let first = AnimeEntry.template(id: 42)
            let second = AnimeEntry.template(id: 43)
            state.openDetails(for: first)
            let original = try #require(state.detailHostPresentation)
            state.detailHostDidAppear(original)
            state.requestDetailHost(.sheet, migrationBlocked: false)
            state.setEditingEntry(second)
            state.requestDetailHost(.inspector, migrationBlocked: false)

            #expect(state.retiringDetailHostPresentationID == original.id)
            #expect(state.detailEditRequest?.hostPresentationID == nil)
            state.detailHostDidDisappear(original, migrationBlocked: false)
            let replacement = try #require(state.inspectorPresentation)
            #expect(replacement.entryIdentity == second.libraryIdentity)
            #expect(replacement.id != original.id)
            #expect(state.detailEditRequest?.hostPresentationID == replacement.id)
        }

        @Test(arguments: [LibraryEntryDetailHost.inspector, .sheet])
        @MainActor func lostDisappearanceCanRecoverAndOpenDetail(initialHost: LibraryEntryDetailHost) throws {
            let state = LibraryEntryInteractionState(initialDetailHost: initialHost)
            let first = AnimeEntry.template(id: 42)
            let second = AnimeEntry.template(id: 43)
            state.openDetails(for: first)
            let original = try #require(state.detailHostPresentation)
            state.detailHostDidAppear(original)
            let destination: LibraryEntryDetailHost = initialHost == .inspector ? .sheet : .inspector
            state.requestDetailHost(destination, migrationBlocked: false)
            state.setEditingEntry(second)

            // Simulate the watchdog firing without any native disappearance callback.
            state.recoverDetailHostRetirement(original.id, migrationBlocked: false)

            let replacement = try #require(state.detailHostPresentation)
            #expect(state.retiringDetailHostPresentationID == nil)
            #expect(replacement.host == destination)
            #expect(replacement.entryIdentity == second.libraryIdentity)
            #expect(replacement.isHostPresented)
            #expect(state.detailEditRequest?.hostPresentationID == replacement.id)
            state.detailHostDidAppear(replacement)
            state.requestDetailHost(initialHost, migrationBlocked: false)

            // A stale timer or callback must not finish a subsequent retirement.
            state.recoverDetailHostRetirement(original.id, migrationBlocked: false)
            state.detailHostDidDisappear(original, migrationBlocked: false)
            #expect(state.retiringDetailHostPresentationID == replacement.id)
            state.detailHostDidDisappear(replacement, migrationBlocked: false)
            state.dismissDetails()
            state.openDetails(for: first)
            #expect(state.detailHostPresentation?.isHostPresented == true)
            #expect(state.presentedDetailEntryID == first.libraryIdentity)
        }

        @Test @MainActor func retirementRecoveryRespectsMigrationBlock() throws {
            let state = LibraryEntryInteractionState(initialDetailHost: .inspector)
            let entry = AnimeEntry.template(id: 42)
            state.openDetails(for: entry)
            let original = try #require(state.inspectorPresentation)
            state.detailHostDidAppear(original)
            state.requestDetailHost(.sheet, migrationBlocked: false)

            state.recoverDetailHostRetirement(original.id, migrationBlocked: true)

            #expect(state.detailSheetPresentation == nil)
            #expect(state.retiringDetailHostPresentationID == nil)
            state.reconcileDetailHostIfPossible(migrationBlocked: false)
            #expect(state.detailSheetPresentation?.entryIdentity == entry.libraryIdentity)
        }

        @Test @MainActor func editingPresentsDetailAndRequestsTheEditingSection() throws {
            let state = LibraryEntryInteractionState()
            let entry = AnimeEntry.template(id: 42)

            state.setEditingEntry(entry)

            let request = try #require(state.detailEditRequest)
            #expect(state.focusedEntryID == entry.libraryIdentity)
            #expect(state.presentedDetailEntryID == entry.libraryIdentity)
            #expect(request.entryIdentity == entry.libraryIdentity)
            #expect(state.actions.workflowPresentation == nil)

            let hostPresentation = try #require(state.detailHostPresentation)
            #expect(request.hostPresentationID == hostPresentation.id)

            state.consumeDetailEditRequest(
                request.id,
                fromHostPresentationID: hostPresentation.id
            )

            #expect(state.detailEditRequest == nil)
            #expect(state.presentedDetailEntryID == entry.libraryIdentity)
        }

        // Timeline episode cards share the detail host (docs-ai 052/006).
        private static let firstRow = AiringTimelineRow.ID(seriesID: 7, seasonNumber: 1, episodeNumber: 3)
        private static let secondRow = AiringTimelineRow.ID(seriesID: 7, seasonNumber: 1, episodeNumber: 4)

        @Test(arguments: [LibraryEntryDetailHost.inspector, .sheet])
        @MainActor func timelineEpisodeMigratesWithItsPushedEntry(initialHost: LibraryEntryDetailHost) throws {
            let state = LibraryEntryInteractionState(initialDetailHost: initialHost)
            let entry = AnimeEntry.template(id: 42)
            state.presentTimelineEpisode(Self.firstRow)
            state.pushTimelineEntry(entry)
            let original = try #require(state.detailHostPresentation)
            state.detailHostDidAppear(original)
            let destination: LibraryEntryDetailHost = initialHost == .inspector ? .sheet : .inspector

            state.requestDetailHost(destination, migrationBlocked: false)
            #expect(state.retiringDetailHostPresentationID == original.id)
            // The retiring host cannot pop the entry from the one that replaces it.
            state.popTimelineEntry(ifHostPresentationID: original.id)
            state.detailHostDidDisappear(original, migrationBlocked: false)

            let replacement = try #require(state.detailHostPresentation)
            #expect(replacement.host == destination)
            #expect(replacement.id != original.id)
            #expect(replacement.item == .timelineEpisode(Self.firstRow, pushedEntry: entry.libraryIdentity))
            #expect(state.presentedDetailEntryID == entry.libraryIdentity)
            #expect(state.presentedTimelineRowID == Self.firstRow)
            // Neither the episode nor its pushed entry is restored.
            #expect(state.restorableDetailEntryID == nil)
        }

        @Test @MainActor func pushingAndPoppingAnEntryKeepsTheEpisodeHost() throws {
            let state = LibraryEntryInteractionState(initialDetailHost: .inspector)
            let entry = AnimeEntry.template(id: 42)
            state.pushTimelineEntry(entry)
            #expect(state.detailPresentation == nil)

            state.presentTimelineEpisode(Self.firstRow)
            let host = try #require(state.inspectorPresentation)
            let presentation = try #require(state.detailPresentation)
            #expect(state.presentedDetailEntryID == nil)

            state.pushTimelineEntry(entry)
            #expect(state.presentedDetailEntryID == entry.libraryIdentity)
            #expect(state.inspectorPresentation?.id == host.id)
            #expect(state.detailPresentation?.id == presentation.id)
            #expect(state.inspectorPresentation?.item == state.detailPresentation?.item)

            state.popTimelineEntry(ifHostPresentationID: UUID())
            #expect(state.presentedDetailEntryID == entry.libraryIdentity)
            state.popTimelineEntry(ifHostPresentationID: host.id)
            #expect(state.presentedDetailEntryID == nil)
            #expect(state.inspectorPresentation?.id == host.id)
            #expect(state.inspectorPresentation?.item == .timelineEpisode(Self.firstRow))

            // Another row shows its own card, not the previous card's pushed entry.
            state.pushTimelineEntry(entry)
            state.presentTimelineEpisode(Self.secondRow)
            #expect(state.inspectorPresentation?.item == .timelineEpisode(Self.secondRow))
        }

        @Test @MainActor func entriesAndEpisodesReplaceEachOtherInTheSameHost() throws {
            let state = LibraryEntryInteractionState(initialDetailHost: .inspector)
            let entry = AnimeEntry.template(id: 42)
            state.setEditingEntry(entry)
            let host = try #require(state.inspectorPresentation)
            #expect(state.restorableDetailEntryID == entry.libraryIdentity)

            state.presentTimelineEpisode(Self.firstRow)
            #expect(state.inspectorPresentation?.id == host.id)
            #expect(state.detailEditRequest == nil)
            #expect(state.restorableDetailEntryID == nil)

            state.openDetails(for: entry)
            #expect(state.inspectorPresentation?.id == host.id)
            #expect(state.inspectorPresentation?.item == .entry(entry.libraryIdentity))
            #expect(state.presentedTimelineRowID == nil)
        }

        @Test @MainActor func scheduleRefreshFollowsTheRowAndKeepsAPushedEntry() {
            let state = LibraryEntryInteractionState(initialDetailHost: .inspector)
            let entry = AnimeEntry.template(id: 42)
            state.presentTimelineEpisode(Self.firstRow)
            state.pushTimelineEntry(entry)

            state.retargetTimelineEpisode(to: Self.secondRow)
            #expect(
                state.detailPresentation?.item == .timelineEpisode(Self.secondRow, pushedEntry: entry.libraryIdentity))
            #expect(state.inspectorPresentation?.item == state.detailPresentation?.item)

            // Editing the pushed entry can take its row off the timeline.
            state.retargetTimelineEpisode(to: nil)
            #expect(state.presentedDetailEntryID == entry.libraryIdentity)

            let host = state.inspectorPresentation?.id ?? UUID()
            state.popTimelineEntry(ifHostPresentationID: host)
            state.retargetTimelineEpisode(to: nil)
            #expect(state.detailPresentation == nil)
            #expect(state.detailHostPresentation == nil)

            // An entry item ignores timeline refreshes.
            state.openDetails(for: entry)
            state.retargetTimelineEpisode(to: nil)
            #expect(state.presentedDetailEntryID == entry.libraryIdentity)
        }
    #endif

    // Entry edits from the inspector must reach the cached row snapshots; see docs-ai 023.
    @Test @MainActor func rewatchCountEditRefreshesTheCachedSnapshot() throws {
        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
        let scope = LibraryBrowseScope(store: store)
        let entry = makeLibraryEntry(name: "Rewatched", tmdbID: 403, daySaved: 1)
        try store.repository.newEntry(entry)
        try store.refreshLibrary()

        #expect(scope.displayItems.first?.snapshot.rewatchCount == 0)
        _ = entry.updateRewatchCount(2)
        #expect(scope.displayItems.first?.snapshot.rewatchCount == 2)
    }

    #if !os(macOS)
        @Test @MainActor func multiSelectionDoesNotReplaceFocusedEntry() {
            let state = LibraryEntryInteractionState()
            let entry = AnimeEntry.template(id: 42)
            state.focus(entry)

            state.enterMultiSelection()
            let firstSelection = LibraryEntryIdentity(entryType: .movie, tmdbID: 7)
            let secondSelection = LibraryEntryIdentity(entryType: .series, tmdbID: 9)
            state.toggleSelection(for: firstSelection)
            state.toggleSelection(for: secondSelection)

            #expect(state.focusedEntryID == entry.libraryIdentity)
            #expect(state.selectedEntryIDs == [firstSelection, secondSelection])
        }

        @Test @MainActor func multiSelectionDistinguishesEntryTypesWithTheSameTMDbID() {
            let state = LibraryEntryInteractionState()
            let movie = AnimeEntry(name: "Movie", type: .movie, tmdbID: 42)
            let series = AnimeEntry(name: "Series", type: .series, tmdbID: 42)

            state.enterMultiSelection()
            state.toggleSelection(for: movie.libraryIdentity)
            state.toggleSelection(for: series.libraryIdentity)

            #expect(state.selectedEntryIDs.count == 2)
            #expect(state.isSelected(movie.libraryIdentity))
            #expect(state.isSelected(series.libraryIdentity))
            #expect(LibraryEntrySnapshot(entry: movie).id != LibraryEntrySnapshot(entry: series).id)
        }
    #endif

    @Test @MainActor func workflowPresentationsUseTypeQualifiedIdentity() throws {
        let state = LibraryEntryActionState()
        let movie = AnimeEntry(name: "Movie", type: .movie, tmdbID: 42)
        let series = AnimeEntry(name: "Series", type: .series, tmdbID: 42)

        state.presentWorkflow(.sharing(movie.libraryIdentity))
        #expect(state.workflowPresentation?.workflow == .sharing(movie.libraryIdentity))

        state.presentWorkflow(.sharing(series.libraryIdentity))

        let presentation = try #require(state.workflowPresentation)
        #expect(presentation.workflow == .sharing(series.libraryIdentity))
        #expect(movie.libraryIdentity != series.libraryIdentity)
    }

    #if !os(macOS)
        @Test @MainActor func newerWorkflowSupersedesPendingEditWithoutRetiringDetail() {
            let state = LibraryEntryInteractionState()
            let entry = AnimeEntry.template(id: 42)
            state.setEditingEntry(entry)
            let detailPresentationID = state.detailPresentation?.id

            state.actions.presentWorkflow(.sharing(entry.libraryIdentity))

            #expect(state.detailEditRequest == nil)
            #expect(state.detailPresentation?.id == detailPresentationID)
            #expect(state.actions.workflowPresentation?.workflow == .sharing(entry.libraryIdentity))
        }
    #endif

    @Test @MainActor func pasteConfirmationResolvesTheCurrentModelByIdentity() throws {
        let state = LibraryEntryActionState()
        let original = AnimeEntry.template(id: 42)
        original.notes = "Original model"
        let replacement = AnimeEntry.template(id: 42)
        replacement.notes = "Replacement model"
        let source = AnimeEntry.template(id: 99)
        source.notes = "Pasted note"

        state.preparePaste(source.userInfo, for: original)
        let request = try #require(state.pendingPasteRequest)
        state.confirmPaste(requestID: request.id) { identity in
            identity == replacement.libraryIdentity ? replacement : nil
        }

        #expect(original.notes == "Original model")
        #expect(replacement.notes == "Pasted note")
        #expect(state.pendingPasteRequest == nil)
    }

    @Test @MainActor func pasteKeepsTargetEpisodeStateWhileCopiedTextCarriesIt() {
        let state = LibraryEntryActionState()
        let target = AnimeEntry(name: "Target", type: .series, tmdbID: 1)
        let targetAnchor = EpisodeNoteAnchor(seasonNumber: 1, episodeNumber: 1)
        target.updateEpisodeNote(at: targetAnchor, text: "Target episode")
        target.setEpisodeBookmarked(true, at: targetAnchor)
        let source = AnimeEntry(name: "Source", type: .series, tmdbID: 2)
        let sourceAnchor = EpisodeNoteAnchor(seasonNumber: 1, episodeNumber: 2)
        source.notes = "Pasted note"
        source.updateEpisodeNote(at: sourceAnchor, text: "Source episode")
        source.setEpisodeBookmarked(true, at: sourceAnchor)

        #expect(source.userInfo.description.contains("S1 E2: Source episode"))
        #expect(source.userInfo.description.contains("Bookmarked Episodes: S1 E2"))
        state.preparePaste(source.userInfo, for: target)

        #expect(state.pendingPasteRequest == nil)
        #expect(target.notes == "Pasted note")
        #expect(target.episodeNotes.map(\.text) == ["Target episode"])
        #expect(target.episodeBookmarks.map(\.anchor) == [targetAnchor])
    }

    @Test @MainActor func stalePasteCallbacksCannotAffectANewerRequest() throws {
        let state = LibraryEntryActionState()
        let first = AnimeEntry.template(id: 41)
        first.notes = "First original"
        let second = AnimeEntry.template(id: 42)
        second.notes = "Second original"
        let firstSource = AnimeEntry.template(id: 91)
        firstSource.notes = "First pasted"
        let secondSource = AnimeEntry.template(id: 92)
        secondSource.notes = "Second pasted"

        state.preparePaste(firstSource.userInfo, for: first)
        let firstRequest = try #require(state.pendingPasteRequest)
        state.preparePaste(secondSource.userInfo, for: second)
        let secondRequest = try #require(state.pendingPasteRequest)
        var staleConfirmationResolved = false

        state.confirmPaste(requestID: firstRequest.id) { _ in
            staleConfirmationResolved = true
            return second
        }
        state.clearPasteRequest(requestID: firstRequest.id)

        #expect(!staleConfirmationResolved)
        #expect(state.pendingPasteRequest?.id == secondRequest.id)
        #expect(second.notes == "Second original")

        state.confirmPaste(requestID: secondRequest.id) { _ in second }

        #expect(second.notes == "Second pasted")
        #expect(state.pendingPasteRequest == nil)
    }

    #if !os(macOS)
        @Test @MainActor func interactiveResizeDefersMigrationUntilResizeEnds() throws {
            let state = LibraryEntryInteractionState(initialDetailHost: .inspector)
            let entry = AnimeEntry.template(id: 42)
            state.openDetails(for: entry)
            let canonicalPresentation = try #require(state.detailPresentation)
            let inspectorPresentation = try #require(state.inspectorPresentation)

            state.interactiveResizeDidChange(true, migrationBlocked: false)
            state.requestDetailHost(
                .sheet,
                migrationBlocked: false
            )

            #expect(state.isInteractivelyResizing)
            #expect(state.desiredDetailHost == .sheet)
            #expect(state.detailHostPresentation?.id == inspectorPresentation.id)
            #expect(state.inspectorPresentation?.id == inspectorPresentation.id)
            #expect(state.hasPendingDetailHostMigration)
            #expect(state.focusedEntryID == entry.libraryIdentity)
            #expect(state.presentedDetailEntryID == entry.libraryIdentity)
            #expect(state.detailPresentation?.id == canonicalPresentation.id)

            state.interactiveResizeDidChange(false, migrationBlocked: false)

            let sheetPresentation = try #require(state.detailSheetPresentation)
            #expect(!state.isInteractivelyResizing)
            #expect(sheetPresentation.id != inspectorPresentation.id)
            #expect(sheetPresentation.detailPresentationID == canonicalPresentation.id)
            #expect(!state.hasPendingDetailHostMigration)
            #expect(state.presentedDetailEntryID == entry.libraryIdentity)
            #expect(state.detailPresentation?.id == canonicalPresentation.id)
        }

        @Test @MainActor func blockedMigrationWaitsUntilNestedPresentationEnds() throws {
            let state = LibraryEntryInteractionState(initialDetailHost: .inspector)
            let entry = AnimeEntry.template(id: 42)
            state.openDetails(for: entry)
            let canonicalPresentation = try #require(state.detailPresentation)
            let inspectorPresentation = try #require(state.inspectorPresentation)

            state.requestDetailHost(
                .sheet,
                migrationBlocked: true
            )

            #expect(state.desiredDetailHost == .sheet)
            #expect(state.inspectorPresentation?.id == inspectorPresentation.id)
            #expect(state.hasPendingDetailHostMigration)
            #expect(state.detailPresentation?.id == canonicalPresentation.id)

            state.reconcileDetailHostIfPossible(migrationBlocked: true)
            #expect(state.inspectorPresentation?.id == inspectorPresentation.id)

            state.reconcileDetailHostIfPossible(migrationBlocked: false)

            let sheetPresentation = try #require(state.detailSheetPresentation)
            #expect(sheetPresentation.id != inspectorPresentation.id)
            #expect(sheetPresentation.detailPresentationID == canonicalPresentation.id)
            #expect(!state.hasPendingDetailHostMigration)
        }

        @Test @MainActor func rootPresentationKeepsDetailDormantUntilInspectorReturns() throws {
            let state = LibraryEntryInteractionState(initialDetailHost: .inspector)
            let entry = AnimeEntry.template(id: 42)
            state.openDetails(for: entry)
            let canonicalPresentation = try #require(state.detailPresentation)
            let inspectorPresentation = try #require(state.inspectorPresentation)
            state.detailHostDidAppear(inspectorPresentation)

            state.requestDetailHost(
                .sheet,
                migrationBlocked: false,
                rootPresentationActive: true
            )
            state.detailHostDidDismiss(inspectorPresentation)
            state.detailHostDidDisappear(inspectorPresentation, migrationBlocked: false)

            #expect(state.isDetailDormantUntilInspector)
            #expect(state.detailPresentation?.id == canonicalPresentation.id)
            #expect(state.inspectorPresentation == nil)
            #expect(state.detailSheetPresentation == nil)

            state.reconcileDetailHostIfPossible(migrationBlocked: false)
            #expect(state.detailSheetPresentation == nil)

            state.requestDetailHost(
                .inspector,
                migrationBlocked: false
            )

            let restoredInspector = try #require(state.inspectorPresentation)
            #expect(!state.isDetailDormantUntilInspector)
            #expect(restoredInspector.id != inspectorPresentation.id)
            #expect(restoredInspector.detailPresentationID == canonicalPresentation.id)
        }

        @Test @MainActor func explicitCompactOpenSupersedesDormantInspectorDetail() throws {
            let state = LibraryEntryInteractionState(initialDetailHost: .inspector)
            let originalEntry = AnimeEntry.template(id: 42)
            let selectedEntry = AnimeEntry.template(id: 43)
            state.openDetails(for: originalEntry)
            state.requestDetailHost(
                .sheet,
                migrationBlocked: false,
                rootPresentationActive: true
            )

            state.openDetails(for: selectedEntry)

            #expect(!state.isDetailDormantUntilInspector)
            #expect(state.presentedDetailEntryID == selectedEntry.libraryIdentity)
            #expect(state.detailSheetPresentation?.entryIdentity == selectedEntry.libraryIdentity)
            #expect(state.inspectorPresentation == nil)
        }

        @Test @MainActor func staleHostDismissalAndEditCallbacksCannotAffectMigratedHost() throws {
            let state = LibraryEntryInteractionState()
            let entry = AnimeEntry.template(id: 42)
            state.setEditingEntry(entry)
            let canonicalPresentation = try #require(state.detailPresentation)
            let sheetPresentation = try #require(state.detailSheetPresentation)
            let editRequest = try #require(state.detailEditRequest)

            state.requestDetailHost(
                .inspector,
                migrationBlocked: false
            )
            let inspectorPresentation = try #require(state.inspectorPresentation)
            let migratedEditRequest = try #require(state.detailEditRequest)

            state.detailHostDidDismiss(sheetPresentation)
            state.consumeDetailEditRequest(
                editRequest.id,
                fromHostPresentationID: sheetPresentation.id
            )

            #expect(state.detailPresentation?.id == canonicalPresentation.id)
            #expect(state.inspectorPresentation?.id == inspectorPresentation.id)
            #expect(migratedEditRequest.id == editRequest.id)
            #expect(state.detailEditRequest?.hostPresentationID == inspectorPresentation.id)

            state.consumeDetailEditRequest(
                editRequest.id,
                fromHostPresentationID: inspectorPresentation.id
            )

            #expect(state.detailEditRequest == nil)
            #expect(state.presentedDetailEntryID == entry.libraryIdentity)
        }

        @Test @MainActor func currentHostDismissalClearsCanonicalDetailAndPreservesFocus() throws {
            let state = LibraryEntryInteractionState(initialDetailHost: .inspector)
            let entry = AnimeEntry.template(id: 42)
            state.openDetails(for: entry)
            let inspectorPresentation = try #require(state.inspectorPresentation)

            state.detailHostDidDismiss(inspectorPresentation)

            #expect(state.focusedEntryID == entry.libraryIdentity)
            #expect(state.presentedDetailEntryID == nil)
            #expect(state.detailPresentation == nil)
            #expect(state.detailHostPresentation == nil)
        }

        @Test @MainActor func interactiveHostSuppressionPreservesAndRepresentsCanonicalDetail() throws {
            let state = LibraryEntryInteractionState(initialDetailHost: .inspector)
            let entry = AnimeEntry.template(id: 42)
            state.openDetails(for: entry)
            let canonicalPresentation = try #require(state.detailPresentation)
            let firstInspector = try #require(state.inspectorPresentation)

            state.interactiveResizeDidChange(true, migrationBlocked: false)
            state.detailHostDidDismiss(firstInspector)

            #expect(state.detailPresentation?.id == canonicalPresentation.id)
            #expect(state.presentedDetailEntryID == entry.libraryIdentity)
            #expect(state.inspectorPresentation == nil)
            #expect(state.detailHostPresentation?.isHostPresented == false)
            #expect(state.hasPendingDetailHostMigration)

            state.interactiveResizeDidChange(false, migrationBlocked: false)

            let representedInspector = try #require(state.inspectorPresentation)
            #expect(representedInspector.id != firstInspector.id)
            #expect(representedInspector.detailPresentationID == canonicalPresentation.id)
            #expect(state.detailPresentation?.id == canonicalPresentation.id)
            #expect(state.presentedDetailEntryID == entry.libraryIdentity)
            #expect(!state.hasPendingDetailHostMigration)
        }
    #endif

    @Test @MainActor func staleWorkflowDismissalCannotCloseAReopenedWorkflow() throws {
        let state = LibraryEntryActionState()
        let entry = AnimeEntry.template(id: 42)
        let workflow = LibraryEntryWorkflow.sharing(entry.libraryIdentity)
        state.presentWorkflow(workflow)
        let firstPresentation = try #require(state.workflowPresentation)
        state.workflowPresentationDidDismiss(firstPresentation)

        state.presentWorkflow(workflow)
        let secondPresentation = try #require(state.workflowPresentation)
        state.workflowPresentationDidDismiss(firstPresentation)

        #expect(firstPresentation.id != secondPresentation.id)
        #expect(state.workflowPresentation?.id == secondPresentation.id)
        #expect(state.workflowPresentation?.workflow == workflow)
    }

    #if !os(macOS)
        @Test @MainActor func inspectorDetailPersistenceWritesVisibleInspectorEntriesAndClearsCanonicalDismissal() {
            let state = LibraryEntryInteractionState(initialDetailHost: .inspector)
            let entry = AnimeEntry.template(id: 42)

            state.openDetails(for: entry)

            #expect(
                LibraryInspectorDetailWorkspaceState.persistenceAction(
                    for: state.presentedDetailEntryID,
                    committedHostPresentation: state.detailHostPresentation
                ) == .persist(entry.libraryIdentity)
            )

            state.dismissDetails()

            #expect(
                LibraryInspectorDetailWorkspaceState.persistenceAction(
                    for: state.presentedDetailEntryID,
                    committedHostPresentation: state.detailHostPresentation
                ) == .clear
            )
        }

        @Test @MainActor func inspectorDetailPersistencePreservesSavedContextForSheetAndSuppressedHosts() throws {
            let state = LibraryEntryInteractionState(initialDetailHost: .inspector)
            let entry = AnimeEntry.template(id: 42)
            state.openDetails(for: entry)

            state.requestDetailHost(
                .sheet,
                migrationBlocked: false
            )

            #expect(
                LibraryInspectorDetailWorkspaceState.persistenceAction(
                    for: state.presentedDetailEntryID,
                    committedHostPresentation: state.detailHostPresentation
                ) == .preserve
            )

            state.requestDetailHost(
                .inspector,
                migrationBlocked: false
            )
            let inspectorPresentation = try #require(state.inspectorPresentation)
            state.interactiveResizeDidChange(true, migrationBlocked: false)
            state.detailHostDidDismiss(inspectorPresentation)

            #expect(
                LibraryInspectorDetailWorkspaceState.persistenceAction(
                    for: state.presentedDetailEntryID,
                    committedHostPresentation: state.detailHostPresentation
                ) == .preserve
            )
        }

        @Test func inspectorLaunchRestorationRestoresOnlyOnceForInspectorPolicy() {
            var workspaceState = LibraryInspectorDetailWorkspaceState()

            let action = workspaceState.initialRestorationAction(
                for: .inspector,
                presentedDetailEntryIdentity: nil,
                savedIdentityRawID: "movie:42",
                isRestorableIdentity: { $0 == "movie:42" }
            )

            #expect(action == .restore("movie:42"))
            #expect(workspaceState.hasCompletedLaunchRestoration)
        }

        @Test func compactLaunchLeavesSavedInspectorContextDormantAfterLaterResize() {
            var workspaceState = LibraryInspectorDetailWorkspaceState()

            let compactAction = workspaceState.initialRestorationAction(
                for: .sheet,
                presentedDetailEntryIdentity: nil,
                savedIdentityRawID: "movie:42",
                isRestorableIdentity: { _ in false }
            )
            let resizedAction = workspaceState.initialRestorationAction(
                for: .inspector,
                presentedDetailEntryIdentity: nil,
                savedIdentityRawID: "movie:42",
                isRestorableIdentity: { $0 == "movie:42" }
            )

            #expect(compactAction == .none)
            #expect(resizedAction == .none)
            #expect(workspaceState.hasCompletedLaunchRestoration)
        }

        @Test func invalidSavedInspectorIdentityClearsOnlyWhenInspectorRestorationIsAttempted() {
            var inspectorWorkspaceState = LibraryInspectorDetailWorkspaceState()
            var compactWorkspaceState = LibraryInspectorDetailWorkspaceState()

            let inspectorAction = inspectorWorkspaceState.initialRestorationAction(
                for: .inspector,
                presentedDetailEntryIdentity: nil,
                savedIdentityRawID: "movie:missing",
                isRestorableIdentity: { _ in false }
            )
            let compactAction = compactWorkspaceState.initialRestorationAction(
                for: .sheet,
                presentedDetailEntryIdentity: nil,
                savedIdentityRawID: "movie:missing",
                isRestorableIdentity: { _ in false }
            )

            #expect(inspectorAction == .clearInvalidSavedIdentity)
            #expect(compactAction == .none)
        }
    #endif
}
