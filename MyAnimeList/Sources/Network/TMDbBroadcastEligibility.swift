//
//  TMDbBroadcastEligibility.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/8/12.
//

import DataProvider
import Foundation

struct TMDbSeriesExternalIDs: Equatable, Sendable, Codable {
    let tvdbID: Int?
    let imdbID: String?
}

struct TMDbCalendarDate: Hashable, Sendable, Comparable, Codable {
    let year: Int
    let month: Int
    let day: Int

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    init(_ date: Date, in calendar: Calendar) {
        self.init(
            year: calendar.component(.year, from: date),
            month: calendar.component(.month, from: date),
            day: calendar.component(.day, from: date)
        )
    }

    func date(in calendar: Calendar) -> Date? {
        calendar.date(from: DateComponents(year: year, month: month, day: day))
    }

    init?(providerValue: String?) {
        guard let providerValue else { return nil }
        let components = providerValue.split(separator: "-", omittingEmptySubsequences: false)
        guard
            components.count == 3,
            let year = Int(components[0]),
            let month = Int(components[1]),
            let day = Int(components[2])
        else {
            return nil
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let dateComponents = DateComponents(year: year, month: month, day: day)
        guard let date = calendar.date(from: dateComponents) else {
            return nil
        }
        let validatedComponents = calendar.dateComponents([.year, .month, .day], from: date)
        guard
            validatedComponents.year == year,
            validatedComponents.month == month,
            validatedComponents.day == day
        else { return nil }

        self.init(year: year, month: month, day: day)
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.year != rhs.year { return lhs.year < rhs.year }
        if lhs.month != rhs.month { return lhs.month < rhs.month }
        return lhs.day < rhs.day
    }
}

struct TMDbNextEpisodeSchedule: Equatable, Sendable, Codable {
    let seasonNumber: Int
    let airDate: TMDbCalendarDate?
    var episodeNumber: Int? = nil
    var name: String? = nil
    var overview: String? = nil
    var stillPath: String? = nil
}

struct TMDbSeriesBroadcastSchedule: Equatable, Sendable, Codable {
    let firstAirDate: TMDbCalendarDate?
    let nextEpisode: TMDbNextEpisodeSchedule?
    let lastEpisode: TMDbNextEpisodeSchedule?
    let seasonAirDates: [Int: TMDbCalendarDate]

    init(
        firstAirDate: TMDbCalendarDate?,
        nextEpisode: TMDbNextEpisodeSchedule?,
        lastEpisode: TMDbNextEpisodeSchedule? = nil,
        seasonAirDates: [Int: TMDbCalendarDate]
    ) {
        self.firstAirDate = firstAirDate
        self.nextEpisode = nextEpisode
        self.lastEpisode = lastEpisode
        self.seasonAirDates = seasonAirDates
    }
}

struct TMDbSeriesBroadcastDetails: Equatable, Sendable, Codable {
    let schedule: TMDbSeriesBroadcastSchedule
    let externalIDs: TMDbSeriesExternalIDs
    let episodeCount: Int?
    let seasonEpisodeCounts: [Int: Int]

    /// Excluded from the disk record so a cache read cannot replay old library text.
    struct Metadata: Equatable, Sendable {
        let language: Language
        let requestedAt: ContinuousClock.Instant
        let name: String?
        let overview: String?
        let homepage: URL?
        let firstAirDate: Date?
    }
    var metadata: Metadata?

    private enum CodingKeys: CodingKey {
        case schedule, externalIDs, episodeCount, seasonEpisodeCounts
    }

    init(
        schedule: TMDbSeriesBroadcastSchedule,
        externalIDs: TMDbSeriesExternalIDs,
        episodeCount: Int? = nil,
        seasonEpisodeCounts: [Int: Int] = [:]
    ) {
        self.schedule = schedule
        self.externalIDs = externalIDs
        self.episodeCount = episodeCount
        self.seasonEpisodeCounts = seasonEpisodeCounts
    }
}

struct TMDbAiringEvidence: Equatable, Sendable {
    enum Basis: Equatable, Sendable {
        case nextEpisode
        case seriesPremiere
        case seasonPremiere
        case recentEpisode
    }

