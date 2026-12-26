//
//  AiringTimelinePage.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/5.
//

import Combine
import DataProvider
import SwiftUI

struct AiringTimelinePage: View {
    @Environment(LibraryStore.self) private var library
    @Environment(\.scenePhase) private var scenePhase

    #if os(macOS)
        /// The row whose episode card the window's inspector shows.
        let selection: AiringTimelineSelection
        /// The window keeps the page mounted while the library shows; only the shown page
        /// contributes toolbar items and commands.
        let isActive: Bool
    #else
        /// The library's detail host, which presents the selected row's card.
        let episodes: AiringTimelineEpisodePresenter
    #endif

    private let timeline = AiringTimelineStore.shared
    @State private var windowDate = Date.now
    @State private var timeZone = TimeZone.current
    #if os(macOS)
        private var scrollRequest: ScrollRequest? { selection.scrollRequest }
    #else
        @State private var scrollRequest: ScrollRequest?
    #endif
    @State private var focus = AiringTimelineFocus()

    private var query: AiringTimelineQuery {
        library.airingTimelineQuery(entries: library.airingTimelineEntries, now: windowDate, timeZone: timeZone)
    }

    /// The row the list highlights: the inspector's. A sheet covers the list, so it marks none.
    private var highlightedRowID: AiringTimelineRow.ID? {
        #if os(macOS)
            selection.rowID
        #else
            highlightsRows ? episodes.rowID : nil
        #endif
    }

    private var highlightsRows: Bool {
        #if os(macOS)
            true
        #else
            episodes.highlightsRow
        #endif
    }

