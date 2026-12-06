//
//  LibraryWidgets.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

import SwiftUI
import WidgetKit

@main
struct AniShelfWidgetBundle: WidgetBundle {
    var body: some Widget {
        UpNextWidget()
        ContinueWatchingWidget()
        FromYourShelfWidget()
        OpenTimelineControl()
    }
}

struct OpenTimelineControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "OpenTimeline") {
            ControlWidgetButton(action: OpenWidgetTimelineIntent(target: .timeline)) {
                Label("Open Timeline", systemImage: "calendar")
            }
        }
        .displayName("Open Timeline")
        .description("Open AniShelf’s airing Timeline.")
    }
}

struct ContinueWatchingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: ContinueWatchingSnapshot.kind.rawValue, provider: ContinueWatchingProvider()) {
            entry in
            ContinueWatchingView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Continue Watching")
        .description("See your progress on the shows you’re watching.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
    }
}

struct ContinueWatchingEntry: TimelineEntry {
    let date: Date
    let snapshot: ContinueWatchingSnapshot?
    let calendar: Calendar

    static func rowLimit(for family: WidgetFamily) -> Int {
        switch family {
        case .systemLarge: 6
        case .systemMedium: 3
        default: 1
        }
    }

    func behindCount(for row: ContinueWatchingSnapshot.Row) -> Int? {
        row.progress?.behindCount(at: date, calendar: calendar)
    }
}

fileprivate struct ContinueWatchingProvider: TimelineProvider {
    func placeholder(in context: Context) -> ContinueWatchingEntry {
        let rows = (1...6).map { number in
            ContinueWatchingSnapshot.Row(
                id: String(number), title: "──────────",
                progress: .init(seasonNumber: nil, watched: number, total: 12, unwatchedAirDays: nil)
            )
        }
        return ContinueWatchingEntry(
            date: .now, snapshot: .init(rows: rows), calendar: ContinueWatchingSnapshot.calendar)
    }

    func getSnapshot(in context: Context, completion: @escaping (ContinueWatchingEntry) -> Void) {
        let entry = ContinueWatchingEntry(date: .now, snapshot: snapshot, calendar: ContinueWatchingSnapshot.calendar)
        completion(context.isPreview ? placeholder(in: context) : entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ContinueWatchingEntry>) -> Void) {
        let now = Date.now
        let calendar = ContinueWatchingSnapshot.calendar
        let snapshot = self.snapshot
        let dates =
            snapshot?.entryDates(
                from: now, calendar: calendar, rowLimit: ContinueWatchingEntry.rowLimit(for: context.family)
            ) ?? [now]
        let entries = dates.map { ContinueWatchingEntry(date: $0, snapshot: snapshot, calendar: calendar) }
        completion(Timeline(entries: entries, policy: .never))
    }

    private var snapshot: ContinueWatchingSnapshot? {
        WidgetSnapshotFiles.shared.flatMap(ContinueWatchingSnapshot.read)
    }
}

struct FromYourShelfWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: FromYourShelfSnapshot.kind.rawValue,
            intent: FromYourShelfConfiguration.self, provider: FromYourShelfProvider()
        ) { entry in
            FromYourShelfView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("From Your Shelf")
        .description("Rediscover a show or movie from your library every hour.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct FromYourShelfEntry: TimelineEntry {
    let date: Date
    let pool: FromYourShelfSnapshot.Pool?

    var pick: FromYourShelfSnapshot.Pick? { pool?.pick(at: date) }
}

fileprivate struct FromYourShelfProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> FromYourShelfEntry {
        FromYourShelfEntry(
            date: .now,
            pool: .init(
                filter: .all,
                picks: [
                    .init(id: "", title: "──────────", status: .watching, favorite: false, categoryIDs: [])
                ]))
    }

    func snapshot(for configuration: FromYourShelfConfiguration, in context: Context) async -> FromYourShelfEntry {
        if context.isPreview { return placeholder(in: context) }
        return FromYourShelfEntry(date: .now, pool: pool(for: configuration))
    }

    func timeline(for configuration: FromYourShelfConfiguration, in context: Context) async -> Timeline<
        FromYourShelfEntry
    > {
        let now = Date.now
        let pool = pool(for: configuration)
        let current = FromYourShelfEntry(date: now, pool: pool)
        guard let pool, pool.picks.count > 1 else {
            return Timeline(entries: [current], policy: .never)
        }

        let interval = FromYourShelfSnapshot.rotationInterval
        let hour = floor(now.timeIntervalSince1970 / interval)
        let upcoming = (1..<24).map { offset in
            FromYourShelfEntry(date: Date(timeIntervalSince1970: (hour + Double(offset)) * interval), pool: pool)
        }
        return Timeline(
            entries: [current] + upcoming,
            policy: .after(Date(timeIntervalSince1970: (hour + 24) * interval))
        )
    }

    private func pool(for configuration: FromYourShelfConfiguration) -> FromYourShelfSnapshot.Pool? {
        WidgetSnapshotFiles.shared.flatMap(FromYourShelfSnapshot.read)?.pool(for: configuration.filter)
    }
}
