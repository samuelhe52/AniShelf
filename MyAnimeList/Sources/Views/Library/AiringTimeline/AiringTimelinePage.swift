//
//  AiringTimelinePage.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/5.
//

import DataProvider
import SwiftUI

struct AiringTimelinePage: View {
    @Environment(LibraryStore.self) private var library
    @Environment(\.scenePhase) private var scenePhase

    let openEntry: (AnimeEntry) -> Void
    /// The row whose episode card shows.
    let selection: AiringTimelineSelection
    #if os(macOS)
        /// The window keeps the page mounted while the library shows; only the shown page
        /// contributes toolbar items and commands.
        let isActive: Bool
    #else
        /// Whether the library shows the card in its inspector column; otherwise it is a sheet.
        let showsEpisodeInInspector: Bool
    #endif

    private let timeline = AiringTimelineStore.shared
    @State private var windowDate = Date.now
    @State private var timeZone = TimeZone.current
    @State private var scrollRequest: ScrollRequest?
    @State private var focus = AiringTimelineFocus()
    #if os(iOS)
        /// The entry the episode card asked to open, opened once the card's sheet has gone.
        @State private var entryToOpen: AnimeEntry?
    #endif

    /// Watching and plan-to-watch entries by identity. Rows read their entry here: a lookup
    /// through the repository is a SwiftData fetch, once per row on each update.
    private var candidateEntries: [LibraryEntryIdentity: AnimeEntry] {
        Dictionary(
            library.library.lazy
                .filter { $0.watchStatus == .watching || $0.watchStatus == .planToWatch }
                .map { ($0.libraryIdentity, $0) },
            uniquingKeysWith: { first, second in
                AnimeEntryDuplicateResolver.preferredEntry(from: [first, second]) ?? first
            }
        )
    }

    private func query(entries: [LibraryEntryIdentity: AnimeEntry]) -> AiringTimelineQuery {
        AiringTimelineQuery(
            candidates: Set(
                entries.values.lazy
                    .compactMap {
                        AiringTimelineQuery.candidate(
                            identity: $0.libraryIdentity, status: $0.watchStatus, seriesStatus: $0.detail?.status
                        )
                    }),
            language: library.language,
            fetcherID: ObjectIdentifier(library.infoFetcher),
            now: windowDate,
            timeZone: timeZone
        )
    }

    private var query: AiringTimelineQuery { query(entries: candidateEntries) }

    /// The row the list highlights: the inspector's. A sheet covers the list, so it marks none.
    private var highlightedRowID: AiringTimelineRow.ID? {
        #if os(macOS)
            selection.rowID
        #else
            showsEpisodeInInspector ? selection.rowID : nil
        #endif
    }