    var body: some View {
        let entries = library.airingTimelineEntries
        let query = library.airingTimelineQuery(entries: entries, now: windowDate, timeZone: timeZone)
        let today = query.today
        let content = timeline.content
        let days = content?.days ?? []
        let rows = days.flatMap(\.rows)

        Group {
            if timeline.isEnabled {
                schedule(content: content, entries: entries, query: query)
            } else {
                AiringTimelineDisabledView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        #if os(macOS)
            // Opaque over the library page the window keeps beneath it.
            .background(Color.platformSystemBackground)
        #else
            // The inspector slides, but the page takes its new width in a later update. An animation
            // set when the inspector changes carries over to that resize, as in the grid.
            .transaction(value: episodes.isInspectorPresented) { transaction in
                transaction.animation = .smooth(duration: 0.3)
            }
        #endif
        .toolbar {
            #if os(macOS)
                // Hidden while the library shows, as the library's items are on the timeline.
                ToolbarItem(placement: .primaryAction) {
                    Button("Today") { selectDay(today) }
                }
                .hidden(!isActive || !timeline.isEnabled)
                ToolbarItem(placement: .primaryAction) {
                    Button("Refresh", systemImage: "arrow.clockwise", action: requestRefresh)
                        .disabled(timeline.isRefreshing)
                }
                .hidden(!isActive || !timeline.isEnabled)
            #else
                // In the browse menu's place, which the library toolbar drops on this style.
                // Refresh is the library toolbar's, in Select's slot: items added here follow the
                // library's, after the settings button.
                if timeline.isEnabled {
                    ToolbarItem(placement: .status) {
                        Button("Today") { requestScroll(to: today) }
                    }
                }
            #endif
        }
        // Turning Broadcast Airtimes back on reopens the timeline.
        .task(id: timeline.isEnabled ? query : nil) {
            await timeline.open(query: query, fetcher: library.infoFetcher)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                updateWindow()
                Task { await timeline.open(query: self.query, fetcher: library.infoFetcher) }
            }
        }
        // Unlike time zone changes, calendar day changes can arrive off the main actor.
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) {
            _ in updateWindow()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in updateWindow() }
        #if os(iOS)
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) {
                _ in
                updateWindow()
            }
            .onChange(of: timeline.isEnabled) { _, enabled in
                if !enabled, episodes.rowID != nil { episodes.retarget(nil) }
            }
            .onChange(of: timeline.revision) {
                guard content != nil, let id = episodes.rowID else { return }
                episodes.retarget(refreshedRow(for: id, in: rows)?.id)
            }
        #else
            .focusedSceneValue(\.refreshAiringTimeline, isActive && timeline.isEnabled ? macRefreshAction : nil)
            // The page stays mounted while the library shows, so its query task does not rerun on
            // return; this refreshes stale shows as reopening the page would.
            .onChange(of: isActive) { _, active in
                guard active else { return }
                updateWindow()
                Task { await timeline.open(query: self.query, fetcher: library.infoFetcher) }
            }
            .onChange(of: timeline.isEnabled) { _, enabled in
                if !enabled {
                    selection.rowID = nil
                    selection.scrollRequest = nil
                }
            }
            .onChange(of: timeline.revision, initial: true) {
                guard content != nil, timeline.isEnabled else { return }
                if let id = selection.rowID {
                    selection.rowID = refreshedRow(for: id, in: rows)?.id
                } else {
                    selection.rowID = (rows.first { !$0.kind.isAired(at: .now) } ?? rows.first)?.id
                }
            }
        #endif
    }

    @ViewBuilder
    private func schedule(
        content: AiringTimelineContent?, entries: [LibraryEntryIdentity: AnimeEntry], query: AiringTimelineQuery
    ) -> some View {
        let today = query.today
        let days = content?.days ?? []
        VStack(alignment: .leading, spacing: 0) {
            AiringTimelineDayStrip(
                days: content?.stripDays ?? placeholderStripDays(from: today, calendar: query.calendar),
                today: today,
                populatedDays: Set(days.map(\.date)),
                focus: focus,
                onSelect: selectDay,
                isInspectorPresented: isInspectorPresented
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
                highlightsRows: highlightsRows,
                scrollRequest: scrollRequest,
                focus: focus,
                open: select,
                refresh: { await refresh() }
            )
        }
        .background {
            AiringTimelineVisibleDaysLoader(
                focus: focus,
                openingDays: (content ?? .empty(today: today)).openingDays(calendar: query.calendar),
                calendar: query.calendar
            )
        }
    }

    private var isInspectorPresented: Bool {
        #if os(iOS)
            episodes.isInspectorPresented
        #else
            false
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
        var episode: AiringTimelineRow.ID?
    }

    private func selectDay(_ day: Date) {
        #if os(macOS)
            selection.widgetRequest = nil
        #endif
        requestScroll(to: day)
    }

    private func requestScroll(to day: Date) {
        #if os(macOS)
            selection.scrollRequest = ScrollRequest(date: day)
        #else
            scrollRequest = ScrollRequest(date: day)
        #endif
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
        #if os(macOS)
            selection.select(row.id)
        #else
            episodes.present(row.id)
        #endif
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

#if os(macOS)
    /// The timeline row whose episode card the window's inspector shows.
    ///
    /// The page and the card share it; neither re-renders the window when it changes.
    @MainActor @Observable
    final class AiringTimelineSelection {
        var rowID: AiringTimelineRow.ID?
        var scrollRequest: AiringTimelinePage.ScrollRequest?
        var widgetRequest: WidgetRouteCoordinator.Request?

        /// A click, even on the already selected row, supersedes a widget. Automatic selection
        /// and retargeting during refresh do not.
        func select(_ id: AiringTimelineRow.ID) {
            widgetRequest = nil
            scrollRequest = nil
            rowID = id
        }

        func finishWidgetRequest(
            _ request: WidgetRouteCoordinator.Request, row: AiringTimelineRow?, fallback: () -> Void
        ) {
            guard widgetRequest?.token == request.token else { return }
            widgetRequest = nil
            guard let row else {
                fallback()
                return
            }
            rowID = row.id
            scrollRequest = .init(date: row.day, episode: row.id)
        }
    }
#else
    /// The library's detail host as the iOS page sees it: the presented row, and how to change it.
    ///
    /// The host presents the card in its inspector column or its sheet, and moves it between them
    /// as it moves entry detail.
    struct AiringTimelineEpisodePresenter {
        /// The row whose card the host presents.
        let rowID: AiringTimelineRow.ID?
        /// Whether the list marks that row and a pressed one: only at regular width, where the
        /// inspector is a column beside the list. A sheet, the app's or a natively adapted
        /// inspector's, covers the list.
        let highlightsRow: Bool
        /// Whether the host's inspector column shows, with a card or an entry.
        let isInspectorPresented: Bool
        let present: (AiringTimelineRow.ID) -> Void
        /// Follows the presented row through a schedule refresh; nil when it is gone.
        let retarget: (AiringTimelineRow.ID?) -> Void
    }
#endif

/// The Mac window's subtitle and the iOS toolbar title's second line: how many shows the
/// timeline holds. It names no days, which the strip and the list already show.
enum AiringTimelineSummary {
    /// Reads the timeline store, so call it from a view that may update with it. Nil while
    /// Broadcast Airtimes is off.
    @MainActor static var text: Text? {
        let timeline = AiringTimelineStore.shared
        guard timeline.isEnabled else { return nil }
        let rows = (timeline.content?.days ?? []).flatMap(\.rows)
        return Text("\(Set(rows.map(\.seriesID)).count) anime")
    }
}

/// The page while Broadcast Airtimes is off: the timeline needs the same lookups.
fileprivate struct AiringTimelineDisabledView: View {
    @AppStorage(.broadcastScheduleEnabled) private var broadcastScheduleEnabled = true

    var body: some View {
        ContentUnavailableView {
            Label("Broadcast Airtimes Are Off", systemImage: "antenna.radiowaves.left.and.right.slash")
        } description: {
            Text("Turn on Broadcast Airtimes to see when episodes of your anime air.")
        } actions: {
            Button("Turn On") { broadcastScheduleEnabled = true }
                .buttonStyle(.borderedProminent)
        }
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
        @Environment(LibraryBrowseScope.self) private var browseScope
        private let timeline = AiringTimelineStore.shared

        var body: some View {
            let showsInlineProgress = browseScope.timelineShowsInlineProgress
            let showsProgress = timeline.isRefreshing && !showsInlineProgress
            let isDisabled = timeline.isRefreshing || showsInlineProgress
            Button {
                Task { await timeline.refresh() }
            } label: {
                // Keep the arrow's layout when the spinner takes its place.
                Image(systemName: "arrow.clockwise")
                    .opacity(showsProgress ? 0 : 1)
                    .overlay {
                        if showsProgress {
                            ProgressView().transition(.opacity)
                        }
                    }
                    .animation(.easeInOut(duration: 0.25), value: showsProgress)
            }
            .disabled(isDisabled)
            .animation(.easeInOut(duration: 0.25), value: isDisabled)
            .accessibilityLabel("Refresh")
        }
    }

    /// A timeline episode's card in the library's detail host: its inspector column at regular
    /// width, its sheet at compact width. The card's Open pushes the entry's detail onto it.
    struct AiringTimelineEpisodePanel<EntryDetail: View>: View {
        @Environment(LibraryStore.self) private var library
        @Environment(\.horizontalSizeClass) private var sizeClass
        let rowID: AiringTimelineRow.ID
        /// The entry whose detail is pushed onto the card.
        let pushedEntry: LibraryEntryIdentity?
        let pushEntry: (AnimeEntry) -> Void
        let popEntry: () -> Void
        let close: () -> Void
        let entryDetail: (LibraryEntryIdentity) -> EntryDetail
        /// The sheet's height. Pushed entry detail takes the full height.
        @State private var detent: PresentationDetent

        init(
            rowID: AiringTimelineRow.ID,
            pushedEntry: LibraryEntryIdentity?,
            pushEntry: @escaping (AnimeEntry) -> Void,
            popEntry: @escaping () -> Void,
            close: @escaping () -> Void,
            @ViewBuilder entryDetail: @escaping (LibraryEntryIdentity) -> EntryDetail
        ) {
            self.rowID = rowID
            self.pushedEntry = pushedEntry
            self.pushEntry = pushEntry
            self.popEntry = popEntry
            self.close = close
            self.entryDetail = entryDetail
            _detent = State(initialValue: pushedEntry == nil ? Self.cardDetent : .large)
        }

        private static var cardDetent: PresentationDetent { .fraction(0.75) }

        var body: some View {
            let timeline = AiringTimelineStore.shared
            let row = timeline.content?.days.lazy.flatMap(\.rows).first { $0.id == rowID }
            NavigationStack(
                path: Binding(
                    get: { pushedEntry.map { [$0] } ?? [] },
                    set: { if $0.isEmpty { popEntry() } }
                )
            ) {
                // The fade belongs to the card: pushing and popping entry detail keep the stack's
                // own animation.
                ZStack {
                    Group {
                        if let row, let entry = library.repository.existingEntry(identity: row.entryID) {
                            ScrollView {
                                AiringTimelineEpisodeCard(
                                    row: row,
                                    entry: entry,
                                    // The inspector column is compact.
                                    wide: sizeClass == .regular,
                                    openEntry: {
                                        detent = .large
                                        pushEntry(entry)
                                    },
                                    refresh: { await timeline.refresh(seriesID: row.seriesID) }
                                )
                                .padding(20)
                                .frame(maxWidth: 680)
                                .frame(maxWidth: .infinity)
                            }
                        } else {
                            // A schedule refresh took the row away while its entry was pushed.
                            ContentUnavailableView("No Episode Selected", systemImage: "calendar")
                        }
                    }
                    .preferredNavigationBarScrollEdgeEffect()
                    // Another episode opens at its top and cross-fades in, as entry detail does.
                    .id(row?.id)
                    .transition(.opacity)
                }
                .animation(EntryDetailView.entryReplacementAnimation, value: row?.id)
                .navigationTitle("Episode Details")
                .inlineNavigationTitle()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        AiringTimelineCloseButton(action: close)
                    }
                }
                .navigationDestination(for: LibraryEntryIdentity.self, destination: entryDetail)
            }
            // Only a sheet reads these.
            .presentationDetents([Self.cardDetent, .large], selection: $detent)
            .onChange(of: pushedEntry) {
                if pushedEntry != nil { detent = .large }
            }
        }
    }
#endif
