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
    case favorites = "favorites"
}

struct ShelfWidgetFilter: Codable, Sendable, Hashable {
    let categoryID: String?
    let status: ShelfWidgetStatus

    static let all = Self(categoryID: nil, status: .all)

    func includes(_ pick: FromYourShelfSnapshot.Pick) -> Bool {
        if let categoryID, !pick.categoryIDs.contains(categoryID) { return false }
        switch status {
        case .all: return true
        case .favorites: return pick.favorite
        default: return pick.status == status
        }
    }
}

struct FromYourShelfSnapshot: WidgetSnapshot {
    static let kind = WidgetSnapshotKind.fromYourShelf
    static let rotationInterval: TimeInterval = 3_600
    static let poolLimit = 24
    let version: Int
    let categories: [Category]
    private(set) var pools: [Pool]

    init(categories: [Category], pools: [Pool]) {
        version = Self.currentVersion
        self.categories = categories
        self.pools = pools
    }

    func rollingFilters(from previous: Self) -> Set<ShelfWidgetFilter> {
        Set(
            pools.compactMap { pool in
                guard let hour = pool.firstHour,
                    let previousHour = previous.pools.first(where: { $0.filter == pool.filter })?.firstHour,
                    hour > previousHour
                else { return nil }
                return pool.filter
            })
    }

    func keepingPools(from previous: Self, for filters: Set<ShelfWidgetFilter>) -> Self {
        Self(
            categories: categories,
            pools: pools.map { pool in
                guard filters.contains(pool.filter) else { return pool }
                return previous.pools.first(where: { $0.filter == pool.filter }) ?? pool
            }
        )
    }

    func startingRolloverRetries(for filters: Set<ShelfWidgetFilter>, at date: Date) -> Self {
        var snapshot = self
        for index in snapshot.pools.indices
        where filters.contains(snapshot.pools[index].filter) && snapshot.pools[index].rolloverRetryStartedAt == nil {
            snapshot.pools[index].rolloverRetryStartedAt = date
        }
        return snapshot
    }

    func startingRotations(for filters: Set<ShelfWidgetFilter>, at date: Date) -> Self {
        var snapshot = self
        let hour = Self.rotationHour(at: date)
        for index in snapshot.pools.indices where filters.contains(snapshot.pools[index].filter) {
            snapshot.pools[index].firstHour = hour
        }
        return snapshot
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

        var artworkFilenames: [String] {
            [poster, backdrop].compactMap { $0 }
        }
    }

    struct Pool: Codable, Sendable, Equatable {
        let filter: ShelfWidgetFilter
        var picks: [Pick]
        // Older snapshots rotate from the Unix epoch until the app republishes them.
        var firstHour: Int?
        // The first ranked title on the last published page for this exact filter.
        var pageStartID: String?
        // Persist the first failed attempt while this page is held, including across app launches.
        var rolloverRetryStartedAt: Date?

        /// Rotation counts from the page's first hour, so a new page starts at its first pick.
        func rotationIndex(at date: Date, every interval: TimeInterval) -> Int {
            let start = Double(firstHour ?? 0) * FromYourShelfSnapshot.rotationInterval
            return Int(floor((date.timeIntervalSince1970 - start) / interval))
        }

        func rotationDate(at index: Int, every interval: TimeInterval) -> Date {
            let start = Double(firstHour ?? 0) * FromYourShelfSnapshot.rotationInterval
            return Date(timeIntervalSince1970: start + Double(index) * interval)
        }

        func pick(at date: Date, every interval: TimeInterval = FromYourShelfSnapshot.rotationInterval) -> Pick? {
            guard !picks.isEmpty else { return nil }
            let index = rotationIndex(at: date, every: interval)
            return picks[FromYourShelfSnapshot.cyclicIndex(index, count: picks.count)]
        }

        func threePicks(at date: Date, every interval: TimeInterval) -> [Pick]? {
            guard picks.count >= 2 else { return nil }
            // Advance a full group, or rotate the lead when the whole pool already fits.
            let stride = picks.count > 3 ? 3 : 1
            let index = rotationIndex(at: date, every: interval) * stride
            let start = FromYourShelfSnapshot.cyclicIndex(index, count: picks.count)
            if start == 0 && picks.count <= 3 { return picks }
            return (0..<min(3, picks.count)).map { picks[(start + $0) % picks.count] }
        }
    }

    static func rotationHour(at date: Date) -> Int {
        Int(floor(date.timeIntervalSince1970 / rotationInterval))
    }

    static func cyclicIndex(_ index: Int, count: Int) -> Int {
        let offset = index % count
        return offset < 0 ? offset + count : offset
    }

    /// Nil means an unseen configuration needs a publish from the app.
    func pool(for filter: ShelfWidgetFilter) -> Pool? {
        if let exact = pools.first(where: { $0.filter == filter }) { return exact }
        if let id = filter.categoryID, !categories.contains(where: { $0.id == id }) {
            return Pool(filter: filter, picks: [])
        }
        guard let fallback = pools.first(where: { $0.filter == .all }) else { return nil }
        let matching = fallback.picks.filter(filter.includes)
        guard !matching.isEmpty || fallback.picks.isEmpty else { return nil }
        return Pool(filter: filter, picks: matching, firstHour: fallback.firstHour)
    }

    mutating func mapImages(_ transform: (String?, WidgetPosterSize) throws -> String?) rethrows {
        for poolIndex in pools.indices {
            try pools[poolIndex].mapImages(transform)
        }
    }
}

extension FromYourShelfSnapshot.Pool {
    mutating func mapImages(_ transform: (String?, WidgetPosterSize) throws -> String?) rethrows {
        for index in picks.indices {
            picks[index].poster = try transform(picks[index].poster, .poster)
        }
        for index in picks.indices {
            picks[index].backdrop = try transform(picks[index].backdrop, .backdrop)
        }
    }
}
