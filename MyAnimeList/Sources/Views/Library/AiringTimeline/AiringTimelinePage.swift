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
    @AppStorage(.airingTimelineShowsHistory) private var showsHistory = false
    @AppStorage(.airingTimelineHistoryRange) private var historyRange: AiringTimelineHistoryRange = .threeDays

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
            window: AiringTimelineWindow(
                now: windowDate, historyDays: showsHistory ? historyRange.rawValue : 0, timeZone: timeZone
            ),
            candidates: Set(
                library.library.compactMap {
                    AiringTimelineQuery.candidate(identity: $0.libraryIdentity, status: $0.watchStatus)
                }),
            language: library.language,
            fetcherID: ObjectIdentifier(library.infoFetcher)
        )
    }

    var body: some View {
        let query = query
        let window = query.window
        let snapshot = timeline.snapshot.flatMap { $0.query == query ? $0 : nil }
        let days = snapshot?.days ?? []
        let rows = days.flatMap(\.rows)

        HStack(spacing: 0) {
            VStack(spacing: 0) {
                AiringTimelineWeekStrip(
                    window: window,
                    populatedDays: Set(days.map(\.date)),
                    highlightedDay: highlightedDay ?? window.today,
                    onSelect: requestScroll,
                    onShowHistory: { day, range in
                        historyRange = range
                        showsHistory = true
                        requestScroll(to: day)
                    }
                )
                .padding(.horizontal)
                .padding(.vertical, 8)

                AiringTimelineList(
                    days: days,
                    today: window.today,
                    isLoading: snapshot == nil || (days.isEmpty && timeline.isRefreshing),
                    hasFailures: snapshot?.hasFailures == true,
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
                    Button("Today") { requestScroll(to: window.today) }
                }
            #else
                ToolbarItem(placement: .sheetLeading) {
                    Button("Today") { requestScroll(to: window.today) }
                }
                ToolbarItem(placement: .cancellationAction) {
                    AiringTimelineCloseButton()
                }
            #endif
        }
        .task(id: query) {
            await timeline.refreshIfStale(query: query, fetcher: library.infoFetcher)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                updateWindow()
                Task { await timeline.refreshIfStale(query: self.query, fetcher: library.infoFetcher) }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in updateWindow() }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in updateWindow() }
        #if os(iOS)
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) {
                _ in
                updateWindow()
            }
            .onChange(of: snapshot?.fetchedAt) {
                guard snapshot != nil, let presentedEpisode else { return }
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
            .onChange(of: snapshot?.fetchedAt, initial: true) {
                guard snapshot != nil else { return }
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

    private func updateWindow() {
        let today = AiringTimelineWindow(now: .now, historyDays: 0).today
        if today != query.window.today || timeZone != .current {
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
        await timeline.refresh(query: query, fetcher: library.infoFetcher)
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
