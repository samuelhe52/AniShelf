//
//  UpNextWidget.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

import SwiftUI
import WidgetKit

struct UpNextWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: WidgetSnapshotKind.upNext.rawValue,
            intent: WidgetArtworkConfiguration.self, provider: UpNextProvider()
        ) { entry in
            UpNextWidgetView(entry: entry)
                .environment(\.widgetFullColorArtwork, entry.fullColorArtwork)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Up Next")
        .description("See when the next episodes on your shelf air.")
        #if os(iOS)
            .supportedFamilies([
                .systemSmall, .systemMedium, .systemLarge,
                .accessoryRectangular, .accessoryInline, .accessoryCircular
            ])
        #else
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        #endif
        .contentMarginsDisabled()
    }
}

struct UpNextEntry: TimelineEntry {
    let date: Date
    let snapshot: UpNextWidgetSnapshot?
    let calendar: Calendar
    var presentation: WidgetEntryPresentation = .live
    var usesCounts = false
    var fullColorArtwork = false

    var weekAhead: [WeekAheadDay] {
        snapshot?.weekAhead?.week(at: date, calendar: calendar) ?? []
    }

    var rows: [UpNextWidgetRow] { snapshot?.upcoming(at: date, calendar: calendar) ?? [] }

    var relevance: TimelineEntryRelevance? {
        guard !usesCounts, let duration = snapshot?.relevanceDuration(at: date, calendar: calendar) else { return nil }
        return TimelineEntryRelevance(score: 10, duration: duration)
    }

    var emptyMessage: LocalizedStringResource {
        guard let snapshot else { return "Schedule unavailable" }
        guard !snapshot.airtimesOff else { return "Airtimes off" }
        guard snapshot.hasTrackedShows else { return "No tracked shows" }
        return !usesCounts && snapshot.rows.isEmpty ? "No upcoming episodes" : "Schedule needs updating"
    }

    var emptyRecovery: LocalizedStringResource {
        guard let snapshot else { return "Open AniShelf to update" }
        guard !snapshot.airtimesOff else { return "Turn on Broadcast Airtimes in AniShelf." }
        guard snapshot.hasTrackedShows else { return "Track a show to see its airings." }
        return !usesCounts && snapshot.rows.isEmpty
            ? "Open Timeline to check the schedule." : "Open AniShelf to update"
    }

    func displayDay(for row: UpNextWidgetRow) -> Date {
        row.resolvedDay(in: calendar) ?? calendar.startOfDay(for: date)
    }
}

struct UpNextProvider: AppIntentTimelineProvider {
    var weekAhead = false

    private var calendar: Calendar {
        // Timeline publishes Gregorian calendar dates. Resolve them in the device's current zone.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    private func usesCounts(in context: Context) -> Bool {
        #if os(iOS)
            weekAhead || context.family == .accessoryCircular
        #else
            weekAhead
        #endif
    }

    func placeholder(in context: Context) -> UpNextEntry {
        let now = Date.now
        let counts = usesCounts(in: context)
        return UpNextEntry(
            date: now, snapshot: sample(at: now, counts: counts), calendar: calendar, presentation: .placeholder,
            usesCounts: counts
        )
    }

    func snapshot(for configuration: WidgetArtworkConfiguration, in context: Context) async -> UpNextEntry {
        let now = Date.now
        let counts = usesCounts(in: context)
        var snapshot = WidgetSnapshotFiles.shared.flatMap(UpNextWidgetSnapshot.read)
        if context.isPreview {
            // A circular-only schedule has counts but no poster slots for the Week Ahead gallery card.
            let countsOnly =
                weekAhead
                && snapshot?.weekAhead?.days.contains { day in
                    day.groups.contains { $0.thumbnails.isEmpty }
                } == true
            if snapshot == nil || (counts && snapshot?.weekAhead == nil) || countsOnly {
                snapshot = sample(at: now, counts: counts)
            }
        }
        return UpNextEntry(
            date: now, snapshot: snapshot, calendar: calendar, presentation: context.isPreview ? .preview : .live,
            usesCounts: counts, fullColorArtwork: configuration.fullColorArtwork
        )
    }

    func timeline(for configuration: WidgetArtworkConfiguration, in context: Context) async -> Timeline<UpNextEntry> {
        let now = Date.now
        let counts = usesCounts(in: context)
        let calendar = self.calendar
        let snapshot = WidgetSnapshotFiles.shared.flatMap(UpNextWidgetSnapshot.read)
        let dates =
            counts
            ? snapshot?.weekAhead?.entryDates(from: now, calendar: calendar)
            : snapshot?.entryDates(from: now, calendar: calendar)
        let fullColorArtwork = configuration.fullColorArtwork
        let entries = (dates ?? [now]).map {
            UpNextEntry(
                date: $0, snapshot: snapshot, calendar: calendar, usesCounts: counts, fullColorArtwork: fullColorArtwork
            )
        }
        return Timeline(entries: entries, policy: .never)
    }

    private func sample(at now: Date, counts: Bool) -> UpNextWidgetSnapshot {
        let calendar = self.calendar
        if counts {
            var start = calendar.startOfDay(for: now)
            var index = 0
            let artwork = WidgetSampleArtwork.allCases
            let days = [1, 2, 1, 2, 1, 1, 3].map { count in
                var day = WeekAheadSchedule.Day(start: start)
                for _ in 0..<count {
                    day.append(time: nil) { artwork[index % artwork.count].rawValue }
                    index += 1
                }
                start = calendar.dateInterval(of: .day, for: start)!.end
                return day
            }
            return .init(hasTrackedShows: true, rows: [], weekAhead: .init(timeZone: calendar.timeZone, days: days))
        }
        let first = now.addingTimeInterval(3_600)
        let rows = (0..<6).map { index in
            let artwork = WidgetSampleArtwork.allCases[index % WidgetSampleArtwork.allCases.count]
            let time = first.addingTimeInterval(Double(index / 2) * 86_400 + Double(index % 2) * 3_600)
            return UpNextWidgetRow(
                episode: .init(entryID: artwork.rawValue, seriesID: index, seasonNumber: 1, episodeNumber: 5 + index),
                title: artwork.title, episodeTitle: nil,
                day: calendar.dateComponents([.year, .month, .day], from: time), airtime: time,
                thumbnail: artwork.rawValue, poster: artwork.rawValue
            )
        }
        return .init(hasTrackedShows: true, rows: rows)
    }
}
