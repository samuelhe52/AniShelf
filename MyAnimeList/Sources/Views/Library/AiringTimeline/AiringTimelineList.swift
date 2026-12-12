//
//  AiringTimelineList.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/5.
//

import DataProvider
import SwiftUI

struct AiringTimelineDayStrip: View {
    let days: [Date]
    let today: Date
    let populatedDays: Set<Date>
    let focus: AiringTimelineFocus
    let onSelect: (Date) -> Void
    /// Whether the host's inspector column shows. Toggling it resizes the strip, with an animation.
    var isInspectorPresented = false

    private var highlightedDay: Date { focus.day ?? today }

    /// Days fully on screen.
    @State private var visibleDays: [Date] = []
    @State private var position = ScrollPosition(idType: Date.self)
    /// The inspector state at the strip's last width. A different one means the width change
    /// is the inspector's resize.
    @State private var inspectorStateAtWidth = false

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 4) {
                ForEach(days, id: \.self) { day in
                    Button {
                        onSelect(day)
                    } label: {
                        dayCell(day)
                            #if os(macOS)
                                // A week fills the strip on the Mac's wider page.
                                .containerRelativeFrame(.horizontal, count: 7, spacing: 4)
                            #endif
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(day, format: .dateTime.weekday(.wide).month().day()))
                    .accessibilityAddTraits(day == highlightedDay ? .isSelected : [])
                    .id(day)
                }
            }
            .scrollTargetLayout()
            .padding(6)
        }
        // `.hidden` still shows the bar on a Mac with a mouse or "Show scroll bars: Always".
        .scrollIndicators(.never)
        #if os(macOS)
            .scrollTargetBehavior(.viewAligned)
        #endif
        .fixedSize(horizontal: false, vertical: true)
        .onScrollTargetVisibilityChange(idType: Date.self, threshold: 0.9) { visible in
            visibleDays = visible
        }
        .scrollPosition($position, anchor: .center)
        .onChange(of: days.first) {
            // Days added in front keep the scroll offset, which then shows the range's start; the
            // strip goes back to the highlighted day in the same update. Not to the days it last
            // saw: the range grows several times as shows load, and once those were already the
            // front ones, the strip stayed months back.
            guard days.contains(highlightedDay) else { return }
            position.scrollTo(id: highlightedDay, anchor: .center)
        }
        // A window resize keeps the offset from the leading edge, which can leave the
        // highlighted day at an end or off the strip.
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { _, _ in
            let animatesResize = inspectorStateAtWidth != isInspectorPresented
            inspectorStateAtWidth = isInspectorPresented
            guard days.contains(highlightedDay) else { return }
            guard animatesResize else {
                position.scrollTo(id: highlightedDay, anchor: .center)
                return
            }
            // Scrolled in the animated resize's own update, the day ended off centre. Scrolled
            // once the new width is laid out, it moves along with the resize.
            let day = highlightedDay
            Task { @MainActor in
                withAnimation(.smooth(duration: 0.3)) { position.scrollTo(id: day, anchor: .center) }
            }
        }
        .onAppear { inspectorStateAtWidth = isInspectorPresented }
        .onChange(of: highlightedDay, initial: true) { old, day in
            guard old != day, !visibleDays.isEmpty else {
                position.scrollTo(id: day, anchor: .center)
                return
            }
            // The strip follows the list a week at a time: it moves only when the highlighted day
            // leaves it, and then shows the days that follow it, or that lead up to it.
            guard !visibleDays.contains(day) else { return }
            let anchor: UnitPoint = day > visibleDays.max()! ? .leading : .trailing
            withAnimation(.snappy) { position.scrollTo(id: day, anchor: anchor) }
        }
        .background(.regularMaterial, in: .rect(cornerRadius: 18))
    }

    private func dayCell(_ day: Date) -> some View {
        let active = day == highlightedDay
        let populated = populatedDays.contains(day)

        // The first day fully on screen names the month, so a strip scrolled mid-month still says
        // which; a cut-off first of the month does not.
        let firstVisible = visibleDays.min() ?? days.first
        let startsMonth =
            day == firstVisible
            || (Calendar.current.component(.day, from: day) == 1 && visibleDays.contains(day))
        // Each part fades in place: these change in the same updates that add days or scroll the
        // strip, where an animation keyed on a value also slid them from their old places.
        return VStack(spacing: 3) {
            ZStack {
                Text(day, format: .dateTime.month(.abbreviated))
                    .fontWeight(.semibold)
                    .foregroundStyle(.tint)
                    .animation(.smooth(duration: 0.25)) { $0.opacity(startsMonth ? 1 : 0) }
                Text(day, format: .dateTime.weekday(.abbreviated))
                    .animation(.smooth(duration: 0.25)) { $0.opacity(startsMonth ? 0 : 1) }
            }
            .font(.caption2)
            .lineLimit(1)
            // The number alone: the day format adds "日" in Chinese and Japanese.
            Text(Calendar.current.component(.day, from: day), format: .number)
                #if os(macOS)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(day == today && !active ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                #else
                    .font(.subheadline.weight(.semibold))
                #endif
            Circle()
                .fill(day < today ? Color.secondary : Color.accentColor)
                .frame(width: 4, height: 4)
                .animation(.smooth) { $0.opacity(populated ? 1 : 0) }
        }
        .animation(.snappy) { $0.foregroundStyle(populated || active ? .primary : .secondary) }
        .frame(minWidth: 42, minHeight: 48)
        .background {
            RoundedRectangle(cornerRadius: 12).fill(.background)
                .animation(.snappy) { $0.opacity(active ? 1 : 0) }
        }
        .contentShape(.rect)
    }
}