    let airDate: TMDbCalendarDate
    let basis: Basis
}

enum TMDbBroadcastEligibilityResult: Equatable, Sendable {
    case eligible(
        externalIDs: TMDbSeriesExternalIDs,
        airingEvidence: TMDbAiringEvidence
    )
    case ineligible
}

struct TMDbBroadcastEligibilityChecker: Sendable {
    /// TMDb can briefly clear `next_episode_to_air` after an episode airs.
    ///
    /// Because its air dates have no time component, round the proposed two-and-a-half-week
    /// grace period up.
    static let recentEpisodeGracePeriodDays = 18

    private let fetchSeriesDetails: @Sendable (Int) async throws -> TMDbSeriesBroadcastDetails
    private let cache: TMDbBroadcastDetailsCache
    private let cacheLifetime: TimeInterval

    init() {
        self.init { tmdbSeriesID in
            try await InfoFetcher().tvSeriesBroadcastDetails(tmdbID: tmdbSeriesID)
        }
    }

    init(infoFetcher: InfoFetcher, language: Language = .resolvedAnimeInfoLanguage()) {
        self.init { tmdbSeriesID in
            try await infoFetcher.tvSeriesBroadcastDetails(tmdbID: tmdbSeriesID, language: language)
        }
    }

    init(
        fetchSeriesDetails:
            @escaping @Sendable (Int) async throws
            -> TMDbSeriesBroadcastDetails,
        cacheLifetime: TimeInterval = 60
    ) {
        self.fetchSeriesDetails = fetchSeriesDetails
        self.cacheLifetime = cacheLifetime
        self.cache = TMDbBroadcastDetailsCache(lifetime: cacheLifetime)
    }

    func forDetailSession() -> Self {
        Self(fetchSeriesDetails: fetchSeriesDetails, cacheLifetime: cacheLifetime)
    }

    func check(
        entryType: AnimeType,
        tmdbSeriesID: Int,
        now: Date = .now,
        calendar: Calendar = .autoupdatingCurrent
    ) async throws -> TMDbBroadcastEligibilityResult {
        try await checkWithDetails(
            entryType: entryType,
            tmdbSeriesID: tmdbSeriesID,
            now: now,
            calendar: calendar
        ).result
    }

    func checkWithDetails(
        entryType: AnimeType,
        tmdbSeriesID: Int,
        now: Date = .now,
        calendar: Calendar = .autoupdatingCurrent
    ) async throws -> (result: TMDbBroadcastEligibilityResult, details: TMDbSeriesBroadcastDetails?) {
        guard entryType != .movie else { return (.ineligible, nil) }

        let details = try await seriesDetails(tmdbSeriesID: tmdbSeriesID)
        return (check(entryType: entryType, details: details, now: now, calendar: calendar), details)
    }

    func seriesDetails(tmdbSeriesID: Int) async throws -> TMDbSeriesBroadcastDetails {
        try await cache.details(for: tmdbSeriesID, fetch: fetchSeriesDetails)
    }

    func check(
        entryType: AnimeType,
        details: TMDbSeriesBroadcastDetails,
        now: Date,
        calendar: Calendar
    ) -> TMDbBroadcastEligibilityResult {
        Self.evaluate(entryType: entryType, details: details, now: now, calendar: calendar)
    }

