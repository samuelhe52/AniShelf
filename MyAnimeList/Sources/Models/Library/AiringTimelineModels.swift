//
//  AiringTimelineModels.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/5.
//

import DataProvider
import Foundation

enum AiringTimelinePolicy {
    /// The farthest the timeline reaches back, in days. The disk cache evicts after the same span.
    static let backDays = 90
    /// The timeline always reaches at least this many days past today.
    static let minimumForwardDays = 6
    /// A record with an episode today or later is refetched after this age.
    static let openRecordMaxAge: TimeInterval = 12 * 60 * 60
    /// A record with no upcoming date is refetched after this age, to find a new season.
    static let closedRecordMaxAge: TimeInterval = 7 * 24 * 60 * 60
}

// MARK: - Query

struct AiringTimelineQuery: Equatable, Sendable {
    let candidates: Set<LibraryEntryIdentity>
    let language: Language
    let fetcherID: ObjectIdentifier
    let today: Date
    let calendar: Calendar

    init(
        candidates: Set<LibraryEntryIdentity>, language: Language, fetcherID: ObjectIdentifier,
        now: Date = .now, timeZone: TimeZone = .current
    ) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        self.candidates = candidates
        self.language = language
        self.fetcherID = fetcherID
        self.calendar = calendar
        today = calendar.startOfDay(for: now)
    }

    /// The reminder gate, applied to library data only: no request decides it.
    static func candidate(
        identity: LibraryEntryIdentity, status: AnimeEntry.WatchStatus, seriesStatus: String?
    ) -> LibraryEntryIdentity? {
        guard status == .watching || status == .planToWatch,
            EntryDetailBroadcastModel.passesPreliminaryGate(entryType: identity.entryType, seriesStatus: seriesStatus)
        else { return nil }
        return identity
    }

    var entriesBySeries: [Int: [LibraryEntryIdentity]] {
        var result: [Int: [LibraryEntryIdentity]] = [:]
        for entry in candidates {
            guard let seriesID = entry.parentSeriesID ?? entry.tmdbID else { continue }
            result[seriesID, default: []].append(entry)
        }
        return result
    }

    var calendarToday: TMDbCalendarDate { TMDbCalendarDate(today, in: calendar) }

    var floorDay: Date { calendar.date(byAdding: .day, value: -AiringTimelinePolicy.backDays, to: today)! }

    /// The entry that holds the airing season, else the newest season entry.
    static func entry(in candidates: [LibraryEntryIdentity], airingSeason: Int?) -> LibraryEntryIdentity? {
        candidates.max { lhs, rhs in
            let lhsSeason = lhs.entryType.seasonNumber ?? -1
            let rhsSeason = rhs.entryType.seasonNumber ?? -1
            if (lhsSeason == airingSeason) != (rhsSeason == airingSeason) {
                return rhsSeason == airingSeason
            }
            if lhsSeason != rhsSeason { return lhsSeason < rhsSeason }
            return lhs.rawID < rhs.rawID
        }
    }
}

extension LibraryStore {
    /// Watching and plan-to-watch entries by identity. Rows read their entry here: a lookup
    /// through the repository is a SwiftData fetch, once per row on each update.
    var airingTimelineEntries: [LibraryEntryIdentity: AnimeEntry] {
        Dictionary(
            library.lazy
                .filter { $0.watchStatus == .watching || $0.watchStatus == .planToWatch }
                .map { ($0.libraryIdentity, $0) },
            uniquingKeysWith: { first, second in
                AnimeEntryDuplicateResolver.preferredEntry(from: [first, second]) ?? first
            }
        )
    }

    func airingTimelineQuery(
        entries: [LibraryEntryIdentity: AnimeEntry], now: Date = .now, timeZone: TimeZone = .current
    ) -> AiringTimelineQuery {
        AiringTimelineQuery(
            candidates: Set(
                entries.values.lazy
                    .compactMap {
                        AiringTimelineQuery.candidate(
                            identity: $0.libraryIdentity, status: $0.watchStatus, seriesStatus: $0.detail?.status
                        )
                    }),
            language: language,
            fetcherID: ObjectIdentifier(infoFetcher),
            now: now,
            timeZone: timeZone
        )
    }
}

// MARK: - Cached Record

