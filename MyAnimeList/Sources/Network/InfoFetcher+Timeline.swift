//
//  InfoFetcher+Timeline.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/5.
//

import DataProvider
import Foundation
import TMDb

extension InfoFetcher {
    func airingTimelineSeriesIDs(from firstDay: TMDbCalendarDate, through lastDay: TMDbCalendarDate) async throws
        -> Set<Int>
    {
        // TMDb's discover filter formats Dates in the current time zone.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let filter = DiscoverTVSeriesFilter(
            genres: [16],
            airDateMin: firstDay.date(in: calendar),
            airDateMax: lastDay.date(in: calendar)
        )

        var ids: Set<Int> = []
        var page = 1
        while true {
            let response = try await tmdbClient.discover.tvSeries(filter: filter, page: page)
            ids.formUnion(response.results.map(\.id))
            guard page < response.totalPages else { return ids }
            try Task.checkCancellation()
            page += 1
        }
    }

    func airingTimelineEpisodes(
        seriesID: Int, seasonNumber: Int, language: Language
    ) async throws -> [TMDbNextEpisodeSchedule] {
        let season = try await tvSeason(seriesID, seasonNumber: seasonNumber, language: language)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return (season.episodes ?? []).map { episode in
            TMDbNextEpisodeSchedule(
                seasonNumber: episode.seasonNumber,
                airDate: episode.airDate.map { TMDbCalendarDate($0, in: calendar) },
                episodeNumber: episode.episodeNumber,
                name: episode.name.nilIfEmpty,
                overview: episode.overview?.nilIfEmpty,
                stillPath: TMDbImagePath.storagePath(from: episode.stillPath)
            )
        }
    }
}
