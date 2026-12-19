//
//  LibraryInspectorDetailWorkspaceState.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/7/25.
//

import DataProvider
import LibrarySync

// iPad inspector restoration; the Mac restores its window selection in `MacLibraryView+Actions`.
#if !os(macOS)
    enum LibraryInspectorDetailPersistenceAction: Equatable {
        case clear
        case persist(LibraryEntryIdentity)
        case preserve
    }

    enum LibraryInspectorDetailLaunchRestorationAction: Equatable {
        case clearInvalidSavedIdentity
        case none
        case restore(String)
    }

    struct LibraryInspectorDetailWorkspaceState {
        private(set) var hasCompletedLaunchRestoration = false

        static func persistenceAction(
            for presentedDetailEntryIdentity: LibraryEntryIdentity?,
            committedHostPresentation: LibraryEntryDetailHostPresentation?
        ) -> LibraryInspectorDetailPersistenceAction {
            guard let presentedDetailEntryIdentity else { return .clear }
            guard let host = committedHostPresentation?.host,
                host == .inspector || host == .fullScreen,
                committedHostPresentation?.isHostPresented == true
            else { return .preserve }
            return .persist(presentedDetailEntryIdentity)
        }

        mutating func initialRestorationAction(
            for host: LibraryEntryDetailHost,
            presentedDetailEntryIdentity: LibraryEntryIdentity?,
            savedIdentityRawID: String?,
            isRestorableIdentity: (String) -> Bool
        ) -> LibraryInspectorDetailLaunchRestorationAction {
            guard !hasCompletedLaunchRestoration else { return .none }
            hasCompletedLaunchRestoration = true

            guard host == .inspector || host == .fullScreen,
                presentedDetailEntryIdentity == nil,
                let savedIdentityRawID,
                !savedIdentityRawID.isEmpty
            else { return .none }
            guard isRestorableIdentity(savedIdentityRawID) else {
                return .clearInvalidSavedIdentity
            }
            return .restore(savedIdentityRawID)
        }
    }
#endif