    var body: some View {
        #if os(iOS)
            let _ = selection.showsInInspector = showsEpisodeInInspector
        #endif
        let entries = candidateEntries
        let query = query(entries: entries)
        let today = query.today
        let content = timeline.content
        let days = content?.days ?? []
        let rows = days.flatMap(\.rows)

        VStack(alignment: .leading, spacing: 0) {
            AiringTimelineDayStrip(
                days: content?.stripDays ?? placeholderStripDays(from: today, calendar: query.calendar),
                today: today,
                populatedDays: Set(days.map(\.date)),
                focus: focus,
                onSelect: requestScroll
            )
            #if os(macOS)
                // In line with the selected row's highlight, below the list's 24 pt margins.
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 8)
            #else
                .padding(.horizontal)
                .padding(.vertical, 8)
            #endif

            AiringTimelineList(
                days: days,
                entries: entries,
                today: today,
                firstDay: query.calendar.date(byAdding: .day, value: -1, to: today)!,
                calendar: query.calendar,
                isLoading: content == nil,
                hasFailures: timeline.hasFailures,
                selection: highlightedRowID,
                scrollRequest: scrollRequest,
                focus: focus,
                open: select,
                refresh: { await refresh() }
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        #if os(macOS)
            // Opaque over the library page the window keeps beneath it.
            .background(Color.platformSystemBackground)
        #endif
        .toolbar {
            #if os(macOS)
                // Hidden while the library shows, as the library's items are on the timeline.
                ToolbarItem(placement: .primaryAction) {
                    Button("Today") { requestScroll(to: today) }
                }
                .hidden(!isActive)
                ToolbarItem(placement: .primaryAction) {
                    Button("Refresh", systemImage: "arrow.clockwise", action: requestRefresh)
                        .disabled(timeline.isRefreshing)
                }
                .hidden(!isActive)
            #else
                // In the browse menu's place, which the library toolbar drops on this style.
                // Refresh is the library toolbar's, in Select's slot: items added here follow the
                // library's, after the settings button.
                ToolbarItem(placement: .status) {
                    Button("Today") { requestScroll(to: today) }
                }
            #endif
        }
        .task(id: query) {
            await timeline.open(query: query, fetcher: library.infoFetcher)
        }
        .background {
            AiringTimelineVisibleDaysLoader(
                focus: focus,
                openingDays: (content ?? .empty(today: today)).openingDays(calendar: query.calendar),
                calendar: query.calendar
            )
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                updateWindow()
                Task { await timeline.open(query: self.query, fetcher: library.infoFetcher) }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in updateWindow() }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in updateWindow() }
        #if os(iOS)
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) {
                _ in
                updateWindow()
            }
            .onChange(of: timeline.revision) {
                guard content != nil, let id = selection.rowID else { return }
                selection.rowID = refreshedRow(for: id, in: rows)?.id
            }
            .sheet(
                isPresented: Binding(
                    get: { !showsEpisodeInInspector && selection.rowID != nil },
                    // The sheet also goes when the card moves to the inspector, which keeps it.
                    set: { if !$0 && !selection.showsInInspector { selection.rowID = nil } }
                ),
                onDismiss: {
                    // On iPhone the entry opens in a sheet of its own, which cannot present while
                    // this one leaves.
                    guard let entry = entryToOpen else { return }
                    entryToOpen = nil
                    openEntry(entry)
                }
            ) {
                AiringTimelineEpisodePanel(selection: selection) { entry in
                    entryToOpen = entry
                    selection.rowID = nil
                }
                .onAppear { selection.isSheetOnScreen = true }
                .onDisappear { selection.isSheetOnScreen = false }
                .presentationDetents([.fraction(0.75), .large])
                .presentationBackground(Color.platformSystemGroupedBackground)
            }
        #else
            .focusedSceneValue(\.refreshAiringTimeline, isActive ? macRefreshAction : nil)
            // The page stays mounted while the library shows, so its query task does not rerun on
            // return; this refreshes stale shows as reopening the page would.
            .onChange(of: isActive) { _, active in
                guard active else { return }
                updateWindow()
                Task { await timeline.open(query: self.query, fetcher: library.infoFetcher) }
            }
            .onChange(of: timeline.revision, initial: true) {
                guard content != nil else { return }
                if let id = selection.rowID {
                    selection.rowID = refreshedRow(for: id, in: rows)?.id
                } else {
                    selection.rowID = (rows.first { !$0.kind.isAired(at: .now) } ?? rows.first)?.id
                }
            }
        #endif
    }

    private func refreshedRow(for id: AiringTimelineRow.ID, in rows: [AiringTimelineRow]) -> AiringTimelineRow? {
        if let sameEpisode = rows.first(where: { $0.id == id }) { return sameEpisode }
        let sameSeries = rows.filter { $0.seriesID == id.seriesID }
        return sameSeries.first { !$0.kind.isAired(at: .now) } ?? sameSeries.last
    }

    struct ScrollRequest: Equatable {
        let id = UUID()
        let date: Date
    }

    private func requestScroll(to day: Date) {
        scrollRequest = ScrollRequest(date: day)
    }

    /// Days on both sides of today, so today is centered as it is once the range arrives.
    private func placeholderStripDays(from today: Date, calendar: Calendar) -> [Date] {
        (-7...AiringTimelinePolicy.minimumForwardDays).map { calendar.date(byAdding: .day, value: $0, to: today)! }
    }

    private func updateWindow() {
        let today = Calendar.current.startOfDay(for: .now)
        if today != query.today || timeZone != .current {
            windowDate = .now
            timeZone = .current
            requestScroll(to: today)
        }
    }

    private func select(_ row: AiringTimelineRow) {
        selection.rowID = row.id
    }

    #if os(macOS)
        private var macRefreshAction: MacAiringTimelineRefreshAction? {
            guard !timeline.isRefreshing else { return nil }
            return MacAiringTimelineRefreshAction(perform: requestRefresh)
        }
    #endif

    private func requestRefresh() {
        Task { await refresh() }
    }

    private func refresh() async {
        updateWindow()
        await timeline.refresh()
    }

}