struct AiringTimelineList: View {
    let days: [AiringTimelineDay]
    let entries: [LibraryEntryIdentity: AnimeEntry]
    let today: Date
    /// The first day shown until the reader asks for earlier ones.
    let firstDay: Date
    let calendar: Calendar
    let isLoading: Bool
    let hasFailures: Bool
    let selection: AiringTimelineRow.ID?
    /// Whether rows mark the selection and a press: only beside an inspector column, as a sheet
    /// covers the list.
    let highlightsRows: Bool
    let scrollRequest: AiringTimelinePage.ScrollRequest?
    let focus: AiringTimelineFocus
    let open: (AiringTimelineRow) -> Void
    let refresh: () async -> Void

    @State private var isPlaced = false

    var body: some View {
        ZStack(alignment: .top) {
            if !days.isEmpty {
                AiringTimelineSchedule(
                    days: days, entries: entries, today: today, firstDay: firstDay, calendar: calendar,
                    selection: selection, highlightsRows: highlightsRows, scrollRequest: scrollRequest,
                    focus: focus, isPlaced: $isPlaced,
                    open: open, refresh: refresh
                )
                // Floats over the schedule's bottom, clear of Show Earlier Days at the top. The
                // animation sits on the overlay so it reaches only the notice.
                .overlay(alignment: .bottom) {
                    ZStack {
                        if hasFailures {
                            failureNotice
                                .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .bottom)))
                        }
                    }
                    .animation(.smooth(duration: 0.3), value: hasFailures)
                }
                .opacity(isPlaced ? 1 : 0)
                .allowsHitTesting(isPlaced)
                .accessibilityHidden(!isPlaced)
            } else if !isLoading {
                stateContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if isLoading || (!days.isEmpty && !isPlaced) {
                AiringTimelineSkeleton()
                    .transition(.opacity)
            }
        }
        // Top-aligned: centered, the skeleton moved up when the full-height list joined it.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: days.isEmpty) { _, isEmpty in
            if isEmpty { isPlaced = false }
        }
    }

    private var failureNotice: some View {
        Button {
            Task { await refresh() }
        } label: {
            Label("Some airings couldn’t be loaded.", systemImage: "exclamationmark.triangle")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .padding(.bottom, 12)
        .accessibilityHint(Text("Try Again"))
    }

    @ViewBuilder
    private var stateContent: some View {
        if hasFailures {
            ContentUnavailableView {
                Label("Couldn’t Load Airing Schedule", systemImage: "wifi.exclamationmark")
            } actions: {
                Button("Try Again") { Task { await refresh() } }
            }
        } else {
            ContentUnavailableView("No Episodes in This Range", systemImage: "calendar.badge.clock")
        }
    }
}

fileprivate enum AiringTimelineListItem: Identifiable {
    enum ID: Hashable, Sendable {
        /// The "Show Earlier Days" row, first while earlier days remain.
        case earlier
        case header(Date)
        case episode(AiringTimelineRow.ID)
    }

    case earlier
    case header(day: Date, count: Int, isFirst: Bool)
    case episode(AiringTimelineRow, AnimeEntry)

    var id: ID {
        switch self {
        case .earlier: .earlier
        case .header(let day, _, _): .header(day)
        case .episode(let row, _): .episode(row.id)
        }
    }
}

