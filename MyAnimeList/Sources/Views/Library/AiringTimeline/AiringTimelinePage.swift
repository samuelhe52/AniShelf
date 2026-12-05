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
    @State private var focus = AiringTimelineFocus()
    @State private var presentedEpisode: AiringTimelineRow?
    @State private var selection: AiringTimelineRow.ID?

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

    var body: some View {
        let entries = candidateEntries
        let query = query(entries: entries)
        let today = query.today
        let content = timeline.content
        let days = content?.days ?? []
        let rows = days.flatMap(\.rows)

        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                #if os(macOS)
                    AiringTimelineMacHeader(days: days, today: today, calendar: query.calendar)
                        .padding(.horizontal, 24)
                        .padding(.top, 18)
                        .padding(.bottom, 6)
                #endif
                AiringTimelineDayStrip(
                    days: content?.stripDays ?? placeholderStripDays(from: today, calendar: query.calendar),
                    today: today,
                    populatedDays: Set(days.map(\.date)),
                    focus: focus,
                    onSelect: requestScroll
                )
                #if os(macOS)
                    .padding(.horizontal, 20)
                #else
                    .padding(.horizontal)
                #endif
                .padding(.vertical, 8)

                AiringTimelineList(
                    days: days,
                    entries: entries,
                    today: today,
                    firstDay: query.calendar.date(byAdding: .day, value: -1, to: today)!,
                    calendar: query.calendar,
                    isLoading: content == nil,
                    hasFailures: timeline.hasFailures,
                    selection: selection,
                    scrollRequest: scrollRequest,
                    focus: focus,
                    open: select,
                    refresh: { await refresh() }
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            #if os(macOS)
                // The episode floats as a card beside the list, as tall as its content.
                Group {
                    if let row = rows.first(where: { $0.id == selection }) {
                        ScrollView {
                            // Flat grouped boxes inside the floating card, as in the Mac inspector.
                            episodeCard(for: row, wide: false)
                                .environment(\.popupPanelStyle, .grouped)
                                .padding(20)
                                .background(
                                    Color.platformSecondarySystemBackground, in: .rect(cornerRadius: 18)
                                )
                                .shadow(color: .black.opacity(0.08), radius: 14, y: 4)
                                .padding(.vertical, 18)
                                .padding(.trailing, 20)
                        }
                        .scrollIndicators(.automatic)
                        .id(row.id)
                    } else {
                        ContentUnavailableView("No Episode Selected", systemImage: "calendar")
                            .padding(.trailing, 20)
                    }
                }
                .frame(width: 400)
            #endif
        }
        #if os(macOS)
            .background(Color.platformSystemBackground)
        #endif
        .navigationTitle("Recently Airing")
        .inlineNavigationTitle()
        #if os(macOS)
            // The page draws its own large title; the window keeps this one for its menu.
            .toolbar(removing: .title)
        #endif
        .toolbar {
            #if os(macOS)
                // Without a toolbar title, the items would sit at the leading edge.
                ToolbarSpacer(.flexible)
                ToolbarItem(placement: .primaryAction) {
                    Button("Today") { requestScroll(to: today) }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Refresh", systemImage: "arrow.clockwise", action: requestRefresh)
                        .disabled(timeline.isRefreshing)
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
        .background {
            AiringTimelineVisibleDaysLoader(focus: focus, today: today, calendar: query.calendar)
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
                .presentationDetents([.fraction(0.75), .large])
                .presentationBackground(Color.platformSystemGroupedBackground)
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

/// The day at the top of the list, which the strip highlights.
///
/// Only the strip and the TVMaze loader observe it, so scrolling leaves the page's query alone.
@MainActor @Observable
final class AiringTimelineFocus {
    /// The highlighted day; nil means today.
    var day: Date?
}

/// Asks for TVMaze times around the focused day, once scrolling settles.
fileprivate struct AiringTimelineVisibleDaysLoader: View {
    let focus: AiringTimelineFocus
    let today: Date
    let calendar: Calendar

    var body: some View {
        let focusDay = focus.day ?? today
        Color.clear
            .task(id: focusDay) {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                let first = calendar.date(byAdding: .day, value: -1, to: focusDay)!
                let last = calendar.date(byAdding: .day, value: 8, to: focusDay)!
                await AiringTimelineStore.shared.setVisibleDays(first...last)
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

#if os(macOS)
    /// The Mac page's own title, with the coming week at a glance.
    fileprivate struct AiringTimelineMacHeader: View {
        let days: [AiringTimelineDay]
        let today: Date
        let calendar: Calendar

        var body: some View {
            let end = calendar.date(byAdding: .day, value: AiringTimelinePolicy.minimumForwardDays, to: today)!
            let week = days.filter { $0.date >= today && $0.date <= end }
            let shows = Set(week.flatMap(\.rows).map(\.seriesID)).count
            VStack(alignment: .leading, spacing: 4) {
                Text("Recently Airing")
                    .font(.largeTitle.bold())
                HStack(spacing: 6) {
                    Text("Next 7 Days")
                    Text(verbatim: "·")
                    // The range prints its ends as given: the last day's midnight, not the next one.
                    Text(today..<end, format: .interval.month().day())
                    Text(verbatim: "·")
                    Text("\(shows) anime")
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        }
    }
#endif
