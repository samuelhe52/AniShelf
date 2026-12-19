//
//  InfoFetcher+Timeline.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/5.
//

import DataProvider
import Foundation

extension InfoFetcher {
    /// Fetches broadcast details and the episodes of the given seasons in one request.
    ///
    /// The details are the same record reminders read; `append_to_response` adds the seasons.
    func airingTimelineSeries(
        tmdbID: Int, language: Language, seasons: [Int]
    ) async throws -> (details: TMDbSeriesBroadcastDetails, seasons: [Int: [TMDbNextEpisodeSchedule]]) {
        let requestedAt = ContinuousClock.now
        let appended = ["external_ids"] + Set(seasons).sorted().map { "season/\($0)" }
        let data = try await tmdbResponseData(
            path: "/tv/\(tmdbID)",
            queryItems: [
                URLQueryItem(name: "language", value: language.rawValue),
                URLQueryItem(name: "append_to_response", value: appended.joined(separator: ","))
            ]
        )
        let decoder = JSONDecoder()
        let details = try decoder.decode(TMDbSeriesBroadcastResponse.self, from: data)
            .value(seriesID: tmdbID, language: language, requestedAt: requestedAt)
        let seasons = try decoder.decode(TMDbAppendedSeasonsResponse.self, from: data).seasons
        return (details, seasons)
    }

    /// Fetches one season's episodes when the series request did not include it.
    func airingTimelineSeason(
        tmdbID: Int, seasonNumber: Int, language: Language
    ) async throws -> [TMDbNextEpisodeSchedule] {
        let data = try await tmdbResponseData(
            path: "/tv/\(tmdbID)/season/\(seasonNumber)",
            queryItems: [URLQueryItem(name: "language", value: language.rawValue)]
        )
        return try JSONDecoder().decode(TMDbSeasonEpisodesResponse.self, from: data).episodes.map(\.value)
    }
}

fileprivate struct TMDbSeasonEpisodesResponse: Decodable {
    let episodes: [TMDbNextEpisodeResponse]
}

fileprivate struct TMDbAppendedSeasonsResponse: Decodable {
    let seasons: [Int: [TMDbNextEpisodeSchedule]]

    private struct Key: CodingKey {
        let stringValue: String
        let intValue: Int? = nil
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        var seasons: [Int: [TMDbNextEpisodeSchedule]] = [:]
        for key in container.allKeys {
            guard key.stringValue.hasPrefix("season/"), let number = Int(key.stringValue.dropFirst(7)) else {
                continue
            }
            let season = try container.decode(TMDbSeasonEpisodesResponse.self, forKey: key)
            seasons[number] = season.episodes.map(\.value)
        }
        self.seasons = seasons
    }
}
