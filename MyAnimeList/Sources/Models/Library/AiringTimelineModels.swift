//
//  AiringTimelineModels.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/5.
//

import DataProvider
import Foundation

enum AiringTimelineHistoryRange: Int, CaseIterable {
    case threeDays = 3
    case sevenDays = 7
}

struct AiringTimelineWindow: Equatable {
    let today: Date
    let calendar: Calendar
    let historyDays: Int

    init(now: Date, historyDays: Int, timeZone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        self.calendar = calendar
        today = calendar.startOfDay(for: now)
        self.historyDays = historyDays
    }

    var firstDay: Date { day(offset: -historyDays) }
    var lastDay: Date { day(offset: 6) }
    var stripDays: [Date] { (-7...6).map(day(offset:)) }

    // TMDb dates describe the provider's calendar day, which can differ from the local day.
    var discoverRange: ClosedRange<Date> { day(offset: -historyDays - 1)...day(offset: 7) }

    func airedHistoryDay(for episode: TMDbNextEpisodeSchedule, lastEpisode: TMDbNextEpisodeSchedule?) -> Date? {
        guard let date = episode.airDate, let day = date.date(in: calendar), (firstDay...today).contains(day) else {
            return nil
        }
        if day == today {
            // A season endpoint gives dates only. Today's last aired episode is the upper bound.
            guard let lastEpisode, lastEpisode.airDate == date,
                lastEpisode.seasonNumber == episode.seasonNumber,
                let number = episode.episodeNumber, let lastNumber = lastEpisode.episodeNumber,
                number <= lastNumber
            else { return nil }
        }
        return day
    }

    private func day(offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: today)!
    }
}

struct AiringTimelineQuery: Equatable {
    let window: AiringTimelineWindow
    let candidates: Set<LibraryEntryIdentity>
    let language: Language
    let fetcherID: ObjectIdentifier

    static func candidate(identity: LibraryEntryIdentity, status: AnimeEntry.WatchStatus) -> LibraryEntryIdentity? {
        guard identity.entryType != .movie, status == .watching || status == .planToWatch else { return nil }
        return identity
    }

    func matches(seriesIDs: Set<Int>) -> [Int: [LibraryEntryIdentity]] {
        var result: [Int: [LibraryEntryIdentity]] = [:]
        for entry in candidates {
            guard let seriesID = entry.parentSeriesID ?? entry.tmdbID, seriesIDs.contains(seriesID) else { continue }
            result[seriesID, default: []].append(entry)
        }
        return result
    }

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

struct AiringTimelineRow: Identifiable, Equatable {
    enum Kind: Equatable {
        case exact(show: TVMazeShow, airStamp: Date, dateAssessment: BroadcastDateAssessment)
        case expected(TMDbAiringEvidence)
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

    struct ID: Hashable {
        let seriesID: Int
        let seasonNumber: Int?
        let episodeNumber: Int?
        let undatedEpisodeDay: Date?
    }

    let seriesID: Int
    let entryID: LibraryEntryIdentity
    let day: Date
    let episode: TMDbNextEpisodeSchedule?
    let kind: Kind

    var id: ID {
        ID(
            seriesID: seriesID,
            seasonNumber: episode?.seasonNumber,
            episodeNumber: episode?.episodeNumber,
            undatedEpisodeDay: episode?.episodeNumber == nil ? day : nil
        )
    }
}

struct AiringTimelineDay: Identifiable, Equatable {
    let date: Date
    let rows: [AiringTimelineRow]
    var id: Date { date }
}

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
