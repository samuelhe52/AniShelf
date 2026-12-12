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
        StaticConfiguration(kind: WidgetSnapshotKind.upNext.rawValue, provider: UpNextProvider()) { entry in
            UpNextWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Up Next")
        .description("See when the next episodes on your shelf air.")
        .supportedFamilies([
            .systemSmall, .systemMedium, .systemLarge,
            .accessoryRectangular, .accessoryInline, .accessoryCircular
        ])
        .contentMarginsDisabled()
    }
}

struct UpNextEntry: TimelineEntry {
    let date: Date
    let snapshot: UpNextWidgetSnapshot?
    let calendar: Calendar
    var presentation: WidgetEntryPresentation = .live

    var rows: [UpNextWidgetRow] { snapshot?.upcoming(at: date, calendar: calendar) ?? [] }

    var relevance: TimelineEntryRelevance? {
        guard let duration = snapshot?.relevanceDuration(at: date, calendar: calendar) else { return nil }
        return TimelineEntryRelevance(score: 10, duration: duration)
    }

    var emptyMessage: LocalizedStringResource {
        guard let snapshot else { return "Schedule unavailable" }
        guard !snapshot.airtimesOff else { return "Airtimes off" }
        guard snapshot.hasTrackedShows else { return "No tracked shows" }
        return snapshot.rows.isEmpty ? "No upcoming episodes" : "Schedule needs updating"
    }

    var emptyRecovery: LocalizedStringResource {
        guard let snapshot else { return "Open AniShelf to update" }
        guard !snapshot.airtimesOff else { return "Turn on Broadcast Airtimes in AniShelf." }
        guard snapshot.hasTrackedShows else { return "Track a show to see its airings." }
        return snapshot.rows.isEmpty ? "Open Timeline to check the schedule." : "Open AniShelf to update"
    }

    func todayCount(in rows: [UpNextWidgetRow]) -> Int? {
        guard let snapshot, snapshot.hasTrackedShows, snapshot.rows.isEmpty || !rows.isEmpty else { return nil }
        let today = calendar.startOfDay(for: date)
        return rows.prefix { displayDay(for: $0) == today }.count
    }

    func displayDay(for row: UpNextWidgetRow) -> Date {
        row.resolvedDay(in: calendar) ?? calendar.startOfDay(for: date)
    }
}

struct UpNextProvider: TimelineProvider {
    private var calendar: Calendar {
        // Timeline publishes Gregorian calendar dates. Resolve them in the device's current zone.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    func placeholder(in context: Context) -> UpNextEntry {
        let now = Date.now
        return UpNextEntry(date: now, snapshot: sample(at: now), calendar: calendar, presentation: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (UpNextEntry) -> Void) {
        let now = Date.now
        let snapshot = WidgetSnapshotFiles.shared.flatMap(UpNextWidgetSnapshot.read)
        completion(
            UpNextEntry(
                date: now, snapshot: snapshot ?? (context.isPreview ? sample(at: now) : nil),
                calendar: calendar, presentation: context.isPreview ? .preview : .live
            )
        )
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UpNextEntry>) -> Void) {
        let now = Date.now
        let calendar = self.calendar
        let snapshot = WidgetSnapshotFiles.shared.flatMap(UpNextWidgetSnapshot.read)
        let dates = snapshot?.entryDates(from: now, calendar: calendar) ?? [now]
        let entries = dates.map { UpNextEntry(date: $0, snapshot: snapshot, calendar: calendar) }
        completion(Timeline(entries: entries, policy: .never))
    }

    private func sample(at now: Date) -> UpNextWidgetSnapshot {
        let calendar = self.calendar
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