/// One show's provider data, as the disk cache stores it.
struct AiringTimelineShowRecord: Codable, Sendable, Equatable {
    struct TVMazePart: Codable, Sendable, Equatable {
        /// `nil` when no saved or ID-based match exists. The miss is cached like a hit.
        let show: TVMazeShow?
        let fetchedAt: Date
        let episodes: [TVMazeNextEpisodeAiring]
    }

    let seriesID: Int
    let fetchedAt: Date
    let details: TMDbSeriesBroadcastDetails
    /// The seasons this record fetched; the next request appends them.
    let seasonNumbers: [Int]
    /// Dated episodes of those seasons, from the back limit on.
    let episodes: [TMDbNextEpisodeSchedule]
    var tvMaze: TVMazePart?
    /// The `Language` raw value of the TMDb text. Dates do not depend on it, so a record in
    /// another language still draws, and refetches.
    var languageCode: String? = nil

    /// The season the next episode, an upcoming premiere, or the last episode belongs to.
    static func airingSeason(of schedule: TMDbSeriesBroadcastSchedule, today: TMDbCalendarDate) -> Int? {
        if let season = schedule.nextEpisode?.seasonNumber { return season }
        let premiere = schedule.seasonAirDates
            .filter { $0.key > 0 && $0.value >= today }
            .min { lhs, rhs in lhs.value == rhs.value ? lhs.key < rhs.key : lhs.value < rhs.value }
        return premiere?.key ?? schedule.lastEpisode?.seasonNumber
    }

    /// The airing season, plus the previous one while its last episode is inside the back limit.
    static func neededSeasons(
        of schedule: TMDbSeriesBroadcastSchedule, today: TMDbCalendarDate, floor: TMDbCalendarDate
    ) -> [Int] {
        var seasons: [Int] = []
        if let airing = airingSeason(of: schedule, today: today) { seasons.append(airing) }
        if let last = schedule.lastEpisode, let date = last.airDate, date >= floor,
            !seasons.contains(last.seasonNumber)
        {
            seasons.append(last.seasonNumber)
        }
        return seasons
    }

    func hasUpcomingDate(today: TMDbCalendarDate) -> Bool {
        details.schedule.nextEpisode != nil
            || episodes.contains { ($0.airDate ?? today) >= today }
            || details.schedule.seasonAirDates.values.contains { $0 >= today }
    }

    func tmdbNeedsRefetch(now: Date, today: TMDbCalendarDate, language: Language? = nil) -> Bool {
        if let language, languageCode != language.rawValue { return true }
        let age = now.timeIntervalSince(fetchedAt)
        let maxAge =
            hasUpcomingDate(today: today)
            ? AiringTimelinePolicy.openRecordMaxAge : AiringTimelinePolicy.closedRecordMaxAge
        return age < 0 || age > maxAge
    }

    /// Aired times do not change, so only an open schedule makes the TVMaze part stale.
    func tvMazeIsStale(now: Date, today: TMDbCalendarDate) -> Bool {
        guard let tvMaze else { return true }
        let age = now.timeIntervalSince(tvMaze.fetchedAt)
        return age < 0 || (age > AiringTimelinePolicy.openRecordMaxAge && hasUpcomingDate(today: today))
    }
}

// MARK: - Pairing

struct AiringTimelineEpisodeKey: Hashable {
    let seasonNumber: Int
    let episodeNumber: Int

    init?(_ episode: TMDbNextEpisodeSchedule) {
        guard let number = episode.episodeNumber else { return nil }
        seasonNumber = episode.seasonNumber
        episodeNumber = number
    }
}

enum AiringTimelinePairing {
    /// Pairs TMDb episodes with TVMaze airings on the same broadcast day.
    ///
    /// Episode numbers never take part (051): the providers number long shows differently. A
    /// TVMaze airing before 05:00 provider time also matches the previous day, as in
    /// `BroadcastAvailability`. A day pairs only when both providers list the same count, and
    /// never with an airing that could belong to two TMDb days.
    static func pair(
        tmdb: [TMDbNextEpisodeSchedule], tvMaze: [TVMazeNextEpisodeAiring], timeZone: TimeZone
    ) -> [AiringTimelineEpisodeKey: Date] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let tmdbByDay = Dictionary(grouping: tmdb.filter { $0.airDate != nil && $0.episodeNumber != nil }) {
            $0.airDate!
        }

