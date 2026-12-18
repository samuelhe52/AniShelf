//
//  AiringReminderCard.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/4.
//

import Foundation

enum AiringReminderPayloadKey {
    static let subscriptionID = "entryIdentityRawID"
    static let tvMazeShowID = "tvMazeShowID"
    static let seasonNumber = "seasonNumber"
    static let episodeNumber = "episodeNumber"
    static let airStamp = "airStamp"
    static let hasCard = "hasCard"
    static let posterPath = "posterPath"
    static let watchedEpisodeCount = "watchedEpisodeCount"
    static let episodeCount = "episodeCount"
    static let language = "language"

    static func airingNumber(in payload: [AnyHashable: Any]) -> AiringEpisodeNumber? {
        AiringEpisodeNumber(season: payload[seasonNumber] as? Int, episode: payload[episodeNumber] as? Int)
    }

    static func airtime(in payload: [AnyHashable: Any]) -> Date? {
        (payload[airStamp] as? Double).map(Date.init(timeIntervalSince1970:))
    }
}

struct AiringReminderCardSnapshot: Equatable, Sendable {
    static let categoryIdentifier = "AniShelf.AiringReminder"

    let posterPath: String?
    /// Episodes watched across seasons, saved only when the Gallery would show progress
    /// (see `EpisodeProgressDisplay`).
    let watchedEpisodeCount: Int?
    /// The entry's own episode total, not a season's or the provider's.
    let episodeCount: Int?
    /// The app's localization when the reminder was scheduled. The card extension follows
    /// the system language, not the app's per-app language, so it reads this instead.
    let language: String?

    init(
        posterPath: String?,
        watchedEpisodeCount: Int?,
        episodeCount: Int?,
        language: String? = Bundle.main.preferredLocalizations.first
    ) {
        self.posterPath = posterPath
        self.watchedEpisodeCount = watchedEpisodeCount
        self.episodeCount = episodeCount
        self.language = language
    }

    init?(payload: [AnyHashable: Any]) {
        guard payload[AiringReminderPayloadKey.hasCard] as? Bool == true else { return nil }
        self.init(
            posterPath: payload[AiringReminderPayloadKey.posterPath] as? String,
            watchedEpisodeCount: payload[AiringReminderPayloadKey.watchedEpisodeCount] as? Int,
            episodeCount: payload[AiringReminderPayloadKey.episodeCount] as? Int,
            language: payload[AiringReminderPayloadKey.language] as? String
        )
    }

    var withoutPoster: Self {
        Self(
            posterPath: nil,
            watchedEpisodeCount: watchedEpisodeCount,
            episodeCount: episodeCount,
            language: language
        )
    }

    var progressDisplay: EpisodeProgressDisplay? {
        EpisodeProgressDisplay(watched: watchedEpisodeCount ?? 0, episodeCount: episodeCount)
    }

    func write(to payload: inout [AnyHashable: Any]) {
        // An empty snapshot still displays a card with the airtime and a neutral poster tile.
        payload[AiringReminderPayloadKey.hasCard] = true
        payload[AiringReminderPayloadKey.posterPath] = posterPath
        payload[AiringReminderPayloadKey.watchedEpisodeCount] = watchedEpisodeCount
        payload[AiringReminderPayloadKey.episodeCount] = episodeCount
        payload[AiringReminderPayloadKey.language] = language
    }
}
