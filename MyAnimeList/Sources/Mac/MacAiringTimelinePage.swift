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

    /// The window subtitle on the timeline: the coming week at a glance.
    enum MacAiringTimelineSubtitle {
        /// Reads the timeline store, so call it from a view that may update with it.
        @MainActor static var summary: Text {
            let calendar = Calendar.current
            let today = calendar.startOfDay(for: .now)
            let end = calendar.date(byAdding: .day, value: AiringTimelinePolicy.minimumForwardDays, to: today)!
            let week = (AiringTimelineStore.shared.content?.days ?? []).filter { $0.date >= today && $0.date <= end }
            let shows = Set(week.flatMap(\.rows).map(\.seriesID)).count
            // The range prints its ends as given: the last day's midnight, not the next one.
            let range = Text(today..<end, format: .interval.month().day())
            return joined(joined(Text("Next 7 Days"), range), Text("\(shows) anime"))
        }

        private static func joined(_ first: Text, _ second: Text) -> Text {
            Text("\(first) · \(second)")
        }
    }
#endif