        let candidates: [(stamp: Date, days: Set<TMDbCalendarDate>)] = tvMaze.map { airing in
            var days: Set<TMDbCalendarDate> = [TMDbCalendarDate(airing.airStamp, in: calendar)]
            if calendar.component(.hour, from: airing.airStamp) < 5,
                let previous = calendar.date(byAdding: .day, value: -1, to: airing.airStamp)
            {
                days.insert(TMDbCalendarDate(previous, in: calendar))
            }
            return (airing.airStamp, days.filter { tmdbByDay[$0] != nil })
        }

        var result: [AiringTimelineEpisodeKey: Date] = [:]
        for (day, episodes) in tmdbByDay {
            let matches = candidates.filter { $0.days.contains(day) }
            guard matches.count == episodes.count, matches.allSatisfy({ $0.days.count == 1 }) else { continue }
            let ordered = episodes.sorted { ($0.episodeNumber ?? 0) < ($1.episodeNumber ?? 0) }
            for (episode, match) in zip(ordered, matches.map(\.stamp).sorted()) {
                if let key = AiringTimelineEpisodeKey(episode) { result[key] = match }
            }
        }
        return result
    }
}

extension TMDbNextEpisodeSchedule {
    /// TMDb fills unnamed episodes with labels that only repeat the number.
    var meaningfulName: String? {
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
        guard let number = episodeNumber else { return name }
        let compact = name.filter { !$0.isWhitespace }.lowercased()
        let placeholders = ["episode\(number)", "第\(number)集", "第\(number)話", "第\(number)话", "\(number)"]
        return placeholders.contains(compact) ? nil : name
    }
}

// MARK: - Rows

struct AiringTimelineRow: Identifiable, Equatable {
    enum Kind: Equatable {
        case exact(show: TVMazeShow, airStamp: Date, dateAssessment: BroadcastDateAssessment)
        /// The evidence is present only when "Find Exact Time" applies: the show has no TVMaze match.
        case expected(TMDbAiringEvidence?)
        case aired

        init?(availability: BroadcastAvailability) {
            switch availability {
            case .tvMazeNextAiring(let show, let airing, let assessment):
                self = .exact(show: show, airStamp: airing.airStamp, dateAssessment: assessment)
            case .tmdbExpected(let evidence):
                self = .expected(evidence)
            case .unavailable:
                return nil
            }
        }

        var exactTime: Date? {
            guard case .exact(_, let time, _) = self else { return nil }
            return time
        }

        func isAired(at now: Date) -> Bool {
            switch self {
            case .exact(_, let time, _): time <= now
            case .expected: false
            case .aired: true
            }
        }

        func isVerifiedAired(at now: Date) -> Bool {
            switch self {
            case .exact(_, _, .agrees), .aired: isAired(at: now)
            case .exact, .expected: false
            }
        }
    }

    struct ID: Hashable, Sendable {
        let seriesID: Int
        let seasonNumber: Int?
        let episodeNumber: Int?
    }

    let seriesID: Int
    let entryID: LibraryEntryIdentity
    let day: Date
    let episode: TMDbNextEpisodeSchedule?
    let kind: Kind
    /// A TVMaze request for this show is in flight, so a time can still arrive.
    var isTimePending = false
    var hasLaterSeason = false

    /// The matched entry may belong to a different season. It can inform visibility only.
    func airingNumber(for entry: AnimeEntry) -> AiringEpisodeNumber? {
        guard let episode, let number = episode.episodeNumber else { return nil }
        let showFirst =
            episode.seasonNumber == 1
            && (hasLaterSeason || entry.type.seasonNumber != nil
                || (entry.detail?.seasonCount ?? 0) > 1
                || entry.detail?.seasons.contains(where: { $0.seasonNumber > 1 }) == true)
        return AiringEpisodeNumber(season: episode.seasonNumber, episode: number, showsFirstSeason: showFirst)
    }

    var id: ID {
        ID(
            seriesID: seriesID,
            seasonNumber: episode?.seasonNumber,
            episodeNumber: episode?.episodeNumber
        )
    }
}

struct AiringTimelineDay: Identifiable, Equatable {
    let date: Date
    let rows: [AiringTimelineRow]
    var id: Date { date }
}

struct AiringTimelineContent: Equatable {
    let today: Date
    let days: [AiringTimelineDay]
    /// Every day from the first season start (at most `backDays` back) to the last known episode.
    let stripDays: [Date]
    /// Cached rows can still appear while widget counts wait for fresh records for every show.
    var hasCompleteSchedule = true

    static func empty(today: Date) -> Self {
        Self(today: today, days: [], stripDays: [])
    }

