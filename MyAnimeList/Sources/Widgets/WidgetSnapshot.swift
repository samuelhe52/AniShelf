//
//  WidgetSnapshot.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

import Foundation

enum WidgetSnapshotKind: String, CaseIterable {
    case upNext = "UpNext"
    case continueWatching = "ContinueWatching"
    case fromYourShelf = "FromYourShelf"
}

struct WidgetSnapshotFiles: Sendable {
    static let appGroup = "group.com.samuelhe.MyAnimeList"
    let directory: URL

    static var shared: Self? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
            .map { Self(directory: $0.appendingPathComponent("Widgets", isDirectory: true)) }
    }

    var images: URL { directory.appendingPathComponent("Images", isDirectory: true) }

    func snapshot(_ kind: WidgetSnapshotKind) -> URL {
        directory.appendingPathComponent("\(kind.rawValue).json")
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

struct UpNextWidgetSnapshot: WidgetSnapshot {
    static let kind = WidgetSnapshotKind.upNext
    private static let relevanceLeadTime: TimeInterval = 3_600
    let version: Int
    let hasTrackedShows: Bool
    /// Broadcast Airtimes is off in the app, which then looks up no airings.
    let airtimesOff: Bool
    private(set) var rows: [UpNextWidgetRow]

    init(hasTrackedShows: Bool, rows: [UpNextWidgetRow], airtimesOff: Bool = false) {
        version = Self.currentVersion
        self.hasTrackedShows = hasTrackedShows
        self.airtimesOff = airtimesOff
        self.rows = rows
    }

    mutating func mapImages(_ transform: (String?, WidgetPosterSize) throws -> String?) rethrows {
        for index in rows.indices {
            rows[index].thumbnail = try transform(rows[index].thumbnail, .thumbnail)
            rows[index].poster = try transform(rows[index].poster, .poster)
        }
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
        var day = now
        while let boundary = calendar.dateInterval(of: .day, for: day)?.end, boundary > day, boundary <= last {
            dates.insert(boundary)
            day = boundary
        }
        return dates.sorted()
    }
}

struct UpNextWidgetRow: Codable, Sendable, Equatable, Identifiable {
    let episode: WidgetRoute.Episode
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
