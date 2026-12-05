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

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 4) {
                    ForEach(days, id: \.self) { day in
                        Button {
                            onSelect(day)
                        } label: {
                            dayCell(day)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(day, format: .dateTime.weekday(.wide).month().day()))
                        .accessibilityAddTraits(day == highlightedDay ? .isSelected : [])
                        .id(day)
                    }
                }
                .padding(6)
            }
            .scrollIndicators(.hidden)
            .fixedSize(horizontal: false, vertical: true)
            .onChange(of: highlightedDay, initial: true) { _, day in
                withAnimation(.snappy) { proxy.scrollTo(day, anchor: .center) }
            }
            .onChange(of: days.first) {
                proxy.scrollTo(highlightedDay, anchor: .center)
            }
        }
        .background(.regularMaterial, in: .rect(cornerRadius: 18))
    }

    private func dayCell(_ day: Date) -> some View {
        let active = day == highlightedDay
        let populated = populatedDays.contains(day)

        let startsMonth = Calendar.current.component(.day, from: day) == 1 || day == days.first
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
            Text(day, format: .dateTime.day())
                .font(.subheadline.weight(.semibold))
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
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(days) { day in
                        AiringTimelineDaySection(day: day, today: today, selection: selection, open: open)
                            .frame(
                                minHeight: day.id == days.last?.id ? max(0, viewportHeight - 10) : nil, alignment: .top
                            )
                            .id(day.id)
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal)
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
            .refreshable { await refresh() }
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
    let selection: AiringTimelineRow.ID?
    let open: (AiringTimelineRow) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                if day.date == today {
                    Text("Today").font(.headline)
                    Text(day.date, format: .dateTime.weekday(.abbreviated).month().day())
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Text(day.date, format: .dateTime.weekday(.wide).month().day())
                        .font(.headline)
                }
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
            .background(alignment: .leading) {
                Capsule()
                    .fill(.quaternary)
                    .frame(width: 1)
                    .padding(.leading, 74)
                    .padding(.vertical, 18)
            }
        }
    }
}

fileprivate struct AiringTimelineListRow: View {
    let row: AiringTimelineRow
    let entry: AnimeEntry
    let isSelected: Bool
    let open: () -> Void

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
                .font(.caption.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .foregroundStyle(.secondary)
                .frame(width: 61, alignment: .trailing)

                dot
                    .frame(width: 9, height: 9)
                    .background(.background, in: Circle())
                    .accessibilityHidden(true)
                AiringTimelinePoster(entry: entry, width: 36, height: 51)

                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.displayName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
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
                    .font(.caption)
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
            .padding(.vertical, 7)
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
        VStack(alignment: .leading, spacing: 18) {
            ForEach([3, 2], id: \.self) { count in
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: "Wednesday, December 10").font(.headline)
                    ForEach(0..<count, id: \.self) { _ in
                        HStack(spacing: 9) {
                            Text(verbatim: "00:00")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .frame(width: 61, alignment: .trailing)
                            Circle().fill(.quaternary).frame(width: 9, height: 9)
                            RoundedRectangle(cornerRadius: 6).fill(.quaternary).frame(width: 36, height: 51)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: "Placeholder anime title").font(.subheadline.weight(.semibold))
                                Text(verbatim: "Episode 10").font(.caption)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 7)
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
