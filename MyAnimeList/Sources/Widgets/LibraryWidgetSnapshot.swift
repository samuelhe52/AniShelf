//
//  LibraryWidgetSnapshot.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

import Foundation

struct ContinueWatchingSnapshot: WidgetSnapshot {
    static let kind = WidgetSnapshotKind.continueWatching
    static let currentVersion = 2

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }
    let version: Int
    private(set) var rows: [Row]

    init(rows: [Row]) {
        version = Self.currentVersion
        self.rows = rows
    }

    struct Row: Codable, Sendable, Equatable, Identifiable {
        let id: String
        let title: String
        var seasonNumber: Int?
        var progress: Progress?
        var thumbnail: String?
        var poster: String?
        var backdrop: String?
    }

    struct Progress: Codable, Sendable, Equatable {
        /// Set for a series. A standalone season already identifies its season in the title.
        let seasonNumber: Int?
        let watched: Int
        let total: Int?
        /// One calendar day per unwatched episode, when all remaining episodes are dated.
        let unwatchedAirDays: [DateComponents]?

        func behindCount(at date: Date, calendar: Calendar) -> Int? {
            guard let days = airDates(in: calendar) else { return nil }
            let today = calendar.startOfDay(for: date)
            // With a date but no airtime, the exact count is unknown for the whole air day.
            guard !days.contains(today) else { return nil }
            let count = days.count { $0 < today }
            return count > 0 ? count : nil
        }

        func changeDates(in calendar: Calendar) -> [Date] {
            guard let airDates = airDates(in: calendar) else { return [] }
            let days = Set(airDates)
            var changes: [Date] = []
            for (index, day) in days.sorted().enumerated() {
                let previousDay = calendar.startOfDay(for: day.addingTimeInterval(-1))
                if index > 0, !days.contains(previousDay) {
                    changes.append(day)
                }
                if let nextDay = calendar.dateInterval(of: .day, for: day)?.end, !days.contains(nextDay) {
                    changes.append(nextDay)
                }
            }
            return changes
        }

        private func airDates(in calendar: Calendar) -> [Date]? {
            guard let unwatchedAirDays else { return nil }
            let dates = unwatchedAirDays.compactMap { calendar.date(from: $0).map(calendar.startOfDay(for:)) }
            return dates.count == unwatchedAirDays.count ? dates : nil
        }
    }

    func entryDates(from now: Date, calendar: Calendar, rowLimit: Int) -> [Date] {
        let changes = rows.prefix(rowLimit).flatMap { $0.progress?.changeDates(in: calendar) ?? [] }
        return [now] + Set(changes.filter { $0 > now }).sorted()
    }

    mutating func mapImages(_ transform: (String?, WidgetPosterSize) throws -> String?) rethrows {
        for index in rows.indices {
            rows[index].thumbnail = try transform(rows[index].thumbnail, .thumbnail)
            rows[index].poster = try transform(rows[index].poster, .poster)
            rows[index].backdrop = try transform(rows[index].backdrop, .backdrop)
        }
    }
}

enum ShelfWidgetStatus: String, Codable, CaseIterable, Sendable {
    case all = "all"
    case planToWatch = "planToWatch"
    case watching = "watching"
    case watched = "watched"
    case dropped = "dropped"
}

enum ShelfWidgetEntryType: String, CaseIterable, Sendable {
    case all, movies, series
}

struct ShelfWidgetFilter: Sendable, Hashable {
    let categoryID: String?
    let status: ShelfWidgetStatus
    var entryType: ShelfWidgetEntryType = .all
    var favoritesOnly = false

    static let all = Self(categoryID: nil, status: .all)

    func includes(_ pick: FromYourShelfSnapshot.Pick) -> Bool {
        if let categoryID, !pick.categoryIDs.contains(categoryID) { return false }
        if favoritesOnly && !pick.favorite { return false }
        if status != .all && pick.status != status { return false }
        return entryType == .all || (entryType == .movies) == pick.isMovie
    }
}

struct FromYourShelfSnapshot: WidgetSnapshot {
    static let kind = WidgetSnapshotKind.fromYourShelf
    static let currentVersion = 2
    let version: Int
    let categories: [Category]
    let rotationStart: Date
    private(set) var picks: [Pick]

    init(categories: [Category], picks: [Pick], rotationStart: Date = .now) {
        version = Self.currentVersion
        self.categories = categories
        self.picks = picks
        self.rotationStart = rotationStart
    }

    func picks(for filter: ShelfWidgetFilter) -> [Pick] {
        filter == .all ? picks : picks.filter(filter.includes)
    }

    struct Category: Codable, Sendable, Equatable, Identifiable {
        let id: String
        let name: String
    }

    struct Pick: Codable, Sendable, Equatable, Identifiable {
        let id: String
        let title: String
        var seasonNumber: Int?
        let status: ShelfWidgetStatus
        let favorite: Bool
        let categoryIDs: [String]
        var poster: String?
        var backdrop: String?
        var releaseYear: Int?
        var synopsis: String?

        var isMovie = false
        // Only favorite and five-star entries carry watch dates.
        var dateStarted: Date?
        var dateFinished: Date?
    }

    mutating func mapImages(_ transform: (String?, WidgetPosterSize) throws -> String?) rethrows {
        for index in picks.indices {
            picks[index].backdrop = try transform(picks[index].backdrop, .backdrop)
            picks[index].poster = try transform(picks[index].poster, .poster)
        }
    }

    mutating func selectArtwork(_ available: (String, WidgetPosterSize) -> Bool) {
        for index in picks.indices {
            if let backdrop = picks[index].backdrop, available(backdrop, .backdrop) {
                picks[index].poster = nil
            } else {
                picks[index].backdrop = nil
                if let poster = picks[index].poster, !available(poster, .poster) { picks[index].poster = nil }
            }
        }
    }
}

