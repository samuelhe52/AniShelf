//
//  WidgetSnapshot.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

import Foundation
import ImageIO
import SubjectFrame

enum WidgetSnapshotKind: String, CaseIterable {
    case upNext = "UpNext"
    case weekAhead = "WeekAhead"
    case continueWatching = "ContinueWatching"
    case fromYourShelf = "FromYourShelf"
    case threePicks = "ThreePicks"

    var snapshotKind: Self {
        switch self {
        case .weekAhead: .upNext
        case .threePicks: .fromYourShelf
        default: self
        }
    }
}

struct WidgetSnapshotFiles: Sendable {
    private static let appGroup = Bundle.main.object(forInfoDictionaryKey: "AniShelfWidgetGroup") as? String
    let directory: URL

    static var shared: Self? {
        #if ANISHELF_LAB
            nil
        #else
            guard let appGroup else { return nil }
            return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
                .map { Self(directory: $0.appendingPathComponent("Widgets", isDirectory: true)) }
        #endif
    }

    var images: URL { directory.appendingPathComponent("Images", isDirectory: true) }

    func snapshot(_ kind: WidgetSnapshotKind) -> URL {
        directory.appendingPathComponent("\(kind.snapshotKind.rawValue).json")
    }

    func image(_ filename: String) -> URL {
        images.appendingPathComponent(filename)
    }
}

enum WidgetPosterSize: Int, CaseIterable, Sendable {
    case thumbnail = 240
    case poster = 540
    case backdrop = 960

    var byteLimit: Int {
        switch self {
        case .thumbnail: 24_000
        case .poster, .backdrop: 72_000
        }
    }
}

protocol WidgetSnapshot: Codable, Sendable, Equatable {
    static var kind: WidgetSnapshotKind { get }
    static var currentVersion: Int { get }
    var version: Int { get }
    mutating func mapImages(_ transform: (String?, WidgetPosterSize) throws -> String?) rethrows
}

extension WidgetSnapshot {
    static var currentVersion: Int { 1 }

    static func read(from files: WidgetSnapshotFiles) -> Self? {
        guard let data = try? Data(contentsOf: files.snapshot(kind)),
            let snapshot = try? JSONDecoder().decode(Self.self, from: data),
            snapshot.version == currentVersion
        else { return nil }
        return snapshot
    }

    var imageFilenames: Set<String> {
        var copy = self
        var filenames = Set<String>()
        copy.mapImages { filename, _ in
            if let filename { filenames.insert(filename) }
            return filename
        }
        return filenames
    }
}

extension ArtworkAnalysis {
    static func read(from source: CGImageSource) -> Self? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
            let comment = exif[kCGImagePropertyExifUserComment] as? String
        else { return nil }
        let data = Data(comment.utf8)
        let decoder = JSONDecoder()
        if let analysis = try? decoder.decode(Self.self, from: data) { return analysis }
        return (try? decoder.decode(LegacyWidgetFocus.self, from: data))?.analysis
    }
}

fileprivate struct LegacyWidgetFocus: Decodable {
    struct Attention: Decodable {
        let columns: Data
        let rows: Data
    }

    let group: CGRect?
    let attention: Attention?

    var analysis: ArtworkAnalysis? {
        guard group != nil || attention != nil else { return nil }
        var subjects: [ArtworkAnalysis.Subject] = []
        if let group {
            guard !group.isEmpty, CGRect(x: 0, y: 0, width: 1, height: 1).contains(group) else { return nil }
            // v3 stored only the union of two or more reliable boxes. Preserve that union
            // and the minimum count SubjectFrame needs to distinguish it from a lone box.
            subjects = Array(repeating: .init(bounds: group, confidence: 1), count: 2)
        }
        return ArtworkAnalysis(subjects: subjects, columns: attention?.columns, rows: attention?.rows)
    }
}

struct UpNextWidgetSnapshot: WidgetSnapshot {
    static let kind = WidgetSnapshotKind.upNext
    private static let relevanceLeadTime: TimeInterval = 3_600
    let version: Int
    let hasTrackedShows: Bool
    /// Broadcast Airtimes is off in the app, which then looks up no airings.
    let airtimesOff: Bool
    private(set) var rows: [UpNextWidgetRow]
    /// Daily coverage for the circular count and Week Ahead, absent from some older snapshots.
    private(set) var weekAhead: WeekAheadSchedule?

    init(
        hasTrackedShows: Bool, rows: [UpNextWidgetRow], airtimesOff: Bool = false,
        weekAhead: WeekAheadSchedule? = nil
    ) {
        version = Self.currentVersion
        self.hasTrackedShows = hasTrackedShows
        self.airtimesOff = airtimesOff
        self.rows = rows
        self.weekAhead = weekAhead
    }

    mutating func mapImages(_ transform: (String?, WidgetPosterSize) throws -> String?) rethrows {
        for index in rows.indices {
            rows[index].thumbnail = try transform(rows[index].thumbnail, .thumbnail)
            rows[index].poster = try transform(rows[index].poster, .poster)
        }
        try weekAhead?.mapImages(transform)
        for index in rows.indices {
            rows[index].backdrop = try transform(rows[index].backdrop, .backdrop)
        }
    }

