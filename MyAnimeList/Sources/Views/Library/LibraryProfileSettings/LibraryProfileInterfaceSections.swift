//
//  LibraryProfileInterfaceSections.swift
//  MyAnimeList
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/7/31.
//

import DataProvider
import SwiftUI

struct LibraryProfileInterfaceSettingsSection: View {
    @AppStorage(.libraryOpenDetailWithSingleTap) private var openDetailWithSingleTap = false
    @AppStorage(.entryDetailCharactersExpandedByDefault)
    private var entryDetailCharactersExpandedByDefault = true
    @AppStorage(.entryDetailStaffExpandedByDefault)
    private var entryDetailStaffExpandedByDefault = false
    @AppStorage(.useSoftNavigationBarEdges) private var useSoftNavigationBarEdges = true
    @AppStorage(.libraryGalleryWatchDatesEnabled) private var galleryWatchDatesEnabled = false
    @AppStorage(.libraryGalleryStyle) private var galleryStyle: LibraryGalleryStyle = .carousel
    @AppStorage(.showProductionCompanyInsteadOfRuntime)
    private var showProductionCompanyInsteadOfRuntime = false
    #if os(macOS)
        @AppStorage(.macEntryDetailHeaderStyle)
        private var macEntryDetailHeaderStyle: MacEntryDetailHeaderStyle = .compact
    #endif

    var body: some View {
        #if os(macOS)
            sections
        #else
            VStack(spacing: 16) { sections }
                // The watch dates row comes and goes with the Gallery style.
                .animation(.default, value: galleryStyle)
        #endif
    }

    @ViewBuilder
    private var sections: some View {
        Group {
            // A click always opens the inspector on the Mac, and its toolbar has no soft edge option.
            #if !os(macOS)
                LibraryProfileSettingsSection(
                    "Library", systemImage: "hand.tap", tint: LibraryProfileSettingsDestination.appearance.tint
                ) {
                    LibraryProfileSettingsToggleRow(
                        title: "Open Detail with Single Tap",
                        subtitle: "By default, double tap opens detail. Turn this on to use single tap instead.",
                        isOn: $openDetailWithSingleTap
                    )

                    LibraryProfileMenuRow(
                        title: "Gallery Style",
                        selection: galleryStyle.nameResource,
                        tint: LibraryProfileSettingsDestination.appearance.tint
                    ) {
                        Picker("Gallery Style", selection: $galleryStyle) {
                            ForEach(LibraryGalleryStyle.allCases, id: \.self) { style in
                                Text(style.nameResource).tag(style)
                            }
                        }
                    }

                    // The classic Gallery always shows the dates above each poster.
                    if galleryStyle == .carousel {
                        LibraryProfileSettingsToggleRow(
                            title: "Show Watch Dates",
                            subtitle: "Show start and finish dates above the Gallery poster when there is room.",
                            isOn: $galleryWatchDatesEnabled
                        )
                    }

                    if #available(iOS 27, *) {
                        LibraryProfileSettingsToggleRow(
                            title: "Use Soft Navigation Bar Edges",
                            subtitle:
                                "Available on iOS 27 or later. Turn off to use the system appearance.",
                            isOn: $useSoftNavigationBarEdges
                        )
                    }
                }
            #endif
            LibraryProfileOpenInSettingsSection()
            LibraryProfileSettingsSection(
                "Entry Details", systemImage: "rectangle.3.group.fill",
                tint: LibraryProfileSettingsDestination.appearance.tint
            ) {
                #if os(macOS)
                    Picker("Detail Header", selection: $macEntryDetailHeaderStyle) {
                        ForEach(MacEntryDetailHeaderStyle.allCases, id: \.self) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text("Cinematic shows large artwork and the title logo. Applies to this Mac only.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                #endif

                LibraryProfileSettingsToggleRow(
                    title: "Expand Characters by Default",
                    subtitle: "Open the Characters section automatically in entry detail view.",
                    isOn: $entryDetailCharactersExpandedByDefault
                )

                LibraryProfileSettingsToggleRow(
                    title: "Expand Staff by Default",
                    subtitle: "Open the Staff section automatically in entry detail view.",
                    isOn: $entryDetailStaffExpandedByDefault
                )

                LibraryProfileSettingsToggleRow(
                    title: "Show production company instead of runtime",
                    subtitle: "Applies to series and seasons when both are available.",
                    isOn: $showProductionCompanyInsteadOfRuntime
                )
            }
            LibraryProfileSharingSettingsSection()
        }
    }
}

struct LibraryProfileTMDbConnectionSection: View {
    var onChangeAPIKey: () -> Void = {}
    @AppStorage(.useTMDbRelayServer) private var useTMDbRelayServer = false
    @State private var showRestartAlert = false

    var body: some View {
        LibraryProfileSettingsGroup(
            "TMDb Connection",
            subtitle: "Turn this on if direct TMDb access is unstable on your network.",
            systemImage: "network",
            tint: LibraryProfileSettingsDestination.metadataImages.tint,
            spacing: 10
        ) {

            LibraryProfileSettingsToggleRow(
                title: "Use TMDb Proxy",
                subtitle: "Turn this off if you use a VPN or another proxy.",
                isOn: $useTMDbRelayServer
            )
            LibraryProfileActionRow(
                title: "Change API Key",
                subtitle: "Update the TMDb key used for metadata.",
                systemImage: "person.badge.key",
                tint: LibraryProfileSettingsDestination.metadataImages.tint,
                horizontalPadding: 0,
                showsIcon: false,
                action: onChangeAPIKey
            )
        }
        .alert("TMDb Proxy Updated", isPresented: $showRestartAlert) {
            Button("OK") {}
        } message: {
            Text("You might need to restart the app for this change to take effect.")
        }
        .onChange(of: useTMDbRelayServer, handleTMDbRelayServerChange)
    }

