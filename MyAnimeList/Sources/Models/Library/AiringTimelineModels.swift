//
//  AiringTimelineModels.swift
//  AniShelf
//
//  Created by DeepSeek Harness on behalf of Samuel He on 2026/12/2.
//

import DataProvider
import Foundation
import TMDb

/// Where a timeline item's schedule came from.
enum AiringTimelineSource: Equatable, Sendable {
    /// TVMaze supplied a concrete `airstamp`.
    case tvMaze
    /// TMDb supplied a date but no exact time.
    case tmdbExpected
    /// The episode aired before today.
    case history
    /// The prototype/demo library has no live provider data.
    case demo
}

/// Episode content resolved from TMDb.
struct AiringTimelineContent: Equatable, Sendable {
    let title: String?
    let overview: String?
    let stillPath: String?
    let languageCode: String?
    /// The language TMDb actually supplied for each field. When a localized request
    /// falls back to the original language for only one field, the two codes differ.
    let titleLanguageCode: String?
    let overviewLanguageCode: String?

    init(
        title: String?,
        overview: String?,
        stillPath: String?,
        languageCode: String?,
        titleLanguageCode: String? = nil,
        overviewLanguageCode: String? = nil
    ) {
        self.title = title
        self.overview = overview
        self.stillPath = stillPath
        self.languageCode = languageCode
        self.titleLanguageCode = titleLanguageCode ?? languageCode
        self.overviewLanguageCode = overviewLanguageCode ?? languageCode
    }

    var isEmpty: Bool {
        (title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            && (overview?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            && stillPath == nil
    }

    /// Some TMDb localizations return a generic name such as "Episode 10" even when
    /// another language has the real episode title. Treat that as missing content so
    /// the original-language fallback can complete the title.
    static func genericEpisodeNumber(in title: String?) -> Int? {
        guard
            let title = title?.trimmingCharacters(in: .whitespacesAndNewlines),
            !title.isEmpty
        else { return nil }
        let patterns = [
            #"^Episode\s+(\d+)$"#,
            #"^第\s*(\d+)\s*[集話话]$"#,
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(
                pattern: pattern,
                options: [.caseInsensitive]
            ) else { continue }
            let range = NSRange(title.startIndex..<title.endIndex, in: title)
            guard
                let match = regex.firstMatch(in: title, range: range),
                let numberRange = Range(match.range(at: 1), in: title)
            else { continue }
            if let number = Int(title[numberRange]) { return number }
        }
        return nil
    }

    static func isGenericEpisodeTitle(_ title: String?) -> Bool {
        genericEpisodeNumber(in: title) != nil
    }
}

/// One episode in the timeline.
struct AiringTimelineItem: Identifiable {
    let id: String
    let entry: AnimeEntry
    let identity: LibraryEntryIdentity
    let displayTitle: String
    let seasonNumber: Int?
    let episodeNumber: Int?
    /// Exact instant for TVMaze items; local date/time for expected, demo, and history items.
    let airDate: Date
    let source: AiringTimelineSource
    let content: AiringTimelineContent?
    let show: TVMazeShow?
    let isHistory: Bool

    var posterPath: String? {
        entry.selectedPosterPath
    }

    var hasExactTime: Bool {
        source == .tvMaze
    }

    var isExpected: Bool {
        source == .tmdbExpected
    }

    var canToggleReminder: Bool {
        !isHistory && source != .tmdbExpected && show != nil
    }

    static func dayID(
        for date: Date,
        calendar: Calendar = .autoupdatingCurrent
    ) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0
        )
    }
}

/// A day section in the timeline.
struct AiringTimelineDay: Identifiable {
    let id: String
    let date: Date
    let items: [AiringTimelineItem]

    var isHistory: Bool {
        !items.isEmpty && items.allSatisfy(\.isHistory)
    }
}