    func upcoming(at date: Date, calendar: Calendar) -> [UpNextWidgetRow] {
        // After a time-zone change, exact airings can move across the date-only rows.
        rows.compactMap { row -> (row: UpNextWidgetRow, day: Date)? in
            guard row.expiration(in: calendar) > date, let day = row.resolvedDay(in: calendar) else { return nil }
            return (row, day)
        }
        .sorted { lhs, rhs in
            if lhs.day != rhs.day { return lhs.day < rhs.day }
            return (lhs.row.airtime ?? .distantFuture) < (rhs.row.airtime ?? .distantFuture)
        }
        .map(\.row)
    }

    func relevanceDuration(at date: Date, calendar: Calendar) -> TimeInterval? {
        guard let airtime = upcoming(at: date, calendar: calendar).first?.airtime else { return nil }
        let duration = airtime.timeIntervalSince(date)
        return duration <= Self.relevanceLeadTime ? duration : nil
    }

    func entryDates(from now: Date, calendar: Calendar) -> [Date] {
        guard let last = rows.map({ $0.expiration(in: calendar) }).max(), last > now else { return [now] }
        var dates: Set<Date> = [now]
        for row in rows {
            let expiration = row.expiration(in: calendar)
            if expiration > now { dates.insert(expiration) }
            if let time = row.airtime {
                let countdownStart = time.addingTimeInterval(-86_400)
                if countdownStart > now { dates.insert(countdownStart) }
                let relevanceStart = time.addingTimeInterval(-Self.relevanceLeadTime)
                if relevanceStart > now { dates.insert(relevanceStart) }
            }
        }
        dates.insertDayBoundaries(from: now, through: last, calendar: calendar)
        return dates.sorted()
    }
}

extension Set where Element == Date {
    fileprivate mutating func insertDayBoundaries(from now: Date, through last: Date, calendar: Calendar) {
        var day = now
        while let boundary = calendar.dateInterval(of: .day, for: day)?.end, boundary > day, boundary <= last {
            insert(boundary)
            day = boundary
        }
    }
}

struct WeekAheadDay: Sendable, Equatable {
    let date: Date
    let count: Int?
    let thumbnails: [String?]
}

struct WeekAheadSchedule: Codable, Sendable, Equatable {
    /// Airings at the same instant leave the stack together.
    ///
    /// Only their first three posters can ever show.
    struct Group: Codable, Sendable, Equatable {
        let time: Date?
        var count = 0
        var thumbnails: [String?] = []
    }

    struct Day: Codable, Sendable, Equatable {
        let start: Date
        var groups: [Group] = []

        // Timeline rows are in airtime order, with date-only rows last.
        mutating func append(time: Date?, includeThumbnail: Bool = true, thumbnail: () -> String?) {
            if groups.isEmpty || groups.last?.time != time { groups.append(Group(time: time)) }
            let index = groups.count - 1
            groups[index].count += 1
            if includeThumbnail, groups[index].thumbnails.count < 3 { groups[index].thumbnails.append(thumbnail()) }
        }

        func remaining(at now: Date) -> WeekAheadDay {
            var count = 0
            var thumbnails: [String?] = []
            for group in groups where group.time.map({ $0 > now }) ?? true {
                count += group.count
                if thumbnails.count < 3 {
                    thumbnails.append(contentsOf: group.thumbnails.prefix(3 - thumbnails.count))
                }
            }
            return WeekAheadDay(date: start, count: count, thumbnails: thumbnails)
        }
    }

    let timeZone: TimeZone
    /// Ordered, covered days only.
    ///
    /// An empty group list means zero. A missing day is unknown.
    var days: [Day]

    mutating func mapImages(_ transform: (String?, WidgetPosterSize) throws -> String?) rethrows {
        for day in days.indices {
            for group in days[day].groups.indices {
                for slot in days[day].groups[group].thumbnails.indices {
                    let filename = days[day].groups[group].thumbnails[slot]
                    days[day].groups[group].thumbnails[slot] = try transform(filename, .thumbnail)
                }
            }
        }
    }

    /// Exact times travel, while untimed episodes keep their Gregorian date.
    ///
    /// A local day is known only if its civil date and every intersecting publisher day were covered.
    private func localDays(in calendar: Calendar) -> [Day] {
        guard timeZone != calendar.timeZone else { return days }
        var publisher = Calendar(identifier: .gregorian)
        publisher.timeZone = timeZone
        return days.compactMap { day in
            let components = publisher.dateComponents([.year, .month, .day], from: day.start)
            guard let date = calendar.date(from: components),
                let interval = calendar.dateInterval(of: .day, for: date)
            else { return nil }
            var local = Day(start: interval.start)
            var start = publisher.startOfDay(for: interval.start)
            while start < interval.end {
                guard let source = days.first(where: { $0.start == start }),
                    let end = publisher.dateInterval(of: .day, for: start)?.end
                else { return nil }
                for group in source.groups {
                    if let time = group.time, time >= interval.start, time < interval.end {
                        local.groups.append(group)
                    }
                }
                start = end
            }
            if let untimed = day.groups.last, untimed.time == nil { local.groups.append(untimed) }
            return local
        }
    }