    private func handleTMDbRelayServerChange(old: Bool, new: Bool) {
        guard old != new else { return }
        NotificationCenter.default.post(
            name: .tmdbAPIConfigurationDidChange,
            object: nil
        )
        showRestartAlert = true
    }
}

struct LibraryProfileTrackingSettingsSection: View {
    @Environment(LibraryStore.self) private var store
    @AppStorage(.libraryScoringEnabled) private var scoringEnabled = true
    @AppStorage(.episodeProgressTrackingEnabled) private var episodeProgressTrackingEnabled = false
    @AppStorage(.libraryPosterProgressBarOverlayEnabled)
    private var posterProgressBarOverlayEnabled = true

    var body: some View {
        LibraryProfileSettingsSection(
            "Tracking", systemImage: "checkmark.circle", tint: LibraryProfileSettingsDestination.libraryTracking.tint
        ) {
            LibraryProfileSettingsToggleRow(
                title: "Enable Scoring",
                subtitle: "Turning this off does not delete previously saved scores.",
                isOn: $scoringEnabled
            )

            LibraryProfileSettingsToggleRow(
                title: "Track Episode Progress",
                subtitle: "Turning this off hides episode progress without deleting saved progress.",
                isOn: $episodeProgressTrackingEnabled
            )

            if episodeProgressTrackingEnabled {
                LibraryProfileSettingsToggleRow(
                    title: "Show Poster Progress Bar",
                    subtitle: "Show episode progress as a poster overlay in the library.",
                    isOn: $posterProgressBarOverlayEnabled
                )
            }
        }
        .onChange(of: scoringEnabled, handleScoringEnabledChange)
    }

    private func handleScoringEnabledChange(old: Bool, new: Bool) {
        guard old != new, !new, store.groupStrategy == .score else { return }
        store.groupStrategy = .none
    }
}

fileprivate struct LibraryProfileOpenInSettingsSection: View {
    @AppStorage(.libraryOpenInSwipeDestination)
    private var swipeDestination: EntryOpenInSwipeDestination = .ask
    @AppStorage(.libraryOpenInRememberLastChoice) private var rememberLastChoice = false

    var body: some View {
        // Capture the value before the section's escaping content closure so SwiftUI
        // tracks this body's dependency and sees a changed value in the menu content.
        let selection = swipeDestination

        LibraryProfileSettingsSection(
            "Open In", systemImage: EntryOpenInL10n.systemImage,
            tint: LibraryProfileSettingsDestination.appearance.tint
        ) {
            #if os(macOS)
                LabeledContent("Swipe Action Opens") {
                    Menu {
                        options(selection: selection)
                    } label: {
                        Text(selection.title)
                    }
                    .fixedSize()
                }
            #else
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("Swipe Action Opens")
                        .settingsRowTitleFont()
                    Spacer(minLength: 12)
                    Menu {
                        options(selection: selection)
                    } label: {
                        LibraryProfileSelectionCapsule(
                            title: selection.title,
                            tint: LibraryProfileSettingsDestination.appearance.tint
                        )
                    }
                    .customLabeledMenu()
                }
                .padding(.vertical, 2)
            #endif
            LibraryProfileSettingsToggleRow(
                title: "Remember Last Choice",
                subtitle: "Use the last app opened for each entry when swiping. Otherwise, use the swipe default.",
                isOn: $rememberLastChoice
            )
        }
    }

    /// Menu toggles rather than a `Picker`, which ignores `.disabled` on individual options.
    ///
    /// Apps that aren't installed can't be chosen; the swipe still asks if a chosen app is removed later.
    private func options(selection: EntryOpenInSwipeDestination) -> some View {
        ForEach(EntryOpenInSwipeDestination.allCases, id: \.self) { destination in
            let isInstalled = isAvailable(destination)
            Toggle(
                isOn: Binding(
                    get: { selection == destination },
                    set: { if $0 { swipeDestination = destination } }
                )
            ) {
                optionTitle(destination, isInstalled: isInstalled)
            }
            .disabled(!isInstalled)
        }
    }

    @ViewBuilder
    private func optionTitle(_ destination: EntryOpenInSwipeDestination, isInstalled: Bool) -> some View {
        Text(destination.title)
        if !isInstalled {
            Text(EntryOpenInL10n.notInstalled)
        }
    }

    private func isAvailable(_ destination: EntryOpenInSwipeDestination) -> Bool {
        switch destination {
        case .ask: true
        case .app(let app): app.isInstalled
        }
    }
}

fileprivate struct LibraryProfileSharingSettingsSection: View {
    @AppStorage(.rememberShareSheetSettings) private var rememberShareSheetSettings = false

    var body: some View {
        LibraryProfileSettingsSection(
            "Sharing", systemImage: "square.and.arrow.up", tint: LibraryProfileSettingsDestination.appearance.tint
        ) {
            LibraryProfileSettingsToggleRow(
                title: "Remember Share Settings",
                subtitle:
                    "Remember language, corner style, image format, and export size preferences in the share sheet.",
                isOn: $rememberShareSheetSettings
            )
        }
        .onChange(of: rememberShareSheetSettings, handleRememberShareSheetSettingsChange)
    }

    private func handleRememberShareSheetSettingsChange(old: Bool, new: Bool) {
        guard old != new, !new else { return }
        AnimeSharingPreferences().resetRememberedSettings()
    }
}