    /// The days in view before the reader scrolls: yesterday through eight days ahead, and on
    /// through the day that completes a screenful of rows from yesterday. The list leaves out days
    /// without rows, so with few airings, rows weeks ahead open it.
    func openingDays(calendar: Calendar, screenRows: Int = 10) -> ClosedRange<Date> {
        let first = calendar.date(byAdding: .day, value: -1, to: today)!
        var last = calendar.date(byAdding: .day, value: 8, to: today)!
        var count = 0
        for day in days where day.date >= first && count < screenRows {
            count += day.rows.count
            last = max(last, day.date)
        }
        return first...last
    }
}

enum AiringTimelineBuilder {
    private typealias Kind = AiringTimelineRow.Kind

    static func content(
        records: [Int: AiringTimelineShowRecord], query: AiringTimelineQuery, now: Date,
        pendingTVMaze: Set<Int> = []
    ) -> AiringTimelineContent {
        var rows: [AiringTimelineRow] = []
        var hasCompleteSchedule = true
        let today = query.calendarToday
        for (seriesID, entries) in query.entriesBySeries {
            guard let record = records[seriesID] else {
                hasCompleteSchedule = false
                continue
            }
            if record.tmdbNeedsRefetch(now: now, today: today) {
                hasCompleteSchedule = false
            }
            rows += self.rows(for: record, entries: entries, query: query, now: now).map { row in
                var row = row
                row.isTimePending = pendingTVMaze.contains(seriesID) && row.kind.exactTime == nil
                return row
            }
        }

        let calendar = query.calendar
        let floor = query.floorDay
        rows.removeAll { $0.day < floor }
        let grouped = Dictionary(grouping: rows, by: \.day)
        let days = grouped.keys.sorted().map { date in
            let sorted = grouped[date, default: []].sorted { lhs, rhs in
                let lhsTime = lhs.kind.exactTime ?? .distantFuture
                let rhsTime = rhs.kind.exactTime ?? .distantFuture
                if lhsTime != rhsTime { return lhsTime < rhsTime }
                if lhs.seriesID != rhs.seriesID { return lhs.seriesID < rhs.seriesID }
                return (lhs.episode?.episodeNumber ?? 0) < (rhs.episode?.episodeNumber ?? 0)
            }
            return AiringTimelineDay(date: date, rows: sorted)
        }

        let minimumLast = calendar.date(
            byAdding: .day, value: AiringTimelinePolicy.minimumForwardDays, to: query.today)!
        let first = min(query.today, days.first?.date ?? query.today)
        let last = max(minimumLast, days.last?.date ?? minimumLast)
        var stripDays: [Date] = []
        var day = first
        while day <= last {
            stripDays.append(day)
            // A day starting at 01:00 after a skipped midnight can still end at midnight.
            guard let next = calendar.dateInterval(of: .day, for: day)?.end, next > day else { break }
            day = next
        }
        return AiringTimelineContent(
            today: query.today, days: days, stripDays: stripDays, hasCompleteSchedule: hasCompleteSchedule
        )
    }

