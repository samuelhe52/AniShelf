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
        FromYourShelfWidget()
        ThreePicksWidget()
        WeekAheadWidget()
        UpNextWidget()
        ContinueWatchingWidget()
        #if os(iOS)
            OpenTimelineControl()
        #endif
    }
}

#if os(iOS)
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
#endif

struct ContinueWatchingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: ContinueWatchingSnapshot.kind.rawValue, provider: ContinueWatchingProvider()) {
            entry in
            ContinueWatchingView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Continue Watching")
        .description("See your progress on the shows you’re watching.")
        #if os(iOS)
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
        #else
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        #endif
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
            intent: FromYourShelfConfiguration.self, provider: FromYourShelfProvider<FromYourShelfConfiguration>()
        ) { entry in
            FromYourShelfView(entry: entry, title: "From Your Shelf")
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("From Your Shelf")
        .description("Rediscover a show or movie from your library.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

struct ThreePicksWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: WidgetSnapshotKind.threePicks.rawValue,
            intent: ThreePicksConfiguration.self, provider: FromYourShelfProvider<ThreePicksConfiguration>()
        ) { entry in
            FromYourShelfView(entry: entry, title: "Three Picks")
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Three Picks")
        .description("Rediscover three shows or movies from your library.")
        .supportedFamilies([.systemLarge])
        .contentMarginsDisabled()
    }
}

struct FromYourShelfEntry: TimelineEntry {
    let date: Date
    let selection: ShelfSelection?
    var presentation: WidgetEntryPresentation = .live
}

fileprivate struct FromYourShelfProvider<Intent: ShelfWidgetConfiguration>: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> FromYourShelfEntry {
        FromYourShelfEntry(date: .now, selection: sample, presentation: .placeholder)
    }

    func snapshot(for configuration: Intent, in context: Context) async -> FromYourShelfEntry {
        let now = Date.now
        if context.isPreview { return FromYourShelfEntry(date: now, selection: sample, presentation: .preview) }
        var shelf = shelf(for: configuration)
        return FromYourShelfEntry(date: now, selection: shelf?.selection(at: now))
    }

    func timeline(for configuration: Intent, in context: Context) async -> Timeline<FromYourShelfEntry> {
        let now = Date.now
        guard var shelf = shelf(for: configuration) else {
            return Timeline(entries: [FromYourShelfEntry(date: now, selection: nil)], policy: .never)
        }

        var entries = [FromYourShelfEntry(date: now, selection: shelf.selection(at: now))]
        guard shelf.rotates else { return Timeline(entries: entries, policy: .never) }

        let horizon = now.addingTimeInterval(86_400)
        var date = shelf.nextDate(after: now)
        while date < horizon && entries.count < 24 {
            entries.append(FromYourShelfEntry(date: date, selection: shelf.selection(at: date)))
            date = shelf.nextDate(after: date)
        }
        return Timeline(entries: entries, policy: .after(date))
    }

    private func shelf(for configuration: Intent) -> ShelfRotation? {
        guard let snapshot = WidgetSnapshotFiles.shared.flatMap(FromYourShelfSnapshot.read) else { return nil }
        return ShelfRotation(
            picks: snapshot.picks(for: configuration.filter), interval: configuration.rotation.interval,
            threePicks: Intent.threePicks, showMemories: configuration.showMemories, start: snapshot.rotationStart
        )
    }

    private var sample: ShelfSelection {
        let scenes = Intent.threePicks ? WidgetSampleArtwork.allCases : [.lighthouse]
        let picks = scenes.map { artwork in
            FromYourShelfSnapshot.Pick(
                id: artwork.rawValue, title: artwork.title, status: .watched, favorite: false,
                categoryIDs: [], poster: artwork.rawValue
            )
        }
        return ShelfSelection(picks: picks, memory: nil)
    }
}
