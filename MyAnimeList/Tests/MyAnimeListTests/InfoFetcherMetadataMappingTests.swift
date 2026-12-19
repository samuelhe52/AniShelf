//
//  InfoFetcherMetadataMappingTests.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/6/12.
//

import Foundation
import TMDb
import Testing

@testable import DataProvider
@testable import MyAnimeList

struct InfoFetcherMetadataMappingTests {
    @Test func testRuntimeDurationMapsToWholeMinutes() {
        #expect(InfoFetcher.runtimeMinutes(from: .seconds(90 * 60)) == 90)
    }

    @Test func testLatestInfoIncludingParentSharesSeriesRequestsAndMapsBothEntries() async throws {
        let client = SeasonRefreshFixture.client(failingPath: "/3/tv/42/season/2/images")
        let fetcher = InfoFetcher(apiKey: "test-key", httpClient: client, configuration: .default)
        let seasonType = AnimeType.season(seasonNumber: 2, parentSeriesID: 42)

        let result = try await fetcher.latestInfoIncludingParent(
            entryType: seasonType, tmdbID: 102, language: .english, posterLanguage: .animeInfoLanguage
        )

        let (season, seasonDetail) = result.entry
        let (series, seriesDetail) = try #require(result.parent)
        #expect(season.type == seasonType)
        #expect(season.tmdbID == 102)
        #expect(season.nameTranslations["ja-JP"] == "第二期")
        #expect(season.posterPath == "/fallback.jpg")
        #expect(seasonDetail.title == "Series")
        #expect(seasonDetail.subtitle == "Second season")
        #expect(seasonDetail.episodes.map(\.title) == ["Premiere"])
        #expect(seasonDetail.staff.map(\.id) == [20])
        #expect(series.type == .series)
        #expect(series.tmdbID == 42)
        #expect(series.nameTranslations["ja-JP"] == "作品")
        #expect(series.posterPath == "/en.jpg")
        #expect(seriesDetail.title == "Series")
        #expect(seriesDetail.seasons.map(\.id) == [101, 102])
        #expect(seriesDetail.staff.map(\.id) == [10])

        let requests = await client.requests
        #expect(requests.map(\.url.path).sorted() == SeasonRefreshFixture.responses.keys.sorted())
        for request in requests where ["42", "2", "aggregate_credits"].contains(request.url.lastPathComponent) {
            #expect(request.url.queryValue(named: "language") == Language.english.rawValue)
        }
    }

    @Test(arguments: ["/3/tv/42/aggregate_credits", "/3/tv/42/translations"])
    func testLatestInfoIncludingParentRequiresParentData(failingPath: String) async {
        let client = SeasonRefreshFixture.client(failingPath: failingPath)
        let fetcher = InfoFetcher(apiKey: "test-key", httpClient: client, configuration: .default)

        await #expect(throws: TMDbError.self) {
            try await fetcher.latestInfoIncludingParent(
                entryType: .season(seasonNumber: 2, parentSeriesID: 42),
                tmdbID: 102,
                language: .english,
                posterLanguage: .originalLanguage
            )
        }
    }

    @Test func testLatestInfoForSeasonSkipsParentTranslationsAndCredits() async throws {
        let client = SeasonRefreshFixture.client()
        let fetcher = InfoFetcher(apiKey: "test-key", httpClient: client, configuration: .default)

        let (season, _) = try await fetcher.latestInfo(
            entryType: .season(seasonNumber: 2, parentSeriesID: 42),
            tmdbID: 102,
            language: .english,
            posterLanguage: .originalLanguage
        )

        #expect(season.posterPath == "/season.jpg")
        let paths = await client.requests.map(\.url.path)
        #expect(!paths.contains("/3/tv/42/translations"))
        #expect(!paths.contains("/3/tv/42/aggregate_credits"))
    }

}