/// Builds the fixture-only timeline used when the app runs with `-library-fixture`.
enum AiringTimelineDemo {
    static func items(
        entries: [AnimeEntry],
        historyDays: Int,
        now: Date = .now,
        calendar: Calendar = .autoupdatingCurrent
    ) -> [AiringTimelineItem] {
        let candidates = Array(
            entries
                .filter { $0.type != .movie }
                .sorted { lhs, rhs in
                    let lhsRank = rank(lhs.watchStatus)
                    let rhsRank = rank(rhs.watchStatus)
                    if lhsRank != rhsRank { return lhsRank < rhsRank }
                    return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
                }
                .prefix(8)
        )

        guard !candidates.isEmpty else { return [] }

        let today = calendar.startOfDay(for: now)
        var result: [AiringTimelineItem] = []

        let futurePlan: [(dayOffset: Int, hour: Int, minute: Int)] = [
            (0, 22, 0),
            (0, 23, 30),
            (1, 1, 30),
            (1, 19, 30),
            (2, 22, 30),
            (3, 23, 0),
            (4, 21, 30),
            (5, 22, 0),
        ]

        for (index, candidate) in candidates.enumerated() {
            let plan = futurePlan[index % futurePlan.count]
            guard
                let date = calendar.date(
                    byAdding: .day,
                    value: plan.dayOffset,
                    to: today
                ).flatMap({
                    calendar.date(bySettingHour: plan.hour, minute: plan.minute, second: 0, of: $0)
                })
            else { continue }

            result.append(
                makeItem(
                    entry: candidate,
                    date: date,
                    episodeNumber: 9 + index,
                    source: .demo,
                    isHistory: false
                )
            )
        }

        if let candidate = candidates.first,
            let date = calendar.date(byAdding: .day, value: 6, to: today).flatMap({
                calendar.date(bySettingHour: 21, minute: 0, second: 0, of: $0)
            })
        {
            result.append(
                makeItem(
                    entry: candidate,
                    date: date,
                    episodeNumber: 20,
                    source: .demo,
                    isHistory: false
                )
            )
        }

        guard historyDays > 0 else { return result }

        for offset in 1...historyDays {
            let candidate = candidates[(offset - 1) % candidates.count]
            guard
                let date = calendar.date(byAdding: .day, value: -offset, to: today).flatMap({
                    calendar.date(bySettingHour: 22, minute: 0, second: 0, of: $0)
                })
            else { continue }

            result.append(
                makeItem(
                    entry: candidate,
                    date: date,
                    episodeNumber: max(1, 8 - offset),
                    source: .history,
                    isHistory: true
                )
            )
        }

        return result.sorted { $0.airDate < $1.airDate }
    }

    private static func makeItem(
        entry: AnimeEntry,
        date: Date,
        episodeNumber: Int,
        source: AiringTimelineSource,
        isHistory: Bool
    ) -> AiringTimelineItem {
        AiringTimelineItem(
            id: "\(entry.libraryIdentity.rawID)-\(isHistory ? "history" : "next")-\(episodeNumber)",
            entry: entry,
            identity: entry.libraryIdentity,
            displayTitle: entry.displayName,
            seasonNumber: 1,
            episodeNumber: episodeNumber,
            airDate: date,
            source: source,
            content: AiringTimelineContent(
                title: String(localized: "Episode \(episodeNumber)"),
                overview: entry.displayOverview,
                stillPath: nil,
                languageCode: "ja"
            ),
            show: nil,
            isHistory: isHistory
        )
    }

    private static func rank(_ status: AnimeEntry.WatchStatus) -> Int {
        switch status {
        case .watching: 0
        case .planToWatch: 1
        case .watched: 2
        case .dropped: 3
        }
    }
}

extension Array where Element == AiringTimelineItem {
    /// Groups items by local calendar day.
    func timelineDays(calendar: Calendar = .autoupdatingCurrent) -> [AiringTimelineDay] {
        let grouped = Dictionary(grouping: self) {
            calendar.startOfDay(for: $0.airDate)
        }
        return grouped
            .map { date, items in
                AiringTimelineDay(
                    id: AiringTimelineItem.dayID(for: date, calendar: calendar),
                    date: date,
                    items: items.sorted { $0.airDate < $1.airDate }
                )
            }
            .sorted { $0.date < $1.date }
    }

}
