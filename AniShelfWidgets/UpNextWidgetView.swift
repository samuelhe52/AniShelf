//
//  UpNextWidgetView.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

import SwiftUI
import WidgetKit

struct UpNextWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.widgetContentMargins) private var margins
    let entry: UpNextEntry

    var body: some View {
        let rows = entry.rows
        Group {
            switch family {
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
                circular(rows)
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
        case .systemSmall, .accessoryInline, .accessoryRectangular:
            return first.map { .episode($0.episode) } ?? .timeline
        default:
            return .timeline
        }
    }

    private func rectangular(_ row: UpNextWidgetRow?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let row {
                Text(verbatim: row.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(textSize.isAccessibilitySize ? 1 : 2)
                    .minimumScaleFactor(textSize.isAccessibilitySize ? 0.75 : 1)
                    .layoutPriority(1)
                let time = accessoryTime(for: row)
                let minimumScale: CGFloat = 0.75
                ViewThatFits(in: .horizontal) {
                    if let number = row.episode.episodeNumber {
                        ScalableEpisodeLabel(minimumScale: minimumScale) {
                            Text("Episode \(number) · \(time)")
                                .minimumScaleFactor(minimumScale)
                        }
                    }
                    Text(verbatim: time)
                        .minimumScaleFactor(minimumScale)
                }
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

    private func circular(_ rows: [UpNextWidgetRow]) -> some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                if let count = entry.todayCount(in: rows) {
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
}

fileprivate struct ScalableEpisodeLabel: Layout {
    let minimumScale: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let label = subviews.first else { return .zero }
        let idealWidth = label.sizeThatFits(.unspecified).width
        // ViewThatFits measures ideal width before Text has a chance to scale.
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
            VStack(alignment: .leading, spacing: large ? 12 : 10) {
                if !accessible || large {
                    WidgetHeading(title: "Up Next", icon: "calendar")
                }
                GeometryReader { geometry in
                    let limit = min(rows.count, accessible ? (large ? 3 : 2) : (large ? 6 : 3))
                    ViewThatFits(in: .vertical) {
                        ForEach((1...limit).reversed(), id: \.self) { count in
                            ScheduleList(
                                rows: Array(rows.prefix(count)), entry: entry, large: large,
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
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.showsWidgetContainerBackground) private var showsContainerBackground
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.widgetContentMargins) private var margins

    var body: some View {
        let standby = !showsContainerBackground && renderingMode != .accented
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
        if let number = row.episode.episodeNumber {
            Text("Episode \(number)")
                .font(.caption)
                .widgetSecondaryText()
                .lineLimit(1)
                .minimumScaleFactor(textSize.isAccessibilitySize ? 0.75 : 1)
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
        if includesEpisode, let number = row.episode.episodeNumber {
            ViewThatFits(in: .horizontal) {
                ScalableEpisodeLabel(minimumScale: 0.8) {
                    Text("Episode \(number) · \(timeLabel)")
                        .minimumScaleFactor(0.8)
                }
                timeLabel
            }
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
    let rows: [UpNextWidgetRow]
    let entry: UpNextEntry
    let large: Bool
    let single: Bool
    let width: CGFloat
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let days = Dictionary(grouping: rows, by: entry.displayDay)
        let times = rows.map(clock)
        let widestLabels = large ? times : times + days.keys.sorted().map(dayName)
        WidgetRowStack(spacing: large ? 8 : 4) {
            if large {
                ForEach(days.keys.sorted(), id: \.self) { day in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(verbatim: dayName(day))
                                .fontWeight(.semibold)
                                .widgetAccentable()
                            Text(day, format: .dateTime.month(.abbreviated).day().locale(locale))
                                .widgetSecondaryText()
                        }
                        .font(.caption)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isHeader)
                        Divider()
                        ForEach(days[day, default: []]) { row in
                            scheduleRow(row, day: nil, sizingLabels: widestLabels)
                        }
                    }
                }
            } else {
                ForEach(rows.enumerated(), id: \.element.id) { index, row in
                    let day = entry.displayDay(for: row)
                    let startsDay = index == 0 || day != entry.displayDay(for: rows[index - 1])
                    scheduleRow(row, day: startsDay ? dayName(day) : nil, sizingLabels: widestLabels)
                }
            }
        }
    }

    private func scheduleRow(_ row: UpNextWidgetRow, day: String?, sizingLabels: [String]) -> some View {
        let accessible = textSize.isAccessibilitySize
        let artwork = single ? row.poster ?? row.thumbnail : row.thumbnail
        return ScheduleRow(
            row: row, time: clock(for: row), day: day, sizingLabels: sizingLabels, single: single,
            timeWidthLimit: width * (accessible ? 0.43 : 0.34),
            poster: artwork,
            posterHeight: accessible || (single && artwork == nil) ? nil : (single ? 54 : (large ? 31 : 30)),
            showEpisode: !accessible || large
        )
        .widgetRowLink(to: .episode(row.episode), enabled: entry.presentation.isLive)
        .privacySensitive()
    }

    private func dayName(_ day: Date) -> String {
        if entry.calendar.isDate(day, inSameDayAs: entry.date) { return String(localized: "Today") }
        if let tomorrow = entry.calendar.date(byAdding: .day, value: 1, to: entry.date),
            entry.calendar.isDate(day, inSameDayAs: tomorrow)
        {
            return String(localized: "Tomorrow")
        }
        return day.formatted(.dateTime.weekday(.abbreviated).locale(locale))
    }

    private func clock(for row: UpNextWidgetRow) -> String {
        if let airtime = row.airtime {
            return airtime.formatted(.dateTime.hour().minute().locale(locale))
        }
        return entry.displayDay(for: row).formatted(.dateTime.month(.abbreviated).day().locale(locale))
    }
}

fileprivate struct ScheduleRow: View {
    let row: UpNextWidgetRow
    let time: String
    let day: String?
    let sizingLabels: [String]
    let single: Bool
    let timeWidthLimit: CGFloat
    let poster: String?
    let posterHeight: CGFloat?
    let showEpisode: Bool
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        HStack(spacing: 8) {
            ZStack(alignment: .leading) {
                // Size each time cell to the same widest localized label without hiding its real value from VoiceOver.
                ForEach(Array(Set(sizingLabels).sorted()), id: \.self) { label in
                    Text(verbatim: label)
                        .fontWeight(.semibold)
                        .hidden()
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 1) {
                    if let day {
                        Text(verbatim: day)
                            .fontWeight(.semibold)
                            .widgetAccentable()
                    }
                    Text(verbatim: time)
                        .widgetSecondaryText()
                }
            }
            .font((single ? Font.caption : .caption2).monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.78)
            .frame(maxWidth: timeWidthLimit, alignment: .leading)
            .fixedSize(horizontal: true, vertical: false)
            if let posterHeight {
                WidgetArtwork(filename: poster, width: posterHeight * 2 / 3, height: posterHeight)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: row.title)
                    .font((single ? Font.headline : .subheadline).weight(.semibold))
                    .lineLimit(single ? 3 : 1)
                if showEpisode, let number = row.episode.episodeNumber {
                    Group {
                        if !textSize.isAccessibilitySize, let title = row.episodeTitle {
                            Text("Episode \(number) · \(title)")
                        } else {
                            Text("Episode \(number)")
                        }
                    }
                    .font(.caption2)
                    .widgetSecondaryText()
                    .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}