enum SeasonRefreshFixture {
    static func client(failingPath: String? = nil) -> RecordingTMDbHTTPClient {
        RecordingTMDbHTTPClient { request in
            let path = request.url.path
            guard path != failingPath else { throw URLError(.badServerResponse) }
            let response = try #require(responses[path])
            return HTTPResponse(data: Data(response.utf8))
        }
    }

    static let responses = [
        "/3/configuration": #"""
        {"change_keys":[],"images":{"base_url":"http://example.com/","secure_base_url":"https://example.com/",
         "backdrop_sizes":[],"logo_sizes":[],"poster_sizes":[],"profile_sizes":[],"still_sizes":[]}}
        """#,
        "/3/tv/42": #"""
        {"id":42,"name":"Series","overview":"Series plot","original_language":"ja","seasons":[
         {"id":101,"name":"First season","season_number":1},
         {"id":102,"name":"Second season","season_number":2}]}
        """#,
        "/3/tv/42/images": #"""
        {"id":42,"logos":[],"backdrops":[],"posters":[
         {"file_path":"/ja.jpg","iso_639_1":"ja","width":500,"height":750,"aspect_ratio":0.67},
         {"file_path":"/en.jpg","iso_639_1":"en","width":500,"height":750,"aspect_ratio":0.67}]}
        """#,
        "/3/tv/42/translations": #"""
        {"id":42,"translations":[{"iso_3166_1":"JP","iso_639_1":"ja","name":"日本語","english_name":"Japanese",
         "data":{"name":"作品","overview":""}}]}
        """#,
        "/3/tv/42/aggregate_credits": #"""
        {"id":42,"cast":[],"crew":[{"id":10,"name":"A","original_name":"A","jobs":[],"total_episode_count":2}]}
        """#,
        "/3/tv/42/season/2": #"""
        {"id":102,"name":"Second season","overview":"Season plot","season_number":2,"poster_path":"/fallback.jpg",
         "episodes":[{"id":201,"name":"Premiere","season_number":2,"episode_number":1}]}
        """#,
        "/3/tv/42/season/2/images": #"""
        {"id":102,"posters":[{"file_path":"/season.jpg","iso_639_1":"ja","width":500,"height":750,"aspect_ratio":0.67}]}
        """#,
        "/3/tv/42/season/2/translations": #"""
        {"id":102,"translations":[{"iso_3166_1":"JP","iso_639_1":"ja","name":"日本語","english_name":"Japanese",
         "data":{"name":"第二期","overview":""}}]}
        """#,
        "/3/tv/42/season/2/aggregate_credits": #"""
        {"id":102,"cast":[],"crew":[{"id":20,"name":"B","original_name":"B","jobs":[],"total_episode_count":1}]}
        """#
    ]

}

extension InfoFetcherMetadataMappingTests {
    @Test func testTVSeriesBroadcastDetailsCombinesSchedulingAndExternalIDs() async throws {
        let responseData = Data(
            #"""
            {
                "first_air_date": "2026-01-01",
                "next_episode_to_air": {
                    "season_number": 2,
                    "air_date": "2026-08-13",
                    "episode_number": 3,
                    "name": "第三話",
                    "overview": "あらすじ。",
                    "still_path": "/episode-still.jpg"
                },
                "last_episode_to_air": {
                    "season_number": 2,
                    "air_date": "2026-08-06",
                    "name": "  ",
                    "overview": null
                },
                "seasons": [
                    { "season_number": 1, "air_date": "2026-01-01", "episode_count": 12 },
                    { "season_number": 2, "air_date": "2026-08-01", "episode_count": 24 }
                ],
                "number_of_episodes": 36,
                "external_ids": {
                    "imdb_id": "tt22248376",
                    "tvdb_id": 424536
                }
            }
            """#.utf8
        )
        let httpClient = RecordingTMDbHTTPClient { request in
            #expect(request.url.path == "/3/tv/209867")
            return HTTPResponse(data: responseData)
        }
        let fetcher = InfoFetcher(
            apiKey: "test-key",
            httpClient: httpClient,
            configuration: .default
        )

        let details = try await fetcher.tvSeriesBroadcastDetails(tmdbID: 209_867, language: .japanese)
        let requests = await httpClient.requests

        #expect(
            details.externalIDs
                == TMDbSeriesExternalIDs(tvdbID: 424_536, imdbID: "tt22248376")
        )
        #expect(details.schedule.nextEpisode?.seasonNumber == 2)
        #expect(
            details.schedule.nextEpisode?.airDate
                == TMDbCalendarDate(year: 2026, month: 8, day: 13)
        )
        #expect(details.schedule.nextEpisode?.episodeNumber == 3)
        #expect(details.schedule.nextEpisode?.name == "第三話")
        #expect(details.schedule.nextEpisode?.overview == "あらすじ。")
        #expect(details.schedule.nextEpisode?.stillPath == "/episode-still.jpg")
        #expect(details.schedule.lastEpisode?.seasonNumber == 2)
        #expect(details.schedule.lastEpisode?.name == nil)
        #expect(details.schedule.lastEpisode?.overview == nil)
        #expect(
            details.schedule.lastEpisode?.airDate
                == TMDbCalendarDate(year: 2026, month: 8, day: 6)
        )
        #expect(details.schedule.seasonAirDates.keys.sorted() == [1, 2])
        #expect(details.episodeCount == 36)
        #expect(details.seasonEpisodeCounts == [1: 12, 2: 24])
        #expect(requests.count == 1)
        #expect(requests.first?.url.queryValue(named: "api_key") == "test-key")
        #expect(requests.first?.url.queryValue(named: "language") == Language.japanese.rawValue)
        #expect(
            requests.first?.url.queryValue(named: "append_to_response") == "external_ids"
        )
    }

    @Test func testAiringTimelineSeriesDecodesAppendedSeasons() async throws {
        let responseData = Data(
            #"""
            {
                "first_air_date": "2026-01-01",
                "next_episode_to_air": { "season_number": 2, "air_date": "2026-12-12", "episode_number": 10 },
                "seasons": [{ "season_number": 2, "air_date": "2026-10-03", "episode_count": 12 }],
                "external_ids": { "imdb_id": null, "tvdb_id": 1 },
                "season/2": {
                    "episodes": [
                        { "season_number": 2, "episode_number": 9, "air_date": "2026-12-05", "name": "第九話" },
                        { "season_number": 2, "episode_number": 10, "air_date": null }
                    ]
                }
            }
            """#.utf8
        )
        let httpClient = RecordingTMDbHTTPClient { _ in HTTPResponse(data: responseData) }
        let fetcher = InfoFetcher(apiKey: "test-key", httpClient: httpClient, configuration: .default)

        let result = try await fetcher.airingTimelineSeries(tmdbID: 1, language: .japanese, seasons: [2])
        let request = try #require(await httpClient.requests.first)

        #expect(request.url.queryValue(named: "append_to_response") == "external_ids,season/2")
        #expect(result.details.schedule.nextEpisode?.episodeNumber == 10)
        #expect(result.seasons.keys.sorted() == [2])
        #expect(result.seasons[2]?.map(\.episodeNumber) == [9, 10])
        #expect(result.seasons[2]?.first?.airDate == TMDbCalendarDate(year: 2026, month: 12, day: 5))
        #expect(result.seasons[2]?.first?.name == "第九話")
    }

    @Test func testTVSeriesBroadcastDetailsKeepsMissingIdentifiersOptional() async throws {
        let responseData = Data(
            #"""
            {
                "first_air_date": null,
                "next_episode_to_air": null,
                "seasons": [],
                "external_ids": { "imdb_id": "  \n", "tvdb_id": null }
            }
            """#.utf8
        )
        let httpClient = RecordingTMDbHTTPClient { _ in
            HTTPResponse(data: responseData)
        }
        let fetcher = InfoFetcher(
            apiKey: "test-key",
            httpClient: httpClient,
            configuration: .default
        )

        let details = try await fetcher.tvSeriesBroadcastDetails(tmdbID: 274_580)

        #expect(details.externalIDs == TMDbSeriesExternalIDs(tvdbID: nil, imdbID: nil))
    }

    @Test func testBroadcastEligibilityPreservesTMDbDateInNegativeOffsetCalendar() async throws {
        let responseData = Data(
            #"""
            {
                "first_air_date": "2020-01-01",
                "next_episode_to_air": {
                    "season_number": 2,
                    "air_date": "2026-08-13"
                },
                "seasons": [],
                "external_ids": { "imdb_id": "tt22248376", "tvdb_id": 424536 }
            }
            """#.utf8
        )
        let fetcher = InfoFetcher(
            apiKey: "test-key",
            httpClient: RecordingTMDbHTTPClient { _ in HTTPResponse(data: responseData) },
            configuration: .default
        )
        let checker = TMDbBroadcastEligibilityChecker(infoFetcher: fetcher)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let now = try #require(
            calendar.date(
                from: DateComponents(year: 2026, month: 8, day: 13, hour: 1)
            )
        )

        let result = try await checker.check(
            entryType: .series,
            tmdbSeriesID: 209_867,
            now: now,
            calendar: calendar
        )

        #expect(
            result
                == .eligible(
                    externalIDs: TMDbSeriesExternalIDs(
                        tvdbID: 424_536,
                        imdbID: "tt22248376"
                    ),
                    airingEvidence: TMDbAiringEvidence(
                        airDate: TMDbCalendarDate(year: 2026, month: 8, day: 13),
                        basis: .nextEpisode
                    )
                )
        )
    }

    @Test func testStableStaffIdentifierUsesCreditID() {
        let first = InfoFetcher.stableStaffIdentifier(
            creditID: "52fe4250c3a36847f8014a11",
            fallbackID: 7
        )
        let second = InfoFetcher.stableStaffIdentifier(
            creditID: "52fe4250c3a36847f8014a11",
            fallbackID: 99
        )
        let different = InfoFetcher.stableStaffIdentifier(
            creditID: "56380f0cc3a3681b5c0200be",
            fallbackID: 7
        )

        #expect(first == second)
        #expect(first != different)
    }

    @Test func testAggregateStaffMappingMergesRepeatedCrewEntriesAndRetainsJobs() {
        let imagesConfiguration = makeImagesConfiguration()
        let staffDTOs = InfoFetcher.aggregateStaffDTOs(
            from: [
                AggregateCrewMember(
                    id: 10,
                    name: "Creator",
                    originalName: "Creator Original",
                    gender: .unknown,
                    profilePath: nil,
                    jobs: [
                        CrewJob(creditID: "director", job: "Director", episodeCount: 12),
                        CrewJob(creditID: "music", job: "Music", episodeCount: 8)
                    ],
                    knownForDepartment: "Directing",
                    isAdultOnly: nil,
                    totalEpisodeCount: 12,
                    popularity: nil
                ),
                AggregateCrewMember(
                    id: 10,
                    name: "Creator",
                    originalName: "Creator Original",
                    gender: .unknown,
                    profilePath: nil,
                    jobs: [
                        CrewJob(creditID: "writer", job: "Writer", episodeCount: 10)
                    ],
                    knownForDepartment: "Writing",
                    isAdultOnly: nil,
                    totalEpisodeCount: 10,
                    popularity: nil
                )
            ],
            imagesConfiguration: imagesConfiguration,
            language: .english
        )

        #expect(staffDTOs.count == 1)
        #expect(staffDTOs[0].id == 10)
        #expect(staffDTOs[0].role == "Directing")
        #expect(staffDTOs[0].jobs.map { $0.job } == ["Director", "Music", "Writer"])
        #expect(staffDTOs[0].jobs.map { $0.creditID } == ["director", "music", "writer"])
    }
}
