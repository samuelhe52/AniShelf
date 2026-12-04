//
//  EpisodeProgressDisplay+Entry.swift
//  AniShelf
//
//  Created by Claude Code on behalf of Samuel He on 2026/12/4.
//

import DataProvider
import Foundation

extension EpisodeProgressDisplay {
    /// Progress shows only while the user is watching with episode tracking on. It sums every
    /// season and compares with the entry's own episode total.
    static func watchedEpisodeCount(for entry: AnimeEntry, tracksEpisodes: Bool) -> Int {
        guard tracksEpisodes, entry.watchStatus == .watching else { return 0 }
        return entry.episodeProgressSeasonOptions
            .map(entry.episodeProgressSummary(forSeason:))
            .reduce(0) { $0 + $1.watchedThroughEpisode }
    }

    /// Nil for movies, which show no episode line.
    init?(entry: AnimeEntry, tracksEpisodes: Bool) {
        guard entry.type != .movie else { return nil }
        self.init(
            watched: Self.watchedEpisodeCount(for: entry, tracksEpisodes: tracksEpisodes),
            episodeCount: entry.detail?.episodeCount
        )
    }
}