    /// Decides eligibility from details already in hand, without a request.
    static func evaluate(
        entryType: AnimeType,
        details: TMDbSeriesBroadcastDetails,
        now: Date,
        calendar: Calendar
    ) -> TMDbBroadcastEligibilityResult {
        let schedule = details.schedule
        let todayComponents = calendar.dateComponents([.year, .month, .day], from: now)
        guard
            let year = todayComponents.year,
            let month = todayComponents.month,
            let day = todayComponents.day
        else {
            return .ineligible
        }
        let today = TMDbCalendarDate(year: year, month: month, day: day)
        let isTodayOrLater: (TMDbCalendarDate?) -> Bool = { date in
            date.map { $0 >= today } ?? false
        }
        let recentEpisodeCutoff = calendar.date(
            byAdding: .day,
            value: -Self.recentEpisodeGracePeriodDays,
            to: now
        ).flatMap { cutoff -> TMDbCalendarDate? in
            let components = calendar.dateComponents([.year, .month, .day], from: cutoff)
            guard
                let year = components.year,
                let month = components.month,
                let day = components.day
            else { return nil }
            return TMDbCalendarDate(year: year, month: month, day: day)
        }
        let isRecent: (TMDbCalendarDate?) -> Bool = { date in
            guard let date, let recentEpisodeCutoff else { return false }
            return date >= recentEpisodeCutoff && date <= today
        }

        let airingEvidence: TMDbAiringEvidence?
        switch entryType {
        case .series:
            if let airDate = schedule.nextEpisode?.airDate, isTodayOrLater(airDate) {
                airingEvidence = TMDbAiringEvidence(
                    airDate: airDate,
                    basis: .nextEpisode
                )
            } else if let airDate = schedule.firstAirDate, isTodayOrLater(airDate) {
                airingEvidence = TMDbAiringEvidence(
                    airDate: airDate,
                    basis: .seriesPremiere
                )
            } else if let airDate = schedule.lastEpisode?.airDate, isRecent(airDate) {
                airingEvidence = TMDbAiringEvidence(
                    airDate: airDate,
                    basis: .recentEpisode
                )
            } else {
                airingEvidence = nil
            }
        case .season(let seasonNumber, _):
            if schedule.nextEpisode?.seasonNumber == seasonNumber,
                let airDate = schedule.nextEpisode?.airDate,
                isTodayOrLater(airDate)
            {
                airingEvidence = TMDbAiringEvidence(
                    airDate: airDate,
                    basis: .nextEpisode
                )
            } else if let airDate = schedule.seasonAirDates[seasonNumber],
                isTodayOrLater(airDate)
            {
                airingEvidence = TMDbAiringEvidence(
                    airDate: airDate,
                    basis: .seasonPremiere
                )
            } else if schedule.lastEpisode?.seasonNumber == seasonNumber,
                let airDate = schedule.lastEpisode?.airDate,
                isRecent(airDate)
            {
                airingEvidence = TMDbAiringEvidence(
                    airDate: airDate,
                    basis: .recentEpisode
                )
            } else {
                airingEvidence = nil
            }
        case .movie:
            airingEvidence = nil
        }

        guard let airingEvidence else { return .ineligible }
        return .eligible(externalIDs: details.externalIDs, airingEvidence: airingEvidence)
    }
}

private actor TMDbBroadcastDetailsCache {
    private struct InFlight {
        let id: UUID
        let task: Task<TMDbSeriesBroadcastDetails, Error>
    }

    private let lifetime: TimeInterval
    private var cached: [Int: (details: TMDbSeriesBroadcastDetails, fetchedAt: Date)] = [:]
    private var inFlight: [Int: InFlight] = [:]

    init(lifetime: TimeInterval) {
        self.lifetime = lifetime
    }

    func details(
        for tmdbSeriesID: Int,
        fetch: @escaping @Sendable (Int) async throws -> TMDbSeriesBroadcastDetails
    ) async throws -> TMDbSeriesBroadcastDetails {
        if let cached = cached[tmdbSeriesID],
            Date().timeIntervalSince(cached.fetchedAt) < lifetime
        {
            return cached.details
        }

        let request: InFlight
        if let existing = inFlight[tmdbSeriesID] {
            request = existing
        } else {
            request = InFlight(id: UUID(), task: Task { try await fetch(tmdbSeriesID) })
            inFlight[tmdbSeriesID] = request
        }
        do {
            let details = try await request.task.value
            if inFlight[tmdbSeriesID]?.id == request.id {
                inFlight[tmdbSeriesID] = nil
                cached[tmdbSeriesID] = (details, Date())
            }
            return details
        } catch {
            if inFlight[tmdbSeriesID]?.id == request.id {
                inFlight[tmdbSeriesID] = nil
            }
            throw error
        }
    }
}

extension InfoFetcher {
    func tvSeriesBroadcastDetails(
        tmdbID: Int, language: Language = .resolvedAnimeInfoLanguage()
    ) async throws -> TMDbSeriesBroadcastDetails {
        let requestedAt = ContinuousClock.now
        let data = try await tmdbResponseData(
            path: "/tv/\(tmdbID)",
            queryItems: [
                URLQueryItem(name: "language", value: language.rawValue),
                URLQueryItem(name: "append_to_response", value: "external_ids")
            ]
        )
        return try JSONDecoder().decode(TMDbSeriesBroadcastResponse.self, from: data)
            .value(seriesID: tmdbID, language: language, requestedAt: requestedAt)
    }
}

struct TMDbSeriesBroadcastResponse: Decodable {
    let id: Int?
    let name: String?
    let overview: String?
    let homepage: String?
    let firstAirDate: String?
    let nextEpisodeToAir: TMDbNextEpisodeResponse?
    let lastEpisodeToAir: TMDbNextEpisodeResponse?
    let seasons: [TMDbSeasonScheduleResponse]
    let externalIDs: TMDbSeriesExternalIDsResponse?
    let episodeCount: Int?

