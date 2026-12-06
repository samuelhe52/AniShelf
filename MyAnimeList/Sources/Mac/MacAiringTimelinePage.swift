//
//  MacAiringTimelinePage.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/5.
//

#if os(macOS)
    import DataProvider
    import SwiftUI

    /// The timeline row a library window's inspector shows.
    ///
    /// The page and the inspector share it; neither re-renders the window when it changes.
    @MainActor @Observable
    final class MacAiringTimelineSelection {
        var rowID: AiringTimelineRow.ID?
    }

    /// The timeline in a library window.
    ///
    /// The window keeps it mounted beside the library once opened, so switching between them
    /// rebuilds neither; `isActive` says which one shows.
    struct MacAiringTimelinePage: View {
        let selection: MacAiringTimelineSelection
        let isActive: Bool
        let openEntry: (AnimeEntry) -> Void

        var body: some View {
            AiringTimelinePage(openEntry: openEntry, macSelection: selection, isActive: isActive)
        }
    }

    /// The selected episode in the window's inspector column, which the library uses for its
    /// own selection: the window keeps the same columns on both pages.
    struct MacAiringTimelineInspector: View {
        @Environment(LibraryStore.self) private var library
        let selection: MacAiringTimelineSelection
        let openEntry: (AnimeEntry) -> Void

        var body: some View {
            let timeline = AiringTimelineStore.shared
            let row = selection.rowID.flatMap { id in
                timeline.content?.days.lazy.flatMap(\.rows).first { $0.id == id }
            }
            Group {
                if let row, let entry = library.repository.existingEntry(identity: row.entryID) {
                    ScrollView {
                        AiringTimelineEpisodeCard(
                            row: row,
                            entry: entry,
                            wide: false,
                            openEntry: { openEntry(entry) },
                            refresh: { await timeline.refresh(seriesID: row.seriesID) }
                        )
                        // Flat grouped boxes and margins, as in the library's inspector.
                        .environment(\.popupPanelStyle, .grouped)
                        .padding(.horizontal, 14)
                        .padding(.top, 12)
                        .padding(.bottom, 24)
                    }
                    .id(row.id)
                } else {
                    ContentUnavailableView("No Episode Selected", systemImage: "calendar")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LibraryEntryDetailHost.inspector.pageBackground)
        }
    }
#endif