/// The schedule from yesterday on. Earlier days come in only when the reader asks, so nothing
/// above the top changes while the schedule loads and updates animate: a scroll view keeps its
/// place through a change above the top only without an animation.
fileprivate struct AiringTimelineSchedule: View {
    #if os(iOS)
        @Environment(LibraryBrowseScope.self) private var browseScope
    #endif

    let days: [AiringTimelineDay]
    let entries: [LibraryEntryIdentity: AnimeEntry]
    let today: Date
    let firstDay: Date
    let calendar: Calendar
    let selection: AiringTimelineRow.ID?
    let highlightsRows: Bool
    let scrollRequest: AiringTimelinePage.ScrollRequest?
    let focus: AiringTimelineFocus
    @Binding var isPlaced: Bool
    let open: (AiringTimelineRow) -> Void
    let refresh: () async -> Void

    @State private var position = ScrollPosition(idType: AiringTimelineListItem.ID.self)
    @State private var followsScroll = false
    /// The first day in the list once the reader has asked for earlier ones.
    @State private var shownFrom: Date?
    @State private var isLoadingHistory = false
    /// The list fades out while history comes in and it moves to it.
    @State private var isSwappingHistory = false

    /// Days the reader asks for come in two weeks at a time: inserting all of the history took
    /// SwiftUI about 150 ms.
    private static let historyPage = 14

    private var start: Date { shownFrom ?? firstDay }

    private var items: [AiringTimelineListItem] {
        var items: [AiringTimelineListItem] = []
        func append(_ day: AiringTimelineDay) {
            items.append(.header(day: day.date, count: day.rows.count, isFirst: items.isEmpty))
            for row in day.rows {
                guard let entry = entries[row.entryID] else { continue }
                items.append(.episode(row, entry))
            }
        }
        let start = start
        if days.contains(where: { $0.date < start }) { items.append(.earlier) }
        days.filter { $0.date >= start }.forEach(append)
        return items
    }

    private var visibleDay: Date? {
        switch position.viewID(type: AiringTimelineListItem.ID.self) {
        case .header(let day): day
        case .episode(let id): days.first { $0.rows.contains { $0.id == id } }?.date
        case .earlier, nil: nil
        }
    }

    var body: some View {
        GeometryReader { viewport in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: 0) {
                            switch item {
                            case .earlier:
                                earlierRow
                            case .header(let day, let count, let isFirst):
                                dayHeader(day, count: count, isFirst: isFirst)
                            case .episode(let row, let entry):
                                AiringTimelineListRow(
                                    row: row, entry: entry, isSelected: row.id == selection,
                                    highlights: highlightsRows, open: open
                                )
                                .equatable()
                            }
                        }
                    }
                }
                .scrollTargetLayout()
                #if os(macOS)
                    .padding(.horizontal, 24)
                #else
                    .padding(.horizontal)
                #endif
                .padding(.bottom, 10)
                #if os(macOS)
                    // Room for the last header to reach the top (see the content margin below).
                    Color.clear
                        .frame(height: max(0, viewport.size.height - 60))
                        .accessibilityHidden(true)
                #endif
            }
            .opacity(isSwappingHistory ? 0 : 1)
            .preferredNavigationBarScrollEdgeEffect()
            #if os(iOS)
                // Allow the last header to reach the top without making it a viewport-sized item.
                // On the Mac, this margin stopped clicks from reaching the rows, so the space there
                // is a view after the rows.
                .contentMargins(.bottom, max(0, viewport.size.height - 60), for: .scrollContent)
            #endif
            .scrollPosition($position, anchor: .top)
            // The schedule opens at its top; it fades in once it has a layout.
            .onScrollGeometryChange(for: Bool.self, of: { $0.contentSize.height > 0 }) { _, hasContent in
                guard hasContent, !isPlaced else { return }
                withAnimation(.easeInOut(duration: 0.3)) { isPlaced = true }
            }
            // A widget can select an episode before the schedule has its first layout.
            .onChange(of: !isPlaced && scrollRequest?.episode != nil ? nil : scrollRequest) { _, request in
                guard isPlaced, let request else { return }
                if let episode = request.episode {
                    if request.date < start { shownFrom = request.date }
                    followsScroll = false
                    focus.day = request.date
                    position.scrollTo(id: AiringTimelineListItem.ID.episode(episode), anchor: .center)
                } else if request.date < start {
                    showHistory(scrollingTo: request.date)
                } else {
                    scroll(to: request.date)
                }
            }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { followsScroll = true }
            }
            .onChange(of: visibleDay) { _, day in
                if followsScroll, let day { focus.day = day }
            }
            #if os(iOS)
                // Automatic offset adjustments can snap the list to rest before the native
                // refresh inset retracts. Explicit history and date jumps use ScrollPosition.
                .transaction { $0.scrollContentOffsetAdjustmentBehavior = .disabled }
                .onChange(of: isLoadingHistory) { _, loading in
                    browseScope.timelineIsLoadingHistory = loading
                }
                .onDisappear { browseScope.timelineIsLoadingHistory = false }
                .refreshable {
                    // Await the work so the system control stays visible. SwiftUI may cancel its
                    // task if the control leaves the hierarchy, so the refresh owns its own task.
                    await Task { @MainActor in
                        browseScope.timelineIsRefreshingFromPull = true
                        defer { browseScope.timelineIsRefreshingFromPull = false }
                        await refresh()
                    }.value
                }
            #endif
        }
    }

    /// Quiet on purpose: a footnote, not a call to action.
    private var earlierRow: some View {
        Button {
            showHistory(scrollingTo: nil)
        } label: {
            ZStack {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.up")
                        .imageScale(.small)
                    Text("Show Earlier Days")
                }
                .animation(.smooth(duration: 0.2)) { $0.opacity(isLoadingHistory ? 0 : 1) }
                ProgressView()
                    .controlSize(.small)
                    .animation(.smooth(duration: 0.2)) { $0.opacity(isLoadingHistory ? 1 : 0) }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 28)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isLoadingHistory)
        .accessibilityLabel("Show Earlier Days")
        .accessibilityValue(isLoadingHistory ? Text("Loading airing schedule…") : Text(verbatim: ""))
        .padding(.top, 8)
    }

    /// Shows two more weeks (more past a gap), or the days from a week before `target`, and moves to the latest
    /// of them or to `target`. Their TVMaze times load first, so they come in complete.
    private func showHistory(scrollingTo target: Date?) {
        let start = start
        guard !isLoadingHistory, let latest = days.last(where: { $0.date < start })?.date else { return }
        isLoadingHistory = true
        let newStart =
            target.map { calendar.date(byAdding: .day, value: -7, to: $0)! }
            // Past a gap, far enough back to show the latest earlier airing.
            ?? min(
                calendar.date(byAdding: .day, value: -Self.historyPage, to: start)!,
                calendar.date(byAdding: .day, value: -7, to: latest)!
            )
        let destination = target ?? latest
        let range =
            calendar.date(byAdding: .day, value: -1, to: destination)!...calendar.date(
                byAdding: .day, value: 8, to: destination)!
        Task {
            await AiringTimelineStore.shared.setVisibleDays(range)
            // Days added above the top move the list unless they land without an animation, and
            // an animated scroll to them in the same frame moved it anyway. So the list fades out,
            // takes the days and moves to them unseen, then fades back in.
            withAnimation(.easeIn(duration: 0.15)) {
                isSwappingHistory = true
            } completion: {
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    isLoadingHistory = false
                    shownFrom = newStart
                    scroll(to: destination, animated: false, from: newStart)
                }
                withAnimation(.easeOut(duration: 0.2)) { isSwappingHistory = false }
            }
        }
    }

    private func scroll(to date: Date, animated: Bool = true, from start: Date? = nil) {
        let start = start ?? self.start
        let shown = days.filter { $0.date >= start }
        guard let day = shown.first(where: { $0.date >= date }) ?? shown.last else { return }
        followsScroll = false
        focus.day = day.date
        let id = AiringTimelineListItem.ID.header(day.date)
        if animated {
            withAnimation(.snappy) { position.scrollTo(id: id, anchor: .top) }
        } else {
            position.scrollTo(id: id, anchor: .top)
        }
    }

    private func dayHeader(_ day: Date, count: Int, isFirst: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            #if os(macOS)
                if !isFirst {
                    Divider().padding(.bottom, 12)
                }
            #endif
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Group {
                    if day == today {
                        Text("Today")
                    } else {
                        Text(day, format: .dateTime.weekday(.wide))
                    }
                }
                .font(.headline)
                Text(day, format: .dateTime.month().day())
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                #if os(macOS)
                    Spacer(minLength: 8)
                    Text("\(count) episodes")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                #endif
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            #if os(macOS)
                // Clears the selected row's highlight.
                .padding(.bottom, 6)
            #else
                .padding(.bottom, 2)
            #endif
        }
        .padding(.top, isFirst ? 10 : 16)
    }
}

