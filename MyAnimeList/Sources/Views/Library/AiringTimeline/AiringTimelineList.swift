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
    let highlightedDay: Date
    let onSelect: (Date) -> Void

    /// Days fully on screen.
    @State private var visibleDays: [Date] = []

    var body: some View {
        ScrollViewReader { proxy in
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
            .scrollIndicators(.hidden)
            #if os(macOS)
                .scrollTargetBehavior(.viewAligned)
            #endif
            .fixedSize(horizontal: false, vertical: true)
            .onScrollTargetVisibilityChange(idType: Date.self, threshold: 0.9) { visible in
                visibleDays = visible
            }
            .onChange(of: highlightedDay, initial: true) { _, day in
                withAnimation(.snappy) { proxy.scrollTo(day, anchor: .center) }
            }
            .task(id: days.first) {
                // New days are not laid out until the next pass; a scroll in this one is lost.
                try? await Task.sleep(for: .milliseconds(50))
                proxy.scrollTo(highlightedDay, anchor: .center)
            }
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
        return VStack(spacing: 3) {
            Group {
                if startsMonth {
                    Text(day, format: .dateTime.month(.abbreviated))
                        .fontWeight(.semibold)
                        .foregroundStyle(.tint)
                } else {
                    Text(day, format: .dateTime.weekday(.abbreviated))
                }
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
                .fill(populated ? (day < today ? Color.secondary : Color.accentColor) : .clear)
                .frame(width: 4, height: 4)
        }
        .foregroundStyle(populated || active ? .primary : .secondary)
        .frame(minWidth: 42, minHeight: 48)
        .background {
            if active {
                RoundedRectangle(cornerRadius: 12).fill(.background)
            }
        }
        .contentShape(.rect)
    }
}

struct AiringTimelineList: View {
    let days: [AiringTimelineDay]
    let today: Date
    let isLoading: Bool
    let hasFailures: Bool
    let selection: AiringTimelineRow.ID?
    let scrollRequest: AiringTimelinePage.ScrollRequest?
    @Binding var highlightedDay: Date?
    let open: (AiringTimelineRow) -> Void
    let refresh: () async -> Void

    @State private var scrollDay: Date?
    @State private var handledScrollRequest: UUID?
    @State private var viewportHeight: CGFloat = 0

    var body: some View {
        ScrollView {
            if days.isEmpty {
                if isLoading {
                    AiringTimelineSkeleton()
                } else {
                    stateContent
                        .frame(maxWidth: .infinity, minHeight: viewportHeight)
                }
            } else {
                if hasFailures {
                    Label("Some airings couldn’t be loaded.", systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.top, 8)
                }
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(days) { day in
                        AiringTimelineDaySection(
                            day: day, today: today, isFirst: day.id == days.first?.id, selection: selection, open: open
                        )
                        .frame(
                            minHeight: day.id == days.last?.id ? max(0, viewportHeight - 10) : nil, alignment: .top
                        )
                        .id(day.id)
                    }
                }
                .scrollTargetLayout()
                #if os(macOS)
                    .padding(.horizontal, 24)
                #else
                    .padding(.horizontal)
                #endif
                .padding(.vertical, 10)
            }
        }
        .preferredNavigationBarScrollEdgeEffect()
        .onScrollGeometryChange(for: CGFloat.self, of: { $0.containerSize.height }) { _, height in
            viewportHeight = height
        }
        .scrollPosition(id: $scrollDay, anchor: .top)
        .onChange(of: days.map(\.date), initial: true) { _, dates in
            if let request = scrollRequest, request.id != handledScrollRequest, !dates.isEmpty {
                handleScrollRequest(request)
            } else if !dates.contains(scrollDay ?? .distantPast) {
                scroll(to: today, animated: false)
            }
        }
        .onChange(of: scrollRequest) { _, request in
            if let request, !isLoading { handleScrollRequest(request) }
        }
        .onChange(of: scrollDay) { _, day in
            if let day { highlightedDay = day }
        }
        #if os(iOS)
            // Its own task: SwiftUI can cancel the refreshable's when the refresh control ends.
            .refreshable { await Task { await refresh() }.value }
        #endif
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

    private func handleScrollRequest(_ request: AiringTimelinePage.ScrollRequest) {
        handledScrollRequest = request.id
        scroll(to: request.date, animated: true)
    }

    private func scroll(to date: Date, animated: Bool) {
        guard let day = days.first(where: { $0.date >= date }) else { return }
        highlightedDay = day.date
        withAnimation(animated ? .snappy : nil) { scrollDay = day.date }
    }
}

fileprivate struct AiringTimelineDaySection: View {
    @Environment(LibraryStore.self) private var library
    let day: AiringTimelineDay
    let today: Date
    let isFirst: Bool
    let selection: AiringTimelineRow.ID?
    let open: (AiringTimelineRow) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            #if os(macOS)
                if !isFirst {
                    Divider().padding(.bottom, 12)
                }
            #endif
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Group {
                    if day.date == today {
                        Text("Today")
                    } else {
                        Text(day.date, format: .dateTime.weekday(.wide))
                    }
                }
                .font(.headline)
                Text(day.date, format: .dateTime.month().day())
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                #if os(macOS)
                    Spacer(minLength: 8)
                    Text("\(day.rows.count) episodes")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                #endif
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            VStack(spacing: 0) {
                ForEach(day.rows) { row in
                    if let entry = library.repository.existingEntry(identity: row.entryID) {
                        AiringTimelineListRow(
                            row: row, entry: entry, isSelected: row.id == selection, open: { open(row) }
                        )
                    }
                }
            }
        }
    }
}

fileprivate struct AiringTimelineListRow: View {
    let row: AiringTimelineRow
    let entry: AnimeEntry
    let isSelected: Bool
    let open: () -> Void

    private var hasReminder: Bool {
        AiringReminderCoordinator.shared.snapshot.subscription(for: entry.libraryIdentity.rawID) != nil
    }

    var body: some View {
        Button(action: open) {
            HStack(spacing: 9) {
                Group {
                    if let time = row.kind.exactTime {
                        Text(time, format: .dateTime.hour().minute())
                            .transition(.blurReplace)
                    } else if row.isTimePending {
                        ProgressView()
                            .controlSize(.mini)
                            .transition(.blurReplace)
                    } else {
                        Text(verbatim: "—")
                            .accessibilityHidden(true)
                            .transition(.blurReplace)
                    }
                }
                .lineLimit(1)
                .foregroundStyle(.secondary)
                .airingTimelineTimeColumn()
                .font(.caption.weight(.semibold).monospacedDigit())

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
                        }
                    }
                    HStack(spacing: 6) {
                        if let number = row.episode?.episodeNumber {
                            Text("Episode \(number)")
                        }
                        switch row.kind {
                        case .exact(_, _, .disagrees):
                            Text("Time Unverified").foregroundStyle(.orange)
                        case .exact(_, let time, _):
                            if time <= .now { Text("Aired") }
                        case .expected:
                            Text("Expected")
                        case .aired:
                            Text("Aired")
                        }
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
            .padding(.vertical, 6)
            .padding(.trailing, 8)
            .contentShape(.rect)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(0.13))
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var dot: some View {
        switch row.kind {
        case .exact(_, let time, _) where time <= .now:
            Circle().fill(.tertiary)
        case .exact:
            Circle().fill(Color.accentColor)
        case .expected:
            Circle().stroke(.secondary, style: StrokeStyle(lineWidth: 1, dash: [2, 1.5]))
        case .aired:
            Circle().fill(.tertiary)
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
                                .font(.caption.weight(.semibold).monospacedDigit())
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
