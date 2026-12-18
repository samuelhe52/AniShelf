//
//  UpNextWidgetView.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

import SwiftUI
import WidgetKit

extension UpNextWidgetRow {
    fileprivate var airingNumber: AiringEpisodeNumber? {
        AiringEpisodeNumber(
            season: episode.seasonNumber, episode: episode.episodeNumber,
            showsFirstSeason: showsFirstSeason ?? false
        )
    }
}

struct UpNextWidgetView: View {
    @Environment(\.widgetFamily) private var family
    #if os(iOS)
        @Environment(\.locale) private var locale
        @Environment(\.dynamicTypeSize) private var textSize
    #endif
    @Environment(\.widgetContentMargins) private var margins
    let entry: UpNextEntry

    var body: some View {
        let rows = entry.usesCounts ? [] : entry.rows
        Group {
            switch family {
            #if os(iOS)
                case .accessoryInline:
                    if let row = rows.first {
                        Text("\(accessoryTime(for: row)) · \(row.title)")
                            .privacySensitive()
                    } else {
                        Text(entry.emptyMessage)
                    }
                case .accessoryRectangular:
                    rectangular(rows.first)
                case .accessoryCircular:
                    circular
            #endif
            default:
                UpNextHomeView(entry: entry, rows: rows)
            }
        }
        .padding(family == .systemSmall ? EdgeInsets() : margins.forList(in: family))
        .typesettingLanguage(WidgetTypesetting.language)
        .widgetURL(route(to: rows.first).url)
        .redacted(reason: entry.presentation.redaction)
        .accessibilityHidden(entry.presentation == .placeholder)
    }

    private func route(to first: UpNextWidgetRow?) -> WidgetRoute {
        switch family {
        case .systemMedium, .systemLarge:
            return .timeline
        default:
            return first.map { .episode($0.episode) } ?? .timeline
        }
    }