fileprivate struct AiringTimelineListRow: View, @MainActor Equatable {
    let row: AiringTimelineRow
    let entry: AnimeEntry
    let isSelected: Bool
    let highlights: Bool
    let open: (AiringTimelineRow) -> Void
    /// Moves on when an upcoming exact time passes, so the dot and status turn to aired while the
    /// list stays open, as the episode card does.
    @State private var now = Date.now

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.row == rhs.row && lhs.entry === rhs.entry && lhs.isSelected == rhs.isSelected
            && lhs.highlights == rhs.highlights
    }

    private var hasReminder: Bool {
        AiringReminderCoordinator.shared.snapshot.subscription(for: entry.libraryIdentity.rawID) != nil
    }

    var body: some View {
        Button {
            open(row)
        } label: {
            HStack(spacing: 9) {
                // Every state stays in the row and fades: a view removed while its row moves
                // is drawn where the row lands, ahead of it.
                let time = row.kind.exactTime
                ZStack(alignment: .trailing) {
                    Text(time ?? AiringTimelineTimeTemplate.date, format: .dateTime.hour().minute())
                        .contentTransition(.opacity)
                        .animation(.smooth(duration: 0.25)) { $0.airingTimelineShown(time != nil) }
                        .animation(.smooth(duration: 0.25), value: time)
                    ProgressView()
                        .controlSize(.mini)
                        .animation(.smooth(duration: 0.25)) { $0.airingTimelineShown(time == nil && row.isTimePending) }
                    Text(verbatim: "—")
                        .animation(.smooth(duration: 0.25)) {
                            $0.airingTimelineShown(time == nil && !row.isTimePending)
                        }
                        .accessibilityHidden(true)
                }
                .lineLimit(1)
                .foregroundStyle(.secondary)
                .airingTimelineTimeColumn()
                .font(.caption.weight(.medium).monospacedDigit())

                dot
                    .frame(width: 9, height: 9)
                    .background(.background, in: Circle())
                    .accessibilityHidden(true)
                #if os(macOS)
                    AiringTimelinePoster(entry: entry, width: 44, height: 62)
                #else
                    AiringTimelinePoster(entry: entry, width: 36, height: 51)
                #endif

                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(entry.displayName)
                            #if os(macOS)
                                .font(.body.weight(.semibold))
                            #else
                                .font(.subheadline.weight(.semibold))
                            #endif
                            .lineLimit(2)
                        if hasReminder {
                            Image(systemName: "bell.fill")
                                .font(.caption2)
                                .foregroundStyle(.tint)
                                .accessibilityLabel(EntryDetailL10n.notifications)
                                .transition(.symbolEffect)
                        }
                    }
                    // Reminders change in an async call, which carries no animation.
                    .animation(.smooth(duration: 0.25), value: hasReminder)
                    HStack(spacing: 6) {
                        if let number = row.episode?.episodeNumber {
                            Text("Episode \(number)")
                        }
                        // One text whose words change, never one that comes or goes (see above).
                        (status.map { Text($0) } ?? Text(verbatim: ""))
                            .foregroundStyle(isUnverified ? Color.orange : Color.secondary)
                            .contentTransition(.opacity)
                            .animation(.smooth(duration: 0.25), value: status)
                    }
                    #if os(macOS)
                        .font(.subheadline)
                    #else
                        .font(.caption)
                    #endif
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                #if os(iOS)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                #endif
            }
            #if os(macOS)
                .padding(.vertical, 7)
            #else
                .padding(.vertical, 6)
                .padding(.trailing, 8)
            #endif
            .contentShape(.rect)
        }
        .buttonStyle(AiringTimelineRowButtonStyle(isSelected: isSelected, highlights: highlights))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .task(id: row.kind.exactTime) {
            now = .now
            guard let time = row.kind.exactTime, time > now else { return }
            try? await Task.sleep(for: .seconds(time.timeIntervalSinceNow))
            guard !Task.isCancelled else { return }
            now = max(.now, time)
        }
    }

    private var isUnverified: Bool {
        if case .exact(_, _, .disagrees) = row.kind { true } else { false }
    }

    private var status: LocalizedStringResource? {
        switch row.kind {
        case .exact(_, _, .disagrees): "Time Unverified"
        case .exact(_, let time, _): time <= now ? "Aired" : nil
        case .expected: "Expected"
        case .aired: "Aired"
        }
    }

    private var dot: some View {
        let upcoming = row.kind.exactTime.map { $0 > now } ?? false
        let expected = if case .expected = row.kind { true } else { false }
        return ZStack {
            Circle().fill(.tertiary)
                .animation(.smooth(duration: 0.25)) { $0.opacity(!upcoming && !expected ? 1 : 0) }
            Circle().fill(Color.accentColor)
                .animation(.smooth(duration: 0.25)) { $0.opacity(upcoming ? 1 : 0) }
            Circle()
                .stroke(.secondary, style: StrokeStyle(lineWidth: 1, dash: [2, 1.5]))
                .animation(.smooth(duration: 0.25)) { $0.opacity(expected ? 1 : 0) }
        }
    }
}