struct ShelfSelection {
    let picks: [FromYourShelfSnapshot.Pick]
    let memory: ShelfMemory?
}

enum ShelfMemory: Equatable {
    case started(years: Int)
    case finished(years: Int)
}

/// A timeline reload can start at any slot. Reconstruct the same order without persisting
/// a cursor in the extension or making progress depend on how often AniShelf opens.
struct ShelfRotation {
    typealias Pick = FromYourShelfSnapshot.Pick

    private let picks: [Pick]
    private let interval: TimeInterval
    private let calendar: Calendar
    private let start: Date
    private let width: Int
    private let memories: [Pick]
    private var memoryDay: DateInterval?
    private var anniversary: ShelfSelection?
    private var windows: [DateInterval] = []

    var rotates: Bool { picks.count > 1 || !memories.isEmpty }

    private var cycle: Int?
    private var order: [Int] = []

    init(
        picks: [Pick], interval: TimeInterval, threePicks: Bool, showMemories: Bool,
        calendar: Calendar = .autoupdatingCurrent, start: Date = Date(timeIntervalSince1970: 0)
    ) {
        self.picks = picks
        self.interval = interval
        self.calendar = calendar
        self.start = start
        width = threePicks ? min(3, picks.count) : 1
        memories = showMemories && !threePicks ? picks.filter { $0.dateFinished != nil || $0.dateStarted != nil } : []
    }

    private func slot(at date: Date) -> Int {
        if interval == 86_400 {
            return calendar.dateComponents(
                [.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: date)
            ).day ?? 0
        }
        return Int(floor(date.timeIntervalSince(start) / interval))
    }

    mutating func nextDate(after date: Date) -> Date {
        updateMemories(at: date)
        let next = start.addingTimeInterval(Double(slot(at: date) + 1) * interval)
        if memories.isEmpty && interval != 86_400 { return next }
        let midnight = memoryDay?.end ?? calendar.dateInterval(of: .day, for: date)!.end
        let boundary = interval == 86_400 || picks.count == 1 ? midnight : min(next, midnight)
        for window in windows {
            if date < window.start { return min(boundary, window.start) }
            if date < window.end { return window.end }
        }
        return boundary
    }

    mutating func selection(at date: Date) -> ShelfSelection {
        guard !picks.isEmpty else { return ShelfSelection(picks: [], memory: nil) }
        updateMemories(at: date)
        if let anniversary, windows.contains(where: { $0.start <= date && date < $0.end }) { return anniversary }
        let index = max(0, slot(at: date))
        if picks.count == width || picks.count == 2 {
            return ShelfSelection(picks: (0..<width).map { picks[(index + $0) % picks.count] }, memory: nil)
        }
        // With a partial last group, three passes end exactly on a group boundary.
        let passes = picks.count.isMultiple(of: width) ? 1 : width
        let slots = passes * picks.count / width
        let current = index / slots
        if cycle != current {
            cycle = current
            shuffle(cycle: current, passes: passes)
        }
        let offset = index % slots * width
        return ShelfSelection(picks: order[offset..<(offset + width)].map { picks[$0] }, memory: nil)
    }

    private mutating func shuffle(cycle: Int, passes: Int) {
        func shuffled(_ pass: Int) -> [Int] {
            var generator = ShuffleGenerator(state: UInt64(bitPattern: Int64(pass)))
            return picks.indices.shuffled(using: &generator)
        }
        let first = cycle * passes
        // Preserve the final element of the final pass, so a timeline starting in the
        // next cycle can avoid repeating it without replaying the entire history.
        let previous = shuffled(first - 1).last!
        order.removeAll(keepingCapacity: true)
        for pass in 0..<passes {
            var indices = shuffled(first + pass)
            let tail = order.count % width
            if tail == 0 {
                if indices[0] == previous { indices.swapAt(0, 1) }
            } else {
                // Finish a strip group across two passes without showing a title twice.
                let partial = order.suffix(tail)
                let needed = width - tail
                for i in 0..<needed where partial.contains(indices[i]) {
                    let replacement = (needed..<indices.count).first { !partial.contains(indices[$0]) }!
                    indices.swapAt(i, replacement)
                }
            }
            order.append(contentsOf: indices)
        }
    }

    private mutating func updateMemories(at date: Date) {
        guard !memories.isEmpty else { return }
        if let memoryDay, memoryDay.start <= date && date < memoryDay.end { return }
        memoryDay = calendar.dateInterval(of: .day, for: date)
        anniversary = memory(on: date)
        windows.removeAll(keepingCapacity: true)
        guard anniversary != nil else { return }
        for hour in [9, 18] {
            if let time = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: date) {
                windows.append(DateInterval(start: time, duration: min(interval, 3_600)))
            }
        }
    }

    private func memory(on date: Date) -> ShelfSelection? {
        let today = calendar.dateComponents([.year, .month, .day], from: date)
        func years(since recorded: Date?) -> Int? {
            guard let recorded else { return nil }
            let day = calendar.dateComponents([.year, .month, .day], from: recorded)
            guard day.month == today.month, day.day == today.day,
                let then = day.year, let year = today.year, then < year
            else { return nil }
            return year - then
        }
        for pick in memories {
            if let years = years(since: pick.dateFinished) {
                return ShelfSelection(picks: [pick], memory: .finished(years: years))
            }
        }
        for pick in memories {
            if let years = years(since: pick.dateStarted) {
                return ShelfSelection(picks: [pick], memory: .started(years: years))
            }
        }
        return nil
    }

    // SplitMix64, as in the screen saver's seeded slideshow.
    private struct ShuffleGenerator: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var value = state
            value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
            value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
            return value ^ (value >> 31)
        }
    }
}