    private enum CodingKeys: String, CodingKey {
        case id, name, overview, homepage
        case firstAirDate = "first_air_date"
        case nextEpisodeToAir = "next_episode_to_air"
        case lastEpisodeToAir = "last_episode_to_air"
        case seasons
        case externalIDs = "external_ids"
        case episodeCount = "number_of_episodes"
    }

    func value(
        seriesID: Int, language: Language, requestedAt: ContinuousClock.Instant,
        timeZone: TimeZone = .autoupdatingCurrent
    ) throws -> TMDbSeriesBroadcastDetails {
        if let id, id != seriesID { throw URLError(.badServerResponse) }
        var details = TMDbSeriesBroadcastDetails(
            schedule: TMDbSeriesBroadcastSchedule(
                firstAirDate: TMDbCalendarDate(providerValue: firstAirDate),
                nextEpisode: nextEpisodeToAir?.value,
                lastEpisode: lastEpisodeToAir?.value,
                seasonAirDates: Dictionary(
                    uniqueKeysWithValues: seasons.compactMap { season in
                        TMDbCalendarDate(providerValue: season.airDate).map {
                            (season.seasonNumber, $0)
                        }
                    }
                )
            ),
            externalIDs: TMDbSeriesExternalIDs(
                tvdbID: externalIDs?.tvdbID,
                imdbID: externalIDs?.imdbID?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .nilIfEmpty
            ),
            episodeCount: episodeCount,
            seasonEpisodeCounts: Dictionary(
                uniqueKeysWithValues: seasons.compactMap { season in
                    season.episodeCount.map { (season.seasonNumber, $0) }
                }
            )
        )
        let link = homepage?.nilIfEmpty.flatMap { URL(string: $0) }
        // Match JSONDecoder+TMDb for the library. The schedule keeps its calendar day.
        let dateStrategy = Date.ParseStrategy(
            format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)",
            locale: Locale(identifier: "en_US_POSIX"),
            timeZone: timeZone
        )
        details.metadata = .init(
            language: language, requestedAt: requestedAt, name: name?.nilIfEmpty,
            overview: overview?.nilIfEmpty, homepage: link?.host == nil ? nil : link,
            firstAirDate: firstAirDate.flatMap { try? Date($0, strategy: dateStrategy) }
        )
        return details
    }
}

struct TMDbNextEpisodeResponse: Decodable {
    let seasonNumber: Int
    let airDate: String?
    let episodeNumber: Int?
    let name: String?
    let overview: String?
    let stillPath: String?

    private enum CodingKeys: String, CodingKey {
        case seasonNumber = "season_number"
        case airDate = "air_date"
        case episodeNumber = "episode_number"
        case name, overview
        case stillPath = "still_path"
    }

    var value: TMDbNextEpisodeSchedule {
        TMDbNextEpisodeSchedule(
            seasonNumber: seasonNumber,
            airDate: TMDbCalendarDate(providerValue: airDate),
            episodeNumber: episodeNumber,
            name: name?.nilIfEmpty,
            overview: overview?.nilIfEmpty,
            stillPath: stillPath
        )
    }
}

struct TMDbSeasonScheduleResponse: Decodable {
    let seasonNumber: Int
    let airDate: String?
    let episodeCount: Int?

    private enum CodingKeys: String, CodingKey {
        case seasonNumber = "season_number"
        case airDate = "air_date"
        case episodeCount = "episode_count"
    }
}

struct TMDbSeriesExternalIDsResponse: Decodable {
    let tvdbID: Int?
    let imdbID: String?

    private enum CodingKeys: String, CodingKey {
        case tvdbID = "tvdb_id"
        case imdbID = "imdb_id"
    }
}