    func week(at now: Date, calendar: Calendar) -> [WeekAheadDay] {
        let days = localDays(in: calendar)
        var start = calendar.startOfDay(for: now)
        guard let last = days.last, last.start >= start else { return [] }
        var result: [WeekAheadDay] = []
        for _ in 0..<7 {
            let day = days.first { $0.start == start }
            result.append(day?.remaining(at: now) ?? WeekAheadDay(date: start, count: nil, thumbnails: []))
            guard let next = calendar.dateInterval(of: .day, for: start)?.end else { break }
            start = next
        }
        return result
    }

    func entryDates(from now: Date, calendar: Calendar) -> [Date] {
        let days = localDays(in: calendar)
        guard let last = days.last, let expiry = calendar.dateInterval(of: .day, for: last.start)?.end,
            expiry > now
        else { return [now] }
        var dates: Set<Date> = [now]
        for day in days {
            for group in day.groups {
                if let time = group.time, time > now { dates.insert(time) }
            }
        }
        dates.insertDayBoundaries(from: now, through: expiry, calendar: calendar)
        return dates.sorted()
    }
}

struct UpNextWidgetRow: Codable, Sendable, Equatable, Identifiable {
    let episode: WidgetRoute.Episode
    /// Older snapshots have no season context. Keep the original route intact.
    var showsFirstSeason: Bool?
    let title: String
    let episodeTitle: String?
    /// Gregorian year, month and day, without the publisher's time zone.
    let day: DateComponents
    let airtime: Date?
    var thumbnail: String?
    var poster: String?
    var backdrop: String?

    var id: WidgetRoute.Episode { episode }

    func resolvedDay(in calendar: Calendar) -> Date? {
        if let airtime { return calendar.startOfDay(for: airtime) }
        return calendar.date(from: day)
    }

    func expiration(in calendar: Calendar) -> Date {
        if let airtime { return airtime }
        guard let date = resolvedDay(in: calendar) else { return .distantPast }
        return calendar.dateInterval(of: .day, for: date)?.end ?? date
    }

    func formattedLockScreenTime(relativeTo date: Date, calendar: Calendar, locale: Locale) -> String {
        let format = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        let today = calendar.startOfDay(for: date)
        guard let airtime else {
            return (resolvedDay(in: calendar) ?? today).formatted(format.month(.abbreviated).day())
        }
        let clock = format.hour().minute()
        if calendar.isDate(airtime, inSameDayAs: date) {
            return airtime.formatted(clock)
        }
        // Adding days can carry a skipped midnight's 01:00 start to a day that starts at 00:00.
        if let weekLater = calendar.date(byAdding: .day, value: 7, to: today),
            airtime >= calendar.startOfDay(for: weekLater)
        {
            return airtime.formatted(clock.month(.abbreviated).day())
        }
        return airtime.formatted(clock.weekday(.abbreviated))
    }
}

enum WidgetRoute: Equatable {
    struct Episode: Codable, Sendable, Hashable {
        let entryID: String
        let seriesID: Int
        let seasonNumber: Int?
        let episodeNumber: Int?
    }

    case timeline
    case library
    case entry(String)
    case episode(Episode)

    var url: URL {
        var components = URLComponents()
        components.scheme = "anishelf"
        switch self {
        case .library:
            components.host = "library"
        case .entry(let id):
            components.host = "library"
            components.queryItems = [URLQueryItem(name: "entry", value: id)]
        case .timeline:
            components.host = "timeline"
        case .episode(let episode):
            components.host = "timeline"
            components.queryItems = [
                URLQueryItem(name: "entry", value: episode.entryID),
                URLQueryItem(name: "series", value: String(episode.seriesID))
            ]
            if let season = episode.seasonNumber {
                components.queryItems?.append(URLQueryItem(name: "season", value: String(season)))
            }
            if let number = episode.episodeNumber {
                components.queryItems?.append(URLQueryItem(name: "episode", value: String(number)))
            }
        }
        return components.url!
    }

    init?(url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            components.scheme == "anishelf", components.path.isEmpty
        else { return nil }

        let items = components.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        if components.host == "library" {
            if items.isEmpty {
                self = .library
            } else {
                guard let id = value("entry"), !id.isEmpty else { return nil }
                self = .entry(id)
            }
            return
        }
        guard components.host == "timeline" else { return nil }
        guard !items.isEmpty else {
            self = .timeline
            return
        }
        guard let entryID = value("entry"), !entryID.isEmpty,
            let seriesID = value("series").flatMap(Int.init), seriesID > 0
        else { return nil }
        self = .episode(
            Episode(
                entryID: entryID,
                seriesID: seriesID,
                seasonNumber: value("season").flatMap(Int.init),
                episodeNumber: value("episode").flatMap(Int.init)
            )
        )
    }
}
