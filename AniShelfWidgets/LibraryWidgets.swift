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
                Label("Open Timeline", systemImage: "calendar.badge.clock")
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
        .contentMarginsDisabled()
    }
}

struct ContinueWatchingEntry: TimelineEntry {
    let date: Date
    let snapshot: ContinueWatchingSnapshot?
    let calendar: Calendar
    var presentation: WidgetEntryPresentation = .live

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
        ContinueWatchingEntry(
            date: .now, snapshot: sample, calendar: ContinueWatchingSnapshot.calendar, presentation: .placeholder
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (ContinueWatchingEntry) -> Void) {
        completion(
            ContinueWatchingEntry(
                date: .now, snapshot: snapshot ?? (context.isPreview ? sample : nil),
                calendar: ContinueWatchingSnapshot.calendar, presentation: context.isPreview ? .preview : .live
            )
        )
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

    private var sample: ContinueWatchingSnapshot {
        let rows = WidgetSampleArtwork.allCases.enumerated().map { index, artwork in
            ContinueWatchingSnapshot.Row(
                id: artwork.rawValue, title: artwork.title,
                progress: .init(seasonNumber: 1, watched: 4 + index, total: 12, unwatchedAirDays: nil),
                thumbnail: artwork.rawValue, poster: artwork.rawValue
            )
        }
        return .init(rows: rows)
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
        .description("Rediscover a show or movie from your library.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

struct FromYourShelfEntry: TimelineEntry {
    let date: Date
    let pool: FromYourShelfSnapshot.Pool?
    var interval = FromYourShelfSnapshot.rotationInterval
    var presentation: WidgetEntryPresentation = .live

    var pick: FromYourShelfSnapshot.Pick? { pool?.pick(at: date, every: interval) }
}

fileprivate struct FromYourShelfProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> FromYourShelfEntry {
        FromYourShelfEntry(date: .now, pool: sample, presentation: .placeholder)
    }

    func snapshot(for configuration: FromYourShelfConfiguration, in context: Context) async -> FromYourShelfEntry {
        let snapshot = self.snapshot
        return FromYourShelfEntry(
            date: .now,
            pool: snapshot?.pool(for: configuration.filter) ?? (snapshot == nil && context.isPreview ? sample : nil),
            interval: configuration.rotation.interval,
            presentation: context.isPreview ? .preview : .live
        )
    }

    func timeline(for configuration: FromYourShelfConfiguration, in context: Context) async -> Timeline<
        FromYourShelfEntry
    > {
        let now = Date.now
        let interval = configuration.rotation.interval
        let pool = snapshot?.pool(for: configuration.filter)
        let current = FromYourShelfEntry(date: now, pool: pool, interval: interval)
        guard let pool, pool.picks.count > 1 else {
            return Timeline(entries: [current], policy: .never)
        }

        // Lay out about a day of rotations, then reload at the next one.
        let index = pool.rotationIndex(at: now, every: interval)
        let count = max(1, Int(86_400 / interval))
        let upcoming = (1..<count).map { offset in
            FromYourShelfEntry(
                date: pool.rotationDate(at: index + offset, every: interval), pool: pool, interval: interval
            )
        }
        return Timeline(
            entries: [current] + upcoming,
            policy: .after(pool.rotationDate(at: index + count, every: interval))
        )
    }

    private var snapshot: FromYourShelfSnapshot? {
        WidgetSnapshotFiles.shared.flatMap(FromYourShelfSnapshot.read)
    }

    private var sample: FromYourShelfSnapshot.Pool {
        let artwork = WidgetSampleArtwork.lighthouse
        return .init(
            filter: .all,
            picks: [
                .init(
                    id: artwork.rawValue, title: artwork.title, status: .watched, favorite: false,
                    categoryIDs: [], poster: artwork.rawValue
                )
            ]
        )
    }
}
