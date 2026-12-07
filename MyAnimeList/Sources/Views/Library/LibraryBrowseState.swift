//
//  LibraryBrowseState.swift
//  AniShelf
//
//  Created by Claude Code on behalf of Samuel He on 2026/10/17.
//

import Collections
import DataProvider
import Observation
import SwiftUI

struct LibraryScrollRequest: Equatable {
    // Keep repeated explicit requests to the same entry observable.
    let token = UUID()
    let entryID: LibraryEntryIdentity
}

struct LibraryHighlightRequest: Equatable {
    // A fresh token restarts the pulse even when the same entry is requested again.
    let token = UUID()
    let entryID: LibraryEntryIdentity

    /// Long enough for a row created late in the jump scroll to finish its pulse.
    static let lifetime: Duration = .seconds(2.5)

    func trigger(for entryID: LibraryEntryIdentity) -> UUID? {
        self.entryID == entryID ? token : nil
    }
}

/// A library window's scroll bookmark, jump highlight, and search sheet, shared by the iOS
/// and Mac library roots.
@Observable
@MainActor
final class LibraryBrowseState {
    let bookmark = LibraryScrollBookmark()
    private(set) var scrollRequest: LibraryScrollRequest?
    var highlightRequest: LibraryHighlightRequest?
    var isSearching = false
    private(set) var newEntriesAddedToggle = false
    // A jump from search waits for the sheet to finish dismissing so it is not hidden behind it.
    private var isSearchSheetOnScreen = false
    private enum SearchJump {
        case existing(LibraryEntryIdentity)
        case added(LibraryEntryIdentity, categoryIDs: Set<LibraryCategory.ID>)

        var entryID: LibraryEntryIdentity {
            switch self {
            case .existing(let id), .added(let id, _): id
            }
        }
    }
    private var pendingJump: SearchJump?

    /// Scrolls the current page to an entry; the page settles the bookmark on it.
    func requestScroll(to entryID: LibraryEntryIdentity) {
        scrollRequest = LibraryScrollRequest(entryID: entryID)
    }

    func searchDidPresent() {
        isSearchSheetOnScreen = true
    }

    /// Scrolls to and highlights an entry, after the search sheet dismisses if it is showing.
    /// `reveal` makes the entry visible and selected the way the platform needs.
    func jump(
        to id: LibraryEntryIdentity,
        scope: LibraryBrowseScope,
        reveal: (LibraryEntryIdentity) -> Void
    ) {
        requestJump(.existing(id), scope: scope, reveal: reveal)
    }

    /// An explicit add follows a destination; regular library-search jumps retain their scope rules.
    func jumpAfterAdd(
        to id: LibraryEntryIdentity,
        categoryIDs: Set<LibraryCategory.ID>,
        scope: LibraryBrowseScope,
        reveal: (LibraryEntryIdentity) -> Void
    ) {
        requestJump(.added(id, categoryIDs: categoryIDs), scope: scope, reveal: reveal)
    }

    private func requestJump(
        _ request: SearchJump,
        scope: LibraryBrowseScope,
        reveal: (LibraryEntryIdentity) -> Void
    ) {
        if isSearchSheetOnScreen {
            pendingJump = request
        } else {
            performJump(request, scope: scope, reveal: reveal)
        }
    }

    func searchSheetDidDismiss(scope: LibraryBrowseScope, reveal: (LibraryEntryIdentity) -> Void) {
        isSearchSheetOnScreen = false
        guard let pendingJump else { return }
        self.pendingJump = nil
        performJump(pendingJump, scope: scope, reveal: reveal)
    }

    private func performJump(
        _ request: SearchJump,
        scope: LibraryBrowseScope,
        reveal: (LibraryEntryIdentity) -> Void
    ) {
        let id = request.entryID
        switch request {
        case .existing:
            reveal(id)
            // Ordinary library search spans the whole library.
            withAnimation(.snappy) { scope.leaveCategoryToReveal(id) }
        case .added(_, let categoryIDs):
            withAnimation(.snappy) {
                scope.activeCategoryID = postAddCategory(for: id, destinations: categoryIDs, store: scope.store)
                if !scope.canRevealEntry(id) { scope.resetFiltersToReveal(id) }
            }
            reveal(id)
        }
        requestScroll(to: id)
        highlightRequest = LibraryHighlightRequest(entryID: id)
    }

    /// Follow the first selected category in library order that can actually show the result.
    private func postAddCategory(
        for id: LibraryEntryIdentity, destinations: Set<LibraryCategory.ID>, store: LibraryStore
    ) -> LibraryCategory.ID? {
        guard store.categoriesEnabled, !destinations.isEmpty,
            let entry = store.library.first(where: { $0.libraryIdentity == id })
        else { return nil }
        let memberships = entry.categoryIDs
        return store.categories.first { destinations.contains($0.id) && memberships.contains($0.id) }?.id
    }

    func processTMDbSearchResults(
        _ results: OrderedSet<SearchResult>,
        origin: SearchSubmissionOrigin,
        categoryIDs: Set<LibraryCategory.ID>,
        scope: LibraryBrowseScope,
        appReview: AppReviewPromptController,
        reveal: @escaping (LibraryEntryIdentity) -> Void
    ) {
        isSearching = false
        Task {
            ToastCenter.global.loadingMessage = .message("Loading…")
            let success = await scope.store.newEntryFromSearchResults(results, categoryIDs: categoryIDs)
            // A failure shows its own toast; the loading toast never dismisses itself.
            ToastCenter.global.loadingMessage = nil
            if success {
                appReview.record(origin == .regular ? .regularSearchAdd : .batchSearchAdd)
                withAnimation {
                    newEntriesAddedToggle.toggle()
                    if let id = results.first?.libraryIdentity {
                        jumpAfterAdd(to: id, categoryIDs: categoryIDs, scope: scope, reveal: reveal)
                    }
                }
            }
        }
    }
}

extension View {
    /// The search sheet, the add-success haptic, and the jump to an entry search found or added.
    func libraryBrowseSearch(
        _ browse: LibraryBrowseState,
        scope: LibraryBrowseScope,
        appReview: AppReviewPromptController,
        initialMode: SearchMode? = nil,
        reveal: @escaping (LibraryEntryIdentity) -> Void
    ) -> some View {
        @Bindable var browse = browse
        return
            self
            .sensoryFeedback(.success, trigger: browse.newEntriesAddedToggle)
            .onChange(of: browse.isSearching) {
                if browse.isSearching { browse.searchDidPresent() }
            }
            .librarySearchSheet(
                isPresented: $browse.isSearching,
                checkDuplicate: scope.store.containsEntry,
                canRevealEntry: scope.canRevealEntry,
                resetFiltersToReveal: scope.resetFiltersToReveal,
                processTMDbSearchResults: { results, origin, categoryIDs in
                    browse.processTMDbSearchResults(
                        results, origin: origin, categoryIDs: categoryIDs, scope: scope, appReview: appReview,
                        reveal: reveal)
                },
                jumpToEntryInLibrary: { browse.jump(to: $0, scope: scope, reveal: reveal) },
                onDismiss: { browse.searchSheetDidDismiss(scope: scope, reveal: reveal) },
                initialMode: initialMode,
                initialCategoryID: scope.activeCategoryID
            )
    }
}