/// The timeline row whose episode card shows: in the inspector column, or in a sheet at compact
/// width on iOS.
///
/// The page and the card share it. On the Mac, neither re-renders the window when it changes.
@MainActor @Observable
final class AiringTimelineSelection {
    var rowID: AiringTimelineRow.ID?
    /// Whether the iOS episode sheet is on screen, through its dismissal. The inspector waits for
    /// it to leave: presented while a sheet leaves, SwiftUI reports a spurious inspector
    /// dismissal (docs-ai 031), which would clear the selection.
    var isSheetOnScreen = false
    /// Whether the card belongs in the inspector, as of the page's latest update. A widened window
    /// dismisses the sheet through the binding of the update before, whose own value is stale.
    @ObservationIgnored var showsInInspector = false
}

/// The coming week at a glance: the Mac window's subtitle and the iOS toolbar title's second line.
enum AiringTimelineSummary {
    /// Reads the timeline store, so call it from a view that may update with it.
    @MainActor static var text: Text {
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

/// The day at the top of the list, which the strip highlights.
///
/// Only the strip and the TVMaze loader observe it, so scrolling leaves the page's query alone.
@MainActor @Observable
final class AiringTimelineFocus {
    /// The highlighted day; nil means today.
    var day: Date?
}

/// Asks for TVMaze times around the focused day, once scrolling settles; before any scrolling,
/// for the days the list opens on.
fileprivate struct AiringTimelineVisibleDaysLoader: View {
    let focus: AiringTimelineFocus
    let openingDays: ClosedRange<Date>
    let calendar: Calendar

    var body: some View {
        let days =
            focus.day.map { day in
                calendar.date(byAdding: .day, value: -1, to: day)!...calendar.date(byAdding: .day, value: 8, to: day)!
            } ?? openingDays
        Color.clear
            .task(id: days) {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                await AiringTimelineStore.shared.setVisibleDays(days)
            }
    }
}

#if os(iOS)
    fileprivate struct AiringTimelineCloseButton: View {
        let action: () -> Void

        var body: some View {
            Button(action: action) { SheetCloseLabel() }
                .accessibilityLabel("Done")
        }
    }

    /// Pull to refresh only works from the top of the range, 90 days back.
    struct AiringTimelineRefreshButton: View {
        private let timeline = AiringTimelineStore.shared

        var body: some View {
            let isRefreshing = timeline.isRefreshing
            Button {
                Task { await timeline.refresh() }
            } label: {
                // Both directions cross-fade; without the animation the spinner left in one frame.
                ZStack {
                    if isRefreshing {
                        ProgressView().transition(.opacity)
                    } else {
                        Image(systemName: "arrow.clockwise").transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.25), value: isRefreshing)
            }
            .disabled(isRefreshing)
            .accessibilityLabel("Refresh")
        }
    }

    /// The selected episode's card: the page's sheet at compact width, the library's inspector
    /// column at regular width. Closing it clears the selection.
    struct AiringTimelineEpisodePanel: View {
        @Environment(LibraryStore.self) private var library
        @Environment(\.horizontalSizeClass) private var sizeClass
        let selection: AiringTimelineSelection
        let openEntry: (AnimeEntry) -> Void

        var body: some View {
            let timeline = AiringTimelineStore.shared
            let row = selection.rowID.flatMap { id in
                timeline.content?.days.lazy.flatMap(\.rows).first { $0.id == id }
            }
            NavigationStack {
                ScrollView {
                    if let row, let entry = library.repository.existingEntry(identity: row.entryID) {
                        AiringTimelineEpisodeCard(
                            row: row,
                            entry: entry,
                            // The inspector column is compact.
                            wide: sizeClass == .regular,
                            openEntry: { openEntry(entry) },
                            refresh: { await timeline.refresh(seriesID: row.seriesID) }
                        )
                        .id(row.id)
                        .padding(20)
                        .frame(maxWidth: 680)
                        .frame(maxWidth: .infinity)
                    }
                }
                .preferredNavigationBarScrollEdgeEffect()
                .navigationTitle("Episode Details")
                .inlineNavigationTitle()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        AiringTimelineCloseButton { selection.rowID = nil }
                    }
                }
            }
        }
    }
#endif
