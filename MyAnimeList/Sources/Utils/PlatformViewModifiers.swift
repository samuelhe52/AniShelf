//
//  PlatformViewModifiers.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/10/15.
//

import SwiftUI

#if os(macOS)
    enum PlatformHorizontalSizeClass { case compact, regular }
#else
    typealias PlatformHorizontalSizeClass = UserInterfaceSizeClass
#endif

extension EnvironmentValues {
    #if os(iOS)
        var hasVerticalToolbar: Bool {
            if #available(iOS 27.1, *) { return toolbarVerticalEdge != nil }
            return false
        }

        /// Entry detail uses the compact landscape page on the Duo cover, too.
        @MainActor var isCompactHeightPhone: Bool {
            UIDevice.current.userInterfaceIdiom == .phone && verticalSizeClass == .compact
        }

        /// The gallery keeps its portrait layout beside a vertical toolbar.
        @MainActor var isLandscapePhone: Bool {
            isCompactHeightPhone && !hasVerticalToolbar
        }
    #endif

    var platformHorizontalSizeClass: PlatformHorizontalSizeClass? {
        #if os(macOS)
            .regular
        #else
            horizontalSizeClass
        #endif
    }
}

extension View {
    @ViewBuilder func supportedSwipeActionsContainer() -> some View {
        if #available(iOS 27.0, macOS 27.0, *) {
            swipeActionsContainer()
        } else {
            self
        }
    }

    @ViewBuilder func inlineNavigationTitle() -> some View {
        #if os(macOS)
            self
        #else
            navigationBarTitleDisplayMode(.inline)
        #endif
    }

    /// Lets the hero artwork run under the navigation bar or window toolbar.
    ///
    /// The Mac inspector's compact header has no hero, so it stays below the toolbar.
    @ViewBuilder func heroIgnoresTopSafeArea(_ showsHero: Bool) -> some View {
        #if os(macOS)
            if showsHero {
                ignoresSafeArea(edges: .top)
            } else {
                self
            }
        #else
            ignoresSafeArea(edges: showsHero ? .top : [])
        #endif
    }

    @ViewBuilder func hiddenNavigationBarBackground() -> some View {
        #if os(macOS)
            self
        #else
            toolbarBackground(.hidden, for: .navigationBar)
        #endif
    }

    @ViewBuilder func noInputAutocapitalization() -> some View {
        #if os(macOS)
            self
        #else
            textInputAutocapitalization(.never)
        #endif
    }

    /// A pointer tooltip on the Mac; iOS keeps its existing accessibility output unchanged.
    @ViewBuilder func macHelp(_ text: Text) -> some View {
        #if os(macOS)
            help(text)
        #else
            self
        #endif
    }
}

extension ToolbarItemPlacement {
    static var platformTrailing: Self {
        #if os(macOS)
            .primaryAction
        #else
            .topBarTrailing
        #endif
    }
    static var platformLeading: Self {
        #if os(macOS)
            .navigation
        #else
            .topBarLeading
        #endif
    }
    /// A sheet's trailing button. macOS sheets only show toolbar items in the cancel and confirm
    /// slots of their bottom bar, so it becomes the confirm slot there.
    static var sheetTrailing: Self {
        #if os(macOS)
            .confirmationAction
        #else
            .topBarTrailing
        #endif
    }
    /// A sheet's leading button, such as Back; the cancel slot on macOS.
    static var sheetLeading: Self {
        #if os(macOS)
            .cancellationAction
        #else
            .topBarLeading
        #endif
    }
    static var platformBottomBar: Self {
        #if os(macOS)
            .automatic
        #else
            .bottomBar
        #endif
    }
}

extension Color {
    static var platformSystemBackground: Color {
        #if os(macOS)
            Color(nsColor: .windowBackgroundColor)
        #else
            Color(uiColor: .systemBackground)
        #endif
    }
    static var platformSecondarySystemBackground: Color {
        #if os(macOS)
            Color(nsColor: .controlBackgroundColor)
        #else
            Color(uiColor: .secondarySystemBackground)
        #endif
    }
    static var platformSystemGroupedBackground: Color {
        #if os(macOS)
            Color(nsColor: .windowBackgroundColor)
        #else
            Color(uiColor: .systemGroupedBackground)
        #endif
    }
    static var platformSecondarySystemGroupedBackground: Color {
        #if os(macOS)
            Color(nsColor: .controlBackgroundColor)
        #else
            Color(uiColor: .secondarySystemGroupedBackground)
        #endif
    }
    static var platformSecondarySystemFill: Color {
        #if os(macOS)
            Color(nsColor: .controlColor)
        #else
            Color(uiColor: .secondarySystemFill)
        #endif
    }
    static var platformTertiarySystemFill: Color {
        #if os(macOS)
            Color(nsColor: .quaternaryLabelColor)
        #else
            Color(uiColor: .tertiarySystemFill)
        #endif
    }
    static var platformQuaternarySystemFill: Color {
        #if os(macOS)
            Color(nsColor: .quaternaryLabelColor)
        #else
            Color(uiColor: .quaternarySystemFill)
        #endif
    }
    static var platformSystemGray5: Color {
        #if os(macOS)
            Color(nsColor: .separatorColor)
        #else
            Color(uiColor: .systemGray5)
        #endif
    }
}

extension SearchFieldPlacement {
    static var platformDrawerAutomatic: Self {
        #if os(macOS)
            .toolbar
        #else
            .navigationBarDrawer(displayMode: .automatic)
        #endif
    }
    static var platformDrawerAlways: Self {
        #if os(macOS)
            .toolbar
        #else
            .navigationBarDrawer(displayMode: .always)
        #endif
    }
}

extension View {
    @ViewBuilder func keepsMenuPresentedAfterAction() -> some View {
        #if os(macOS)
            self
        #else
            menuActionDismissBehavior(.disabled)
        #endif
    }
}

extension View {
    /// Gives a sheet its desktop size.
    ///
    /// A macOS sheet opens at its content's ideal size, and
    /// lists and geometry-driven layouts have almost none, so state it. Minimum and maximum
    /// sizes are left to the content and `presentationSizing`.
    @ViewBuilder func macSheetFrame(width: CGFloat, height: CGFloat) -> some View {
        #if os(macOS)
            frame(idealWidth: width, idealHeight: height)
        #else
            self
        #endif
    }
}

/// Label for a sheet's dismiss button: a glyph on iOS, and the text button macOS sheets use.
struct SheetCloseLabel: View {
    var title: LocalizedStringResource = "Close"

    var body: some View {
        #if os(macOS)
            Text(title)
        #else
            Image(systemName: "xmark")
        #endif
    }
}

/// Label for a sheet's save button: a checkmark on iOS, and the text button macOS sheets use.
struct SheetConfirmLabel: View {
    var title: LocalizedStringResource = "Save"

    var body: some View {
        #if os(macOS)
            Text(title)
        #else
            Image(systemName: "checkmark")
                .accessibilityLabel(Text(title))
        #endif
    }
}

extension View {
    /// A menu whose label draws its own chevron. macOS would add a second indicator.
    @ViewBuilder func customLabeledMenu() -> some View {
        #if os(macOS)
            menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
        #else
            self
        #endif
    }
}