/// Highlights the row the inspector shows, and a row while it is pressed; the iOS sheet selects
/// none. The plain style dimmed a pressed row and faded it back in, which flashed the row that
/// took the selection.
fileprivate struct AiringTimelineRowButtonStyle: ButtonStyle {
    let isSelected: Bool
    let highlights: Bool

    func makeBody(configuration: Configuration) -> some View {
        let showsHighlight = highlights && (isSelected || configuration.isPressed)
        return configuration.label
            .background {
                // Outset sideways, as far on both sides, so the time and the day count stay in
                // line with the day headers.
                if showsHighlight {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.accentColor.opacity(0.13))
                        .padding(.horizontal, -10)
                }
            }
    }
}

struct AiringTimelinePoster: View {
    let entry: AnimeEntry
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        KFImageView(
            image: TMDbImage(path: entry.selectedPosterPath, variant: .posterThumbnail),
            diskCacheExpiration: .longTerm
        )
        .scaledToFill()
        .frame(width: width, height: height)
        .clipShape(.rect(cornerRadius: 6))
        .accessibilityHidden(true)
    }
}

/// Placeholder rows for the first load, before any record exists.
fileprivate struct AiringTimelineSkeleton: View {
    /// A disk-cache hit lands within a frame or two; the skeleton waits so it does not flash.
    @State private var isShown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach([3, 2], id: \.self) { count in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "Wednesday December 10").font(.headline)
                    ForEach(0..<count, id: \.self) { _ in
                        HStack(spacing: 9) {
                            Text(verbatim: "00:00")
                                .airingTimelineTimeColumn()
                                .font(.caption.weight(.medium).monospacedDigit())
                            Circle().fill(.quaternary).frame(width: 9, height: 9)
                            RoundedRectangle(cornerRadius: 6).fill(.quaternary).frame(width: 36, height: 51)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: "Placeholder anime title").font(.subheadline.weight(.semibold))
                                Text(verbatim: "Episode 10").font(.caption)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 6)
                    }
                }
            }
        }
        .redacted(reason: .placeholder)
        .phaseAnimator([1.0, 0.45]) { content, opacity in
            content.opacity(opacity)
        } animation: { _ in
            .easeInOut(duration: 0.9)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal)
        .padding(.vertical, 10)
        .opacity(isShown ? 1 : 0)
        .task {
            try? await Task.sleep(for: .milliseconds(200))
            withAnimation(.easeIn(duration: 0.25)) { isShown = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading airing schedule…")
    }
}

extension View {
    /// One state of a row's part: it stays in the layout and blurs in or out.
    fileprivate func airingTimelineShown(_ isShown: Bool) -> some View {
        opacity(isShown ? 1 : 0)
            .blur(radius: isShown ? 0 : 3)
            .accessibilityHidden(!isShown)
    }

    /// The row's time column: as wide as the locale's widest time ("22:58", "10:58 PM"), so the
    /// rows line up and a 12-hour time is never cut. Set the font outside, for both texts.
    fileprivate func airingTimelineTimeColumn() -> some View {
        ZStack(alignment: .trailing) {
            Text(AiringTimelineTimeTemplate.date, format: .dateTime.hour().minute())
                .lineLimit(1)
                .hidden()
                .accessibilityHidden(true)
            self
        }
    }
}

fileprivate enum AiringTimelineTimeTemplate {
    static let date = Calendar.current.date(bySettingHour: 22, minute: 58, second: 0, of: .now) ?? .now
}