    #if os(iOS)
        private func rectangular(_ row: UpNextWidgetRow?) -> some View {
            VStack(alignment: .leading, spacing: 2) {
                if let row {
                    Text(verbatim: row.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(textSize.isAccessibilitySize ? 1 : 2)
                        .minimumScaleFactor(textSize.isAccessibilitySize ? 0.75 : 1)
                        .layoutPriority(1)
                    let time = accessoryTime(for: row)
                    EpisodeWithTime(row: row, time: Text(verbatim: time), minimumScale: 0.75)
                        .font(.caption2.weight(.medium))
                        .lineLimit(1)
                } else {
                    Text(entry.emptyMessage)
                        .font(.headline)
                        .minimumScaleFactor(0.75)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .privacySensitive(row != nil)
        }

        private var circular: some View {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    if let count = entry.weekAhead.first?.count {
                        Text(count, format: .number)
                            .font(.title2.weight(.semibold).monospacedDigit())
                            .accessibilityLabel("Episodes remaining today")
                            .accessibilityValue(Text(count, format: .number))
                    } else {
                        Text(verbatim: "—")
                            .font(.title2.weight(.semibold))
                            .accessibilityLabel(Text(entry.emptyMessage))
                    }
                    if !textSize.isAccessibilitySize {
                        Text("Today")
                            .font(.caption2.weight(.medium))
                            .accessibilityHidden(true)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            }
        }

        private func accessoryTime(for row: UpNextWidgetRow) -> String {
            row.formattedLockScreenTime(relativeTo: entry.date, calendar: entry.calendar, locale: locale)
        }
    #endif
}

/// A narrow widget may omit the number, but must never turn season two into a bare episode.
fileprivate struct EpisodeWithTime: View {
    let row: UpNextWidgetRow
    let time: Text
    let minimumScale: CGFloat

    var body: some View {
        ViewThatFits(in: .horizontal) {
            if let number = row.airingNumber {
                pair(number.listLabel)
                if number.hasCompactFallback {
                    pair(number.compactLabel())
                }
            }
            time.minimumScaleFactor(minimumScale)
        }
    }

    /// One Text, so the number and time scale together. The en space stands in for layout spacing.
    private func pair(_ label: Text) -> some View {
        ScalableLabel(minimumScale: minimumScale) {
            (label + Text(verbatim: "\u{2002}") + time).minimumScaleFactor(minimumScale)
        }
    }
}

/// ViewThatFits measures a Text at its ideal width before `minimumScaleFactor` can shrink it.
/// Report the scaled-down width as the minimum so a label that fits once scaled is chosen.
fileprivate struct ScalableLabel: Layout {
    let minimumScale: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let label = subviews.first else { return .zero }
        let idealWidth = label.sizeThatFits(.unspecified).width
        let minimumWidth = ceil(idealWidth * minimumScale)
        let width = max(minimumWidth, min(idealWidth, proposal.width ?? minimumWidth))
        let size = label.sizeThatFits(ProposedViewSize(width: width, height: proposal.height))
        return CGSize(width: max(size.width, minimumWidth), height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(
            at: bounds.origin, anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
    }
}

fileprivate struct UpNextHomeView: View {
    let entry: UpNextEntry
    let rows: [UpNextWidgetRow]
    @Environment(\.widgetFamily) private var family
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.widgetContentMargins) private var margins

    var body: some View {
        let large = family == .systemLarge
        let accessible = textSize.isAccessibilitySize
        if let first = rows.first, family == .systemSmall {
            NextEpisodeSpotlight(row: first, entry: entry)
                .privacySensitive()
        } else if !rows.isEmpty {
            VStack(alignment: .leading, spacing: large ? 9 : 7) {
                if !accessible || large {
                    WidgetHeading(title: "Up Next", icon: "calendar")
                }
                GeometryReader { geometry in
                    let limit = min(rows.count, accessible ? (large ? 3 : 2) : (large ? 6 : 3))
                    ViewThatFits(in: .vertical) {
                        ForEach((1...limit).reversed(), id: \.self) { count in
                            ScheduleList(
                                rows: rows.prefix(count), entry: entry, large: large,
                                single: rows.count == 1, width: geometry.size.width
                            )
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            WidgetEmptyState(
                title: "Up Next", icon: "calendar", message: entry.emptyMessage, recovery: entry.emptyRecovery
            )
            .padding(family == .systemSmall ? margins : EdgeInsets())
        }
    }
}

fileprivate struct NextEpisodeSpotlight: View {
    let row: UpNextWidgetRow
    let entry: UpNextEntry
    @Environment(\.widgetIsInStandBy) private var standby
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.widgetContentMargins) private var margins

    var body: some View {
        let accessible = textSize.isAccessibilitySize
        let countdown = row.airtime.flatMap { $0.timeIntervalSince(entry.date) <= 86_400 ? $0 : nil }
        Group {
            if !standby, !accessible, let artwork = row.backdrop ?? row.poster ?? row.thumbnail {
                WidgetArtworkBand(filename: artwork, fallbackFilename: row.poster ?? row.thumbnail) {
                    UpNextBandDetails(row: row, entry: entry)
                }
            } else {
                ViewThatFits(in: .vertical) {
                    if let countdown {
                        spotlight(standby: standby, accessible: accessible, titleLines: 3, countdownTo: countdown)
                        spotlight(standby: standby, accessible: accessible, titleLines: 2, countdownTo: countdown)
                    }
                    spotlight(standby: standby, accessible: accessible, titleLines: 3, countdownTo: nil)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(margins)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func spotlight(
        standby: Bool, accessible: Bool, titleLines: Int, countdownTo: Date?
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: row.title)
                    .font((standby ? Font.title3 : .headline).weight(.semibold))
                    .lineLimit(titleLines)
                    .minimumScaleFactor(accessible ? 0.8 : 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .layoutPriority(1)
                episodeLabel
            }
            .frame(maxHeight: .infinity, alignment: .center)
            VStack(alignment: .leading, spacing: 2) {
                WidgetAiringTime(row: row, entry: entry)
                    .font(.subheadline.weight(.semibold))
                    .widgetAccentable()
                    .minimumScaleFactor(accessible ? 0.72 : 0.85)
                    .layoutPriority(1)
                if let countdownTo {
                    countdownLabel(to: countdownTo)
                }
            }
            .lineLimit(1)
        }
    }

    @ViewBuilder private var episodeLabel: some View {
        if let number = row.airingNumber {
            let scale: CGFloat = textSize.isAccessibilitySize ? 0.75 : 1
            ViewThatFits(in: .horizontal) {
                ScalableLabel(minimumScale: scale) { number.listLabel.minimumScaleFactor(scale) }
                if number.hasCompactFallback {
                    ScalableLabel(minimumScale: scale) { number.compactLabel().minimumScaleFactor(scale) }
                }
                Color.clear.frame(width: 0, height: 0)
            }
            .font(.caption)
            .widgetSecondaryText()
            .lineLimit(1)
        }
    }

    private func countdownLabel(to date: Date) -> some View {
        Text(
            .currentDate,
            format: .reference(to: date, allowedFields: [.hour, .minute, .second], maxFieldCount: 1)
        )
        .font(.caption2)
        .widgetSecondaryText()
    }
}

fileprivate struct UpNextBandDetails: View {
    let row: UpNextWidgetRow
    let entry: UpNextEntry
    @Environment(\.widgetBandTitleLines) private var titleLines

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: row.title)
                .font(.headline.weight(.semibold))
                .typesettingLanguage(.explicit(WidgetTypesetting.language))
                .lineLimit(titleLines)
                .minimumScaleFactor(0.85)
            WidgetAiringTime(row: row, entry: entry, includesEpisode: true)
                .font(.caption)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .widgetSecondaryText()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

fileprivate struct WidgetAiringTime: View {
    let row: UpNextWidgetRow
    let entry: UpNextEntry
    var includesEpisode = false
    @Environment(\.locale) private var locale

    var body: some View {
        if includesEpisode {
            EpisodeWithTime(row: row, time: timeLabel, minimumScale: 0.75)
        } else {
            timeLabel
        }
    }

    private var timeLabel: Text {
        if let time = row.airtime, entry.calendar.isDate(time, inSameDayAs: entry.date) {
            let clock = time.formatted(.dateTime.hour().minute().locale(locale))
            guard entry.calendar.component(.hour, from: time) >= 18 else {
                return Text("Today \(clock)")
            }
            return Text("Tonight \(clock)")
        } else if let time = row.airtime {
            return Text(time, format: .dateTime.weekday(.abbreviated).hour().minute().locale(locale))
        } else {
            return Text(entry.displayDay(for: row), format: .dateTime.month(.abbreviated).day().locale(locale))
        }
    }
}

fileprivate struct ScheduleList: View {
    let rows: ArraySlice<UpNextWidgetRow>
    let entry: UpNextEntry
    let large: Bool
    let single: Bool
    let width: CGFloat
    @ScaledMetric(relativeTo: .caption2) private var columnWidth: CGFloat = 54
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let accessible = textSize.isAccessibilitySize
        let timeWidth = min(columnWidth * (large ? 1.12 : 1), width * (accessible ? 0.43 : 0.34))
        WidgetRowStack(spacing: large ? 8 : 3) {
            ForEach(rows.enumerated(), id: \.element.id) { index, row in
                let first = index == 0
                let day = entry.displayDay(for: row)
                let startsDay = first || day != entry.displayDay(for: rows[rows.startIndex + index - 1])
                HStack(spacing: 9) {
                    ScheduleClock(row: row, entry: entry, day: day, startsDay: startsDay)
                        .frame(width: timeWidth, alignment: .leading)
                    let artwork = single ? row.poster ?? row.thumbnail : row.thumbnail
                    if !accessible && (!single || artwork != nil) {
                        let height: CGFloat = single ? 54 : (large ? 40 : 33)
                        WidgetArtwork(filename: artwork, width: height * 2 / 3, height: height)
                    }
                    episodeDetails(row)
                }
                .overlay(alignment: .top) {
                    if large && !first && startsDay {
                        Divider().offset(y: -4)
                    }
                }
                .accessibilityElement(children: .combine)
                .widgetRowLink(to: .episode(row.episode), enabled: entry.presentation.isLive)
                .privacySensitive()
            }
        }
    }

    private func episodeDetails(_ row: UpNextWidgetRow) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: row.title)
                .font((single ? Font.headline : .subheadline).weight(.semibold))
                .lineLimit(single ? 3 : 1)
            if !textSize.isAccessibilitySize || large, let number = row.airingNumber {
                HStack(spacing: 6) {
                    ViewThatFits(in: .horizontal) {
                        number.listLabel
                        if number.hasCompactFallback { number.compactLabel() }
                        Color.clear.frame(width: 0, height: 0)
                    }
                    .layoutPriority(1)
                    if !textSize.isAccessibilitySize, let title = row.episodeTitle {
                        Text(verbatim: title)
                    }
                }
                .font(.caption2)
                .widgetSecondaryText()
                .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

fileprivate struct ScheduleClock: View {
    let row: UpNextWidgetRow
    let entry: UpNextEntry
    let day: Date
    let startsDay: Bool
    @Environment(\.locale) private var locale
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let today = entry.calendar.isDate(day, inSameDayAs: entry.date)
        VStack(alignment: .leading, spacing: 1) {
            if startsDay {
                dayLabel(today: today)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(today ? .blue : (renderingMode == .fullColor ? Color.secondary : .primary))
            }
            Group {
                if let time = row.airtime {
                    Text(time, format: .dateTime.hour().minute().locale(locale))
                } else {
                    Text(day, format: .dateTime.month(.abbreviated).day().locale(locale))
                }
            }
            .font(.subheadline.weight(.semibold).monospacedDigit())
            .foregroundStyle(today ? Color.blue : .primary)
        }
        .widgetAccentable(today)
        .lineLimit(1)
        .minimumScaleFactor(0.72)
    }

    private func dayLabel(today: Bool) -> Text {
        if today { return Text("Today") }
        if let tomorrow = entry.calendar.date(byAdding: .day, value: 1, to: entry.date),
            entry.calendar.isDate(day, inSameDayAs: tomorrow)
        {
            return Text("Tomorrow")
        }
        if row.airtime == nil {
            return Text(day, format: .dateTime.weekday(.abbreviated).locale(locale))
        }
        return Text(day, format: .dateTime.month(.defaultDigits).day().weekday(.abbreviated).locale(locale))
    }
}
