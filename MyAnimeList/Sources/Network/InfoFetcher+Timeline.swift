//
//  InfoFetcher+Timeline.swift
//  AniShelf
//
//  Created by DeepSeek Harness on behalf of Samuel He on 2026/12/2.
//

import DataProvider
import Foundation
import TMDb

/// One TMDb season episode needed by the airing timeline.
struct AiringTimelineEpisode: Equatable, Sendable {
    let id: Int
    let seasonNumber: Int
    let episodeNumber: Int
    let title: String
    let overview: String?
    let airDate: Date?
    let stillPath: String?
    let runtimeMinutes: Int?
}

extension InfoFetcher {
    /// Fetches a season's episodes in the requested language for the timeline.
    ///
    /// The existing entry detail flow stores episode summaries without overviews; the timeline
    /// needs the localized title, overview, and still for its next-episode card.
    func airingTimelineEpisodes(
        parentSeriesID: Int,
        seasonNumber: Int,
        language: Language
    ) async throws -> [AiringTimelineEpisode] {
        let season = try await tvSeason(
            parentSeriesID,
            seasonNumber: seasonNumber,
            language: language
        )
        return (season.episodes ?? []).map { episode in
            AiringTimelineEpisode(
                id: episode.id,
                seasonNumber: episode.seasonNumber,
                episodeNumber: episode.episodeNumber,
                title: episode.name,
                overview: episode.overview.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 },
                airDate: episode.airDate,
                stillPath: TMDbImagePath.storagePath(from: episode.stillPath),
                runtimeMinutes: episode.runtime.map { Int($0.components.seconds / 60) }
            )
        }
    }
}
