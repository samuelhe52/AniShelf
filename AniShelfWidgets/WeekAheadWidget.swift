//
//  WeekAheadWidget.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/12.
//

import SwiftUI
import WidgetKit

struct WeekAheadWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: WidgetSnapshotKind.weekAhead.rawValue,
            intent: WidgetArtworkConfiguration.self, provider: UpNextProvider(weekAhead: true)
        ) { entry in
            WeekAheadView(entry: entry)
                .environment(\.widgetFullColorArtwork, entry.fullColorArtwork)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Week Ahead")
        .description("See how many episodes air each day over the next week.")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}

fileprivate struct WeekAheadView: View {
    let entry: UpNextEntry
    @Environment(\.widgetContentMargins) private var margins
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let days = entry.weekAhead
        Group {
            if days.isEmpty {
                WidgetEmptyState(
                    title: "Week Ahead", icon: "calendar", message: entry.emptyMessage, recovery: entry.emptyRecovery
                )
            } else {
                VStack(spacing: 6) {
                    if !textSize.isAccessibilitySize {
                        HStack {
                            Text("Week Ahead")
                                .font(.footnote.weight(.semibold))
                                .accessibilityAddTraits(.isHeader)
                            Spacer(minLength: 4)
                            if days.allSatisfy({ $0.count != nil }) {
                                let total = days.reduce(0) { $0 + ($1.count ?? 0) }
                                Text("Upcoming: \(total)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.blue)
                                    .widgetAccentable()
                            }
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 3)
                    }
                    HStack(spacing: 0) {
                        ForEach(days, id: \.date) { day in
                            WeekDayColumn(day: day, today: day.date == days.first?.date)
                        }
                    }
                }
                .privacySensitive()
            }
        }
        .padding(margins.forList(in: .systemMedium))
        .typesettingLanguage(WidgetTypesetting.language)
        .widgetURL(WidgetRoute.timeline.url)
        .redacted(reason: entry.presentation.redaction)
        .accessibilityHidden(entry.presentation == .placeholder)
    }
}

fileprivate struct WeekDayColumn: View {
    let day: WeekAheadDay
    let today: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let highlighted = today && renderingMode == .fullColor
        VStack(spacing: 3) {
            Text(day.date, format: .dateTime.weekday(.abbreviated))
                .font(.caption2.weight(today ? .bold : .medium))
                .foregroundStyle(today ? Color.blue : .secondary)
                .widgetAccentable(today)
            Text(day.date, format: .dateTime.day())
                .font(.footnote.weight(.bold))
                .foregroundStyle(highlighted ? (scheme == .dark ? Color.black : .white) : .primary)
                .padding(.horizontal, 6)
                .background {
                    if highlighted { Capsule().fill(.blue) }
                }
                .widgetAccentable(today)
            if !textSize.isAccessibilitySize {
                GeometryReader { bounds in
                    posterStack(in: bounds.size)
                }
                .accessibilityHidden(true)
            }
            if let count = day.count {
                ViewThatFits(in: .horizontal) {
                    Text("\(count) ep.")
                    Text(count, format: .number)
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(today ? Color.blue : .primary)
                .widgetAccentable(today)
            } else {
                Text(verbatim: "—")
                    .font(.caption2)
                    .accessibilityLabel("Schedule unavailable")
                    .widgetAccentable(today)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .lineLimit(1)
        .minimumScaleFactor(0.65)
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }

    private func posterStack(in size: CGSize) -> some View {
        let height = max(0, min(51, (size.width - 6) * 1.5, size.height - 10))
        return ZStack(alignment: .bottom) {
            ForEach(day.thumbnails.indices.reversed(), id: \.self) { index in
                WidgetArtwork(filename: day.thumbnails[index], width: height * 2 / 3, height: height)
                    .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(.background, lineWidth: 0.75) }
                    .scaleEffect(1 - CGFloat(index) * 0.055, anchor: .top)
                    .offset(y: -CGFloat(index) * 5)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .bottom)
    }
}
