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

    private let timeline = AiringTimelineStore.shared
    @State private var windowDate = Date.now
    @State private var timeZone = TimeZone.current
    @State private var scrollRequest: ScrollRequest?
    @State private var highlightedDay: Date?
    @State private var presentedEpisode: AiringTimelineRow?
    @State private var selection: AiringTimelineRow.ID?

    private var query: AiringTimelineQuery {
        AiringTimelineQuery(
            candidates: Set(
                library.library.lazy
                    .filter { $0.watchStatus == .watching || $0.watchStatus == .planToWatch }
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

    var body: some View {
        let query = query
        let today = query.today
        let content = timeline.content
        let days = content?.days ?? []
        let rows = days.flatMap(\.rows)
        let focusDay = highlightedDay ?? today

        HStack(spacing: 0) {
            VStack(spacing: 0) {
                AiringTimelineDayStrip(
                    days: content?.stripDays ?? placeholderStripDays(from: today, calendar: query.calendar),
                    today: today,
                    populatedDays: Set(days.map(\.date)),
                    highlightedDay: focusDay,
                    onSelect: requestScroll
                )
                .padding(.horizontal)
                .padding(.vertical, 8)

                AiringTimelineList(
                    days: days,
                    today: today,
                    isLoading: content == nil,
                    hasFailures: timeline.hasFailures,
                    selection: selection,
                    scrollRequest: scrollRequest,
                    highlightedDay: $highlightedDay,
                    open: select,
                    refresh: { await refresh() }
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            #if os(macOS)
                Divider()
                if let row = rows.first(where: { $0.id == selection }) {
                    ScrollView {
                        episodeCard(for: row, wide: false)
                            .padding(20)
                    }
                    .preferredNavigationBarScrollEdgeEffect()
                    .frame(width: 320)
                    .id(row.id)
                } else {
                    ContentUnavailableView("No Episode Selected", systemImage: "calendar")
                        .frame(width: 320)
                }
            #endif
        }
        .navigationTitle("Recently Airing")
        .inlineNavigationTitle()
        .toolbar {
            #if os(macOS)
                ToolbarItem {
                    Button("Refresh", systemImage: "arrow.clockwise", action: requestRefresh)
                        .disabled(timeline.isRefreshing)
                }
                ToolbarItem {
                    Button("Today") { requestScroll(to: today) }
                }
            #else
                ToolbarItem(placement: .cancellationAction) {
                    AiringTimelineCloseButton()
                }
                ToolbarItem(placement: .sheetTrailing) {
                    // Pull to refresh only works from the top of the range, 90 days back.
                    AiringTimelineRefreshButton(isRefreshing: timeline.isRefreshing, action: requestRefresh)
                }
                // Today sits at the bottom trailing corner, always there, as in Calendar.
                ToolbarSpacer(.flexible, placement: .bottomBar)
                ToolbarItem(placement: .bottomBar) {
                    Button("Today") { requestScroll(to: today) }
                }
            #endif
        }
        .task(id: query) {
            await timeline.open(query: query, fetcher: library.infoFetcher)
        }
        .task(id: focusDay) {
            // Wait for scrolling to settle before asking for TVMaze times.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let calendar = query.calendar
            let first = calendar.date(byAdding: .day, value: -1, to: focusDay)!
            let last = calendar.date(byAdding: .day, value: 8, to: focusDay)!
            await timeline.setVisibleDays(first...last)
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
                guard content != nil, let presentedEpisode else { return }
                self.presentedEpisode = refreshedRow(for: presentedEpisode.id, in: rows)
            }
            .sheet(
                isPresented: Binding(
                    get: { presentedEpisode != nil },
                    set: { if !$0 { presentedEpisode = nil } }
                )
            ) {
                AiringTimelineEpisodeSheet { wide in
                    if let presentedEpisode {
                        episodeCard(for: presentedEpisode, wide: wide)
                        .id(presentedEpisode.id)
                    }
                }
                .presentationDetents([.medium, .large])
            }
        #else
            .focusedSceneValue(\.refreshAiringTimeline, macRefreshAction)
            .onChange(of: timeline.revision, initial: true) {
                guard content != nil else { return }
                if let selection {
                    self.selection = refreshedRow(for: selection, in: rows)?.id
                } else {
                    selection = (rows.first { !$0.kind.isAired(at: .now) } ?? rows.first)?.id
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

    private func placeholderStripDays(from today: Date, calendar: Calendar) -> [Date] {
        (0...AiringTimelinePolicy.minimumForwardDays).map { calendar.date(byAdding: .day, value: $0, to: today)! }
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
            selection = row.id
        #else
            presentedEpisode = row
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

    @ViewBuilder
    private func episodeCard(for row: AiringTimelineRow, wide: Bool) -> some View {
        if let entry = library.repository.existingEntry(identity: row.entryID) {
            AiringTimelineEpisodeCard(
                row: row,
                entry: entry,
                wide: wide,
                openEntry: { openEntry(entry) },
                refresh: refresh
            )
        }
    }
}

#if os(iOS)
    fileprivate struct AiringTimelineCloseButton: View {
        @Environment(\.dismiss) private var dismiss

        var body: some View {
            Button(action: dismiss.callAsFunction) { SheetCloseLabel() }
                .accessibilityLabel("Done")
        }
    }

    fileprivate struct AiringTimelineRefreshButton: View {
        let isRefreshing: Bool
        let action: () -> Void

        var body: some View {
            Button(action: action) {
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

    fileprivate struct AiringTimelineEpisodeSheet<Card: View>: View {
        @Environment(\.horizontalSizeClass) private var sizeClass
        @ViewBuilder let card: (Bool) -> Card

        var body: some View {
            NavigationStack {
                ScrollView {
                    card(sizeClass == .regular)
                        .padding(20)
                        .frame(maxWidth: 680)
                        .frame(maxWidth: .infinity)
                }
                .preferredNavigationBarScrollEdgeEffect()
                .navigationTitle("Episode Details")
                .inlineNavigationTitle()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { AiringTimelineCloseButton() }
                }
            }
        }
    }
#endif
