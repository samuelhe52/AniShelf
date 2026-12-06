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
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.showsWidgetContainerBackground) private var showsContainerBackground
    @Environment(\.locale) private var locale
    let entry: UpNextEntry

    var body: some View {
        let rows = entry.rows
        Group {
            switch family {
            case .accessoryInline:
                inline(rows.first)
            case .accessoryRectangular:
                rectangular(rows.first)
            case .accessoryCircular:
                circular(rows)
            default:
                homeScreen(rows)
            }
        }
        .widgetURL(route(to: rows.first).url)
    }

    private func route(to first: UpNextWidgetRow?) -> WidgetRoute {
        switch family {
        case .systemSmall, .accessoryInline, .accessoryRectangular:
            return first.map { .episode($0.episode) } ?? .timeline
        default:
            return .timeline
        }
    }

    @ViewBuilder
    private func inline(_ row: UpNextWidgetRow?) -> some View {
        if let row {
            // The system truncates the inline slot. Keep the time visible even for long titles.
            Text("\(accessoryTime(for: row)) · \(row.title)")
                .privacySensitive()
        } else {
            Text(entry.emptyMessage(compact: true))
        }
    }

    private func rectangular(_ row: UpNextWidgetRow?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let row {
                Text(row.title)
                    .font(.headline)
                    .lineLimit(2)
                let time = accessoryTime(for: row)
                let detail = row.episode.episodeNumber.map { Text("Episode \($0) · \(time)") } ?? Text(time)
                detail
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text(entry.emptyMessage(compact: true))
                    .fontWeight(.medium)
                    .accessibilityLabel(Text(entry.emptyMessage()))
            }
        }
        .font(.caption)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .privacySensitive(row != nil)
    }

    private func circular(_ rows: [UpNextWidgetRow]) -> some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                if let snapshot = entry.snapshot, !rows.isEmpty || snapshot.rows.isEmpty {
                    let today = entry.calendar.startOfDay(for: entry.date)
                    let count = rows.prefix { $0.resolvedDay(in: entry.calendar) == today }.count
                    Text(count, format: .number)
                        .font(.title2.weight(.semibold).monospacedDigit())
                        .accessibilityLabel("Episodes remaining today")
                        .accessibilityValue(Text(count, format: .number))
                } else {
                    Text(verbatim: "—")
                        .font(.title2.weight(.semibold))
                        .accessibilityLabel(Text(entry.emptyMessage()))
                }
                Text("Today")
                    .font(.caption2.weight(.medium))
                    .accessibilityHidden(true)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
        }
    }

    private func accessoryTime(for row: UpNextWidgetRow) -> String {
        row.formattedLockScreenTime(relativeTo: entry.date, calendar: entry.calendar, locale: locale)
    }

    private func homeScreen(_ rows: [UpNextWidgetRow]) -> some View {
        GeometryReader { geometry in
            VStack(alignment: .leading, spacing: 5) {
                Label("Up Next", systemImage: "calendar")
                    .font(.caption.weight(.semibold))
                    .widgetAccentable()
                    .accessibilityAddTraits(.isHeader)
                if let first = rows.first {
                    switch family {
                    case .systemSmall:
                        small(first)
                            .privacySensitive()
                    case .systemLarge:
                        ViewThatFits(in: .vertical) {
                            ForEach((1...min(rows.count, 6)).reversed(), id: \.self) { count in
                                dayList(Array(rows.prefix(count)), width: geometry.size.width)
                            }
                        }
                        .frame(maxHeight: .infinity, alignment: .topLeading)
                    default:
                        VStack(spacing: 3) {
                            ForEach(rows.prefix(3).enumerated(), id: \.element.id) { index, row in
                                let day = displayDay(for: row)
                                let startsDay = index == 0 || day != displayDay(for: rows[index - 1])
                                rowLink(row, day: startsDay ? day : nil, width: geometry.size.width)
                            }
                        }
                        .frame(maxHeight: .infinity, alignment: .center)
                    }
                } else {
                    Text(entry.emptyMessage())
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func small(_ row: UpNextWidgetRow) -> some View {
        // Give the text more room in places such as StandBy where the system removes the background.
        let useLargerText = !showsContainerBackground && renderingMode != .accented
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                if !useLargerText {
                    WidgetPoster(filename: row.poster, width: 44, height: 62)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.title)
                        .font((useLargerText ? Font.title3 : .subheadline).weight(.semibold))
                        .lineLimit(3)
                    if let number = row.episode.episodeNumber {
                        Text("Episode \(number)")
                            .font(useLargerText ? .subheadline : .caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxHeight: .infinity, alignment: .center)

            VStack(alignment: .leading, spacing: 1) {
                if let time = row.airtime, entry.calendar.isDate(time, inSameDayAs: entry.date) {
                    let clock = time.formatted(.dateTime.hour().minute())
                    if entry.calendar.component(.hour, from: time) >= 18 {
                        Text("Tonight \(clock)")
                    } else {
                        Text("Today \(clock)")
                    }
                } else if let time = row.airtime {
                    Text(time, format: .dateTime.weekday(.abbreviated).hour().minute())
                } else {
                    Text(displayDay(for: row), format: .dateTime.month(.abbreviated).day())
                }
                if let time = row.airtime, time.timeIntervalSince(entry.date) <= 86_400 {
                    Text(
                        .currentDate,
                        format: .reference(to: time, allowedFields: [.hour, .minute, .second], maxFieldCount: 1)
                    )
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .lineLimit(1)
            .font((useLargerText ? Font.subheadline : .caption).weight(.medium))
        }
        .accessibilityElement(children: .combine)
    }

    private func dayList(_ rows: [UpNextWidgetRow], width: CGFloat) -> some View {
        let grouped = Dictionary(grouping: rows, by: displayDay)
        return VStack(alignment: .leading, spacing: 3) {
            ForEach(grouped.keys.sorted(), id: \.self) { day in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        dayLabel(day)
                            .fontWeight(.semibold)
                        Text(verbatim: day.formatted(.dateTime.month().day().locale(locale)))
                            .foregroundStyle(.secondary)
                    }
                    .font(.system(size: 11))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .frame(width: width, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                    ForEach(grouped[day, default: []]) { row in
                        rowLink(row, width: width)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func displayDay(for row: UpNextWidgetRow) -> Date {
        row.resolvedDay(in: entry.calendar) ?? entry.calendar.startOfDay(for: entry.date)
    }

    private func dayLabel(_ day: Date) -> Text {
        if entry.calendar.isDate(day, inSameDayAs: entry.date) { return Text("Today") }
        if let tomorrow = entry.calendar.date(byAdding: .day, value: 1, to: entry.date),
            entry.calendar.isDate(day, inSameDayAs: tomorrow)
        {
            return Text("Tomorrow")
        }
        return Text(verbatim: day.formatted(.dateTime.weekday(.wide).locale(locale)))
    }

    private func rowLink(_ row: UpNextWidgetRow, day: Date? = nil, width: CGFloat) -> some View {
        let timeWidth: CGFloat = 58
        let posterWidth: CGFloat = 22
        let spacing: CGFloat = 8
        let textWidth = max(0, width - timeWidth - posterWidth - 2 * spacing)
        return Link(destination: WidgetRoute.episode(row.episode).url) {
            HStack(spacing: spacing) {
                VStack(alignment: .leading, spacing: 0) {
                    if let day {
                        dayLabel(day)
                            .fontWeight(.semibold)
                    }
                    if let time = row.airtime {
                        Text(time, format: .dateTime.hour().minute())
                    } else {
                        Text(displayDay(for: row), format: .dateTime.month(.abbreviated).day())
                    }
                }
                .font(.caption2.weight(.medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(width: timeWidth, alignment: .leading)

                WidgetPoster(filename: row.thumbnail, width: posterWidth, height: 32)

                VStack(alignment: .leading, spacing: 1) {
                    Text(row.title)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(width: textWidth, alignment: .leading)
                    if let number = row.episode.episodeNumber {
                        if let title = row.episodeTitle {
                            Text("Episode \(number) · \(title)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        } else {
                            Text("Episode \(number)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(width: textWidth, alignment: .leading)
            }
            .contentShape(.rect)
        }
        .accessibilityElement(children: .combine)
        .privacySensitive()
    }
}

fileprivate struct WidgetPoster: View {
    let filename: String?
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let image = filename.flatMap { name in
            WidgetSnapshotFiles.shared.flatMap { UIImage(contentsOfFile: $0.image(name).path) }
        }
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .widgetAccentedRenderingMode(.accentedDesaturated)
                    .scaledToFill()
            } else {
                Color.secondary.opacity(0.12)
                Image(systemName: "film")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: width, height: height)
        .clipShape(.rect(cornerRadius: 4))
        .accessibilityHidden(true)
    }
}