    static func rows(
        for record: AiringTimelineShowRecord, entries: [LibraryEntryIdentity], query: AiringTimelineQuery, now: Date
    ) -> [AiringTimelineRow] {
        let calendar = query.calendar
        let today = query.calendarToday
        let schedule = record.details.schedule
        let airingSeason = AiringTimelineShowRecord.airingSeason(of: schedule, today: today)
        guard let mainEntry = AiringTimelineQuery.entry(in: entries, airingSeason: airingSeason) else { return [] }

        let show = record.tvMaze?.show
        var evidence: TMDbAiringEvidence?
        if case .eligible(_, let airingEvidence) = TMDbBroadcastEligibilityChecker.evaluate(
            entryType: mainEntry.entryType, details: record.details, now: now, calendar: calendar
        ) {
            evidence = airingEvidence
        }
        // The next episode keeps the reminder rule, including its "time unverified" flag.
        let availability = evidence.map { BroadcastAvailability(resolvedShow: show, tmdbEvidence: $0) }
        let findEvidence = show == nil && evidence?.basis != .recentEpisode ? evidence : nil
        let nextKey =
            evidence?.basis == .nextEpisode ? schedule.nextEpisode.flatMap(AiringTimelineEpisodeKey.init) : nil
        let pairs =
            show?.timeZone.map { timeZone in
                AiringTimelinePairing.pair(
                    tmdb: record.episodes, tvMaze: record.tvMaze?.episodes ?? [], timeZone: timeZone
                )
            } ?? [:]

        let pairedTimes = Set(pairs.values)
        func entry(season: Int) -> LibraryEntryIdentity {
            AiringTimelineQuery.entry(in: entries, airingSeason: season) ?? mainEntry
        }
        func nextKind() -> Kind? {
            switch availability {
            case .tvMazeNextAiring(let show, let airing, let assessment):
                .exact(show: show, airStamp: airing.airStamp, dateAssessment: assessment)
            case .tmdbExpected: .expected(findEvidence)
            case .unavailable, nil: nil
            }
        }
        var rows: [AiringTimelineRow] = []
        var seen: Set<AiringTimelineRow.ID> = []
        let hasLaterSeason =
            schedule.seasonAirDates.keys.contains { $0 > 1 }
            || (airingSeason ?? 0) > 1 || record.episodes.contains { $0.seasonNumber > 1 }
        func append(_ row: AiringTimelineRow) {
            guard seen.insert(row.id).inserted else { return }
            var row = row
            row.hasLaterSeason = hasLaterSeason
            rows.append(row)
        }

        for episode in record.episodes {
            guard let date = episode.airDate, let tmdbDay = date.date(in: calendar),
                let key = AiringTimelineEpisodeKey(episode)
            else { continue }
            let kind: Kind
            // A paired time wins over the next-episode rule: after an episode airs, TMDb can still
            // name it next while TVMaze has moved on, and the rule then fell back to its TMDb date.
            if let show, let stamp = pairs[key] {
                kind = .exact(show: show, airStamp: stamp, dateAssessment: .agrees)
            } else if key == nextKey, let next = nextKind(),
                // TVMaze can still name an aired episode next after TMDb moved on; its time is
                // that episode's, paired above.
                !(next.exactTime.map(pairedTimes.contains) ?? false)
            {
                kind = next
            } else if date < today || (date == today && isAiredOnTMDb(episode, last: schedule.lastEpisode)) {
                kind = .aired
            } else {
                kind = .expected(findEvidence)
            }
            let day = kind.exactTime.map(calendar.startOfDay(for:)) ?? tmdbDay
            append(
                .init(
                    seriesID: record.seriesID, entryID: entry(season: key.seasonNumber), day: day, episode: episode,
                    kind: kind))
        }

        // TMDb can lack the episode list (a premiere) or have cleared the next episode while
        // TVMaze still lists it. There is at most one unnumbered row per show, whose identity
        // can therefore survive a change of date.
        if let kind = nextKind(), let evidence {
            let episode = evidence.basis == .nextEpisode ? schedule.nextEpisode : nil
            let day = kind.exactTime.map(calendar.startOfDay(for:)) ?? evidence.airDate.date(in: calendar)
            let covered = rows.contains { row in
                if let time = kind.exactTime { return row.kind.exactTime == time }
                return episode.flatMap(AiringTimelineEpisodeKey.init).map { key in
                    row.episode.flatMap(AiringTimelineEpisodeKey.init) == key
                } ?? (row.day == day)
            }
            if !covered, let day {
                append(.init(seriesID: record.seriesID, entryID: mainEntry, day: day, episode: episode, kind: kind))
            }
        }
        return rows
    }

    /// TMDb dates have no time. Today's episode counts as aired up to `last_episode_to_air`.
    private static func isAiredOnTMDb(_ episode: TMDbNextEpisodeSchedule, last: TMDbNextEpisodeSchedule?) -> Bool {
        guard let last, last.seasonNumber == episode.seasonNumber, let lastNumber = last.episodeNumber,
            let number = episode.episodeNumber
        else { return false }
        return number <= lastNumber
    }
}

// MARK: - Watched Action

enum AiringTimelineWatchedAction: Equatable {
    case mark(episode: Int)
    case undo(episode: Int)
    case watched

    init?(entryType: AnimeType, episode: TMDbNextEpisodeSchedule, current: Int, limit: Int?) {
        guard entryType != .movie,
            episode.seasonNumber > 0,
            entryType.seasonNumber.map({ $0 == episode.seasonNumber }) ?? true,
            let number = episode.episodeNumber, number > 0,
            limit.map({ number <= $0 }) ?? true
        else { return nil }

        if current < number {
            self = .mark(episode: number)
        } else if current == number {
            self = .undo(episode: number - 1)
        } else {
            self = .watched
        }
    }
}
