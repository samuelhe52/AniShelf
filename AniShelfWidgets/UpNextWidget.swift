//
//  UpNextWidget.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

import SwiftUI
import WidgetKit

@main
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
    }
}

struct UpNextEntry: TimelineEntry {
    let date: Date
    let snapshot: UpNextWidgetSnapshot?
    let calendar: Calendar

    var rows: [UpNextWidgetRow] { snapshot?.upcoming(at: date, calendar: calendar) ?? [] }

    var relevance: TimelineEntryRelevance? {
        guard let duration = snapshot?.relevanceDuration(at: date, calendar: calendar) else { return nil }
        return TimelineEntryRelevance(score: 10, duration: duration)
    }

    func emptyMessage(compact: Bool = false) -> LocalizedStringResource {
        guard let snapshot else {
            return compact ? "Open AniShelf" : "Open AniShelf to load your airing schedule."
        }
        guard snapshot.hasTrackedShows else {
            return compact ? "No tracked shows" : "No tracked airing shows"
        }
        if snapshot.rows.isEmpty {
            return compact ? "No upcoming airings" : "Nothing scheduled in the known range"
        }
        return compact ? "Update in AniShelf" : "Open AniShelf to update"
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
        let calendar = self.calendar
        let day = calendar.dateComponents([.year, .month, .day], from: now)
        let rows = (1...6).map { number in
            UpNextWidgetRow(
                episode: .init(entryID: "", seriesID: number, seasonNumber: 1, episodeNumber: number),
                title: "──────────", episodeTitle: nil,
                day: day, airtime: now.addingTimeInterval(Double(number) * 3_600)
            )
        }
        return UpNextEntry(date: now, snapshot: .init(hasTrackedShows: true, rows: rows), calendar: calendar)
    }

    func getSnapshot(in context: Context, completion: @escaping (UpNextEntry) -> Void) {
        let snapshot = WidgetSnapshotFiles.shared.flatMap(UpNextWidgetSnapshot.read)
        completion(UpNextEntry(date: .now, snapshot: snapshot, calendar: calendar))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UpNextEntry>) -> Void) {
        let now = Date.now
        let calendar = self.calendar
        let snapshot = WidgetSnapshotFiles.shared.flatMap(UpNextWidgetSnapshot.read)
        let dates = snapshot?.entryDates(from: now, calendar: calendar) ?? [now]
        let entries = dates.map { UpNextEntry(date: $0, snapshot: snapshot, calendar: calendar) }
        completion(Timeline(entries: entries, policy: .never))
    }
}
