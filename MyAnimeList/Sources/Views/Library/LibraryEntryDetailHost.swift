//
//  LibraryEntryDetailHost.swift
//  AniShelf
//
//  Created by Claude Code on behalf of Samuel He on 2026/10/17.
//

import SwiftUI

/// Where entry detail is shown. iOS uses both; the Mac shows detail only in its inspector.
enum LibraryEntryDetailHost: Equatable, Sendable {
    case sheet
    case inspector
    /// Large-screen detail filling its window rather than sitting in the inspector column.
    case fullScreen

    var pageBackground: Color {
        switch self {
        case .sheet:
            Color.platformSystemGroupedBackground
        case .inspector:
            Color.platformSystemBackground
        case .fullScreen:
            Color.platformSystemGroupedBackground
        }
    }
}

enum LibraryEntryDetailActivation: Equatable, Sendable {
    case userPreference
    case singleTap

    func usesSingleTap(userPreference: Bool) -> Bool {
        self == .singleTap || userPreference
    }
}

#if os(iOS)
    /// Whether this scene can offer the iPad-style inspector/full-screen detail modes.
    ///
    /// iPad uses the modes in any regular-width window. iPhone Duo uses them on its inner
    /// display, whose size class is regular in both orientations; its cover and App Split View
    /// are compact. The vertical-bar and native-inspector flags keep inner landscape identified
    /// even when it has compact height, without opting regular-width iPhone Pro Max landscape in.
    enum LibraryEntryDetailFullScreenEligibility {
        static func supportsLargeScreenPresentation(
            isPad: Bool,
            horizontalSizeClass: PlatformHorizontalSizeClass?,
            verticalSizeClass: UserInterfaceSizeClass?,
            hasVerticalToolbarEdge: Bool,
            adaptsInspectorNatively: Bool
        ) -> Bool {
            guard horizontalSizeClass == .regular else { return false }
            if isPad { return true }
            return verticalSizeClass == .regular
                || hasVerticalToolbarEdge
                || adaptsInspectorNatively
        }
    }
#endif

fileprivate struct LibraryEntryDetailActivationKey: EnvironmentKey {
    static let defaultValue = LibraryEntryDetailActivation.userPreference
}

extension EnvironmentValues {
    var libraryEntryDetailActivation: LibraryEntryDetailActivation {
        get { self[LibraryEntryDetailActivationKey.self] }
        set { self[LibraryEntryDetailActivationKey.self] = newValue }
    }
}
