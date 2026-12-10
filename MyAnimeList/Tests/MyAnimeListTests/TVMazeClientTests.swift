//
//  TVMazeClientTests.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/8/10.
//

import Foundation
import Testing

@testable import MyAnimeList

struct TVMazeClientTests {
    @Test func showTransformsProviderScheduleImageAndNextEpisode() async throws {
        let responseData = Data(
            #"""
            {
              "id": 90814,
              "name": "I Want to Love You Till Your Dying Day",
              "language": "Japanese",
              "premiered": "2026-07-07",
              "schedule": {
                "time": "01:30",
                "days": ["Tuesday"]
              },
              "network": {
                "country": {
                  "timezone": "Asia/Tokyo"
                }
              },
              "webChannel": null,
              "image": {
                "medium": "https://example.com/medium.jpg",
                "original": "https://example.com/original.jpg"
              },
              "_embedded": {
                "nextepisode": {
                  "id": 501,
                  "season": 1,
                  "number": 6,
                  "airdate": "2026-08-11",
                  "airtime": "01:30",
                  "airstamp": "2026-08-11T16:30:00+00:00"
                }
              }
            }
            """#.utf8
        )
        let transport = RecordingTVMazeTransport(
            responses: [TVMazeHTTPResponse(statusCode: 200, data: responseData)]
        )
        let client = TVMazeClient(
            performRequest: { request in
                try await transport.perform(request)
            }
        )

        let show = try #require(await client.show(id: 90_814))
        let requests = await transport.requests
        let request = try #require(requests.first)
        let requestURL = try #require(request.url)

        #expect(requestURL.path == "/shows/90814")
        #expect(queryValue(named: "embed", in: requestURL) == "nextepisode")
        #expect(show.providerLocalSchedule.days == [.tuesday])
        #expect(
            show.providerLocalSchedule.time
                == TVMazeTimeOfDay(hour: 1, minute: 30, context: .provider)
        )
        #expect(show.providerLocalSchedule.dayOffsetFromBroadcastDay == 1)
        #expect(show.timeZone == TimeZone(identifier: "Asia/Tokyo"))
        #expect(show.fullImageURL == URL(string: "https://example.com/original.jpg"))
        #expect(show.nextEpisodeAiring?.seasonNumber == 1)
        #expect(show.nextEpisodeAiring?.episodeNumber == 6)
        #expect(
            show.nextEpisodeAiring?.airStamp
                == ISO8601DateFormatter().date(from: "2026-08-11T16:30:00+00:00")
        )
    }

    @Test func lookupBuildsProviderQueriesAndTreatsNotFoundAsMissing() async throws {
        let transport = RecordingTVMazeTransport(
            responses: [
                TVMazeHTTPResponse(statusCode: 200, data: Data(#"{"id":69956}"#.utf8)),
                TVMazeHTTPResponse(statusCode: 200, data: Data(#"{"id":69956}"#.utf8)),
                TVMazeHTTPResponse(statusCode: 404)
            ]
        )
        let client = TVMazeClient(
            performRequest: { request in
                try await transport.perform(request)
            }
        )

        _ = try await client.lookupShowID(tvdbID: 424_536)
        _ = try await client.lookupShowID(imdbID: "tt22248376")
        let missingResult = try await client.lookupShowID(tvdbID: 1)
        let requests = await transport.requests

        #expect(missingResult == nil)
        #expect(requests.compactMap(\.url?.path) == ["/lookup/shows", "/lookup/shows", "/lookup/shows"])
        #expect(requests[0].url.flatMap { queryValue(named: "thetvdb", in: $0) } == "424536")
        #expect(requests[1].url.flatMap { queryValue(named: "imdb", in: $0) } == "tt22248376")
    }

    @Test(arguments: [429, 503])
    func coldTimelineChargesForLookupRedirectAndRetryWithoutSeparateHydration(firstStatus: Int) async throws {
        // The transport sees the response after URLSession follows the lookup redirect.
        let lookupResponse = Data(#"{"id":7,"name":"Test","schedule":{"time":"","days":[]}}"#.utf8)
        let episodesResponse = Data(
            #"""
            {
              "id": 7, "name": "Test", "schedule": { "time": "", "days": [] },
              "_embedded": {
                "episodes": [
                  { "season": 1, "number": 2, "airtime": "01:28", "airstamp": "2026-12-05T16:28:00+00:00" }
                ]
              }
            }
            """#.utf8
        )
        let transport = RecordingTVMazeTransport(responses: [
            .init(statusCode: firstStatus), .init(statusCode: 200, data: lookupResponse),
            .init(statusCode: 200, data: episodesResponse)
        ])
        let client = TVMazeClient(
            performRequest: { try await transport.perform($0) }, sleep: { _ in },
            reserveRequestSlots: { await transport.reserveSlots($0) }
        )
        let resolver = TVMazeResolver(
            loadMappedShowID: { _ in nil }, saveMappedShowID: { _, _ in .rejected },
            lookupTVDBShowID: { try await client.lookupShowID(tvdbID: $0) },
            lookupIMDbShowID: { try await client.lookupShowID(imdbID: $0) },
            searchShows: { _ in [] }, fetchShow: { try await client.show(id: $0) }
        )
        let record = AiringTimelineShowRecord(
            seriesID: 42, fetchedAt: .now,
            details: .init(
                schedule: .init(firstAirDate: nil, nextEpisode: nil, seasonAirDates: [:]),
                externalIDs: .init(tvdbID: 17, imdbID: nil)
            ),
            seasonNumbers: [1], episodes: []
        )

        let result = try await AiringTimelineLoader.tvMazePart(
            record: record, savedShowID: nil, client: client, resolver: resolver, floor: .distantPast, now: .now
        )
        let urls = await transport.requests.compactMap(\.url)
        #expect(urls.map(\.path) == ["/lookup/shows", "/lookup/shows", "/shows/7"])
        #expect(await transport.slotsPerRequest == [2, 2, 1])
        #expect(result.show?.id == 7)
        #expect(result.episodes.map(\.episodeNumber) == [2])
    }

    @Test func showRejectsEmbeddedNextEpisodeWithoutVerifiedAirstamp() async throws {
        let responseData = Data(
            #"""
            {
              "id": 90814,
              "name": "A Show",
              "language": "Japanese",
              "premiered": "2026-07-07",
              "schedule": { "time": "01:30", "days": ["Tuesday"] },
              "network": null,
              "webChannel": null,
              "image": null,
              "_embedded": {
                "nextepisode": {
                  "id": 501,
                  "season": 1,
                  "number": 6,
                  "airstamp": "not-a-date"
                }
              }
            }
            """#.utf8
        )
        let transport = RecordingTVMazeTransport(
            responses: [TVMazeHTTPResponse(statusCode: 200, data: responseData)]
        )
        let client = TVMazeClient(
            performRequest: { request in
                try await transport.perform(request)
            }
        )

        let show = try #require(await client.show(id: 90_814))
        let requestURL = try #require(await transport.requests.first?.url)

        #expect(requestURL.path == "/shows/90814")
        #expect(queryValue(named: "embed", in: requestURL) == "nextepisode")
        #expect(show.nextEpisodeAiring == nil)
    }

    @Test(arguments: [200, 502, 503, 504])
    func showWithEpisodesKeepsOnlyTimedEpisodes(firstStatus: Int) async throws {
        let responseData = Data(
            #"""
            {
              "id": 7,
              "name": "Test",
              "language": "Japanese",
              "premiered": null,
              "schedule": { "time": "01:28", "days": ["Saturday"] },
              "network": { "country": { "timezone": "Asia/Tokyo" } },
              "webChannel": null,
              "image": null,
              "_embedded": {
                "nextepisode": { "season": 1, "number": 10, "airstamp": "2026-12-12T16:28:00+00:00" },
                "episodes": [
                  { "season": 1, "number": 9, "airtime": "01:28", "airstamp": "2026-12-05T16:28:00+00:00" },
                  { "season": 1, "number": 10, "airtime": "01:28", "airstamp": "2026-12-12T16:28:00+00:00" },
                  { "season": 1, "number": 11, "airtime": "", "airstamp": "2026-12-19T12:00:00+00:00" }
                ]
              }
            }
            """#.utf8
        )
        var responses = [TVMazeHTTPResponse(statusCode: 200, data: responseData)]
        if firstStatus != 200 { responses.insert(TVMazeHTTPResponse(statusCode: firstStatus), at: 0) }
        let transport = RecordingTVMazeTransport(responses: responses)
        let client = TVMazeClient(performRequest: { request in try await transport.perform(request) }, sleep: { _ in })

        let (show, episodes) = try #require(await client.showWithEpisodes(id: 7))
        let urls = await transport.requests.compactMap(\.url)

        #expect(urls.count == responses.count)
        #expect(Set(urls).count == 1)
        #expect(urls.first?.path == "/shows/7")
        #expect(urls.first?.query?.contains("episodes") == true)
        #expect(show.nextEpisodeAiring?.episodeNumber == 10)
        #expect(episodes.map(\.episodeNumber) == [9, 10])
    }

    @Test func showWithEpisodesReportsPersistentGatewayFailure() async {
        let transport = RecordingTVMazeTransport(responses: [.init(statusCode: 502), .init(statusCode: 503)])
        let client = TVMazeClient(performRequest: { request in try await transport.perform(request) }, sleep: { _ in })

        await #expect(throws: TVMazeClientError.httpStatus(503)) {
            try await client.showWithEpisodes(id: 7)
        }
        #expect(await transport.requests.count == 2)
    }

    @Test func showWithEpisodesReportsTransportFailure() async {
        let client = TVMazeClient(performRequest: { _ in throw URLError(.timedOut) })

        await #expect(throws: URLError(.timedOut)) {
            try await client.showWithEpisodes(id: 7)
        }
    }

    @Test func titleSearchReturnsEveryCandidateInProviderRankOrder() async throws {
        let searchResponseData = Data(
            #"""
            [
              {
                "score": 0.9,
                "show": {
                  "id": 69956,
                  "name": "Frieren: Beyond Journey's End",
                  "language": "Japanese",
                  "premiered": "2023-09-29",
                  "schedule": { "time": "23:00", "days": ["Friday"] },
                  "network": null,
                  "webChannel": null,
                  "image": { "original": "https://example.com/frieren.jpg" }
                }
              },
              {
                "score": 0.5,
                "show": {
                  "id": 80137,
                  "name": "Frieren & Himmel",
                  "language": "Japanese",
                  "premiered": null,
                  "schedule": { "time": "", "days": [] },
                  "network": null,
                  "webChannel": null,
                  "image": null
                }
              }
            ]
            """#.utf8
        )
        let transport = RecordingTVMazeTransport(
            responses: [TVMazeHTTPResponse(statusCode: 200, data: searchResponseData)]
        )
        let client = TVMazeClient(
            performRequest: { request in
                try await transport.perform(request)
            }
        )

        let shows = try await client.searchShows(named: "  Frieren & Himmel  ")
        let requests = await transport.requests
        let searchURL = try #require(requests.first?.url)

        #expect(shows.map(\.id) == [69_956, 80_137])
        #expect(shows.map(\.name) == ["Frieren: Beyond Journey's End", "Frieren & Himmel"])
        #expect(shows.first?.nextEpisodeAiring == nil)
        #expect(requests.count == 1)
        #expect(searchURL.path == "/search/shows")
        #expect(queryValue(named: "q", in: searchURL) == "Frieren & Himmel")
        #expect(queryValue(named: "embed", in: searchURL) == nil)
    }

    @Test func rateLimitRetriesBeforeReturningResponse() async throws {
        let transport = RecordingTVMazeTransport(
            responses: [
                TVMazeHTTPResponse(statusCode: 429, retryAfter: "2"),
                TVMazeHTTPResponse(statusCode: 200, data: Data(#"{"id":42}"#.utf8))
            ]
        )
        let sleeper = TVMazeSleepRecorder()
        let client = TVMazeClient(
            performRequest: { request in
                try await transport.perform(request)
            },
            sleep: { nanoseconds in
                await sleeper.sleep(nanoseconds)
            }
        )

        _ = try await client.lookupShowID(tvdbID: 7)
        let requests = await transport.requests
        let delays = await sleeper.delays

        #expect(requests.count == 2)
        #expect(delays == [2_000_000_000])
    }

    @Test(arguments: [502, 503, 504])
    func lookupRetriesTransientServerErrorWithSameURL(status: Int) async throws {
        let transport = RecordingTVMazeTransport(
            responses: [.init(statusCode: status), .init(statusCode: 200, data: Data(#"{"id":42}"#.utf8))]
        )
        let sleeper = TVMazeSleepRecorder()
        let client = TVMazeClient(
            performRequest: { request in try await transport.perform(request) },
            sleep: { await sleeper.sleep($0) }
        )

        let showID = try await client.lookupShowID(tvdbID: 7)
        let requests = await transport.requests

        #expect(showID == 42)
        #expect(requests.count == 2)
        #expect(requests.first?.url == requests.last?.url)
        #expect(await sleeper.delays == [500_000_000])
    }
}

private actor RecordingTVMazeTransport {
    private(set) var requests: [URLRequest] = []
    private(set) var slotsPerRequest: [Int] = []
    private var pendingSlots = 0
    private var responses: [TVMazeHTTPResponse]

    init(responses: [TVMazeHTTPResponse]) {
        self.responses = responses
    }

    func perform(_ request: URLRequest) throws -> TVMazeHTTPResponse {
        requests.append(request)
        slotsPerRequest.append(pendingSlots)
        pendingSlots = 0
        guard !responses.isEmpty else {
            throw TVMazeClientError.invalidResponse
        }
        return responses.removeFirst()
    }

    func reserveSlots(_ slots: Int) {
        pendingSlots += slots
    }
}

private actor TVMazeSleepRecorder {
    private(set) var delays: [UInt64] = []

    func sleep(_ nanoseconds: UInt64) {
        delays.append(nanoseconds)
    }
}

fileprivate func queryValue(named name: String, in url: URL) -> String? {
    URLComponents(url: url, resolvingAgainstBaseURL: false)?
        .queryItems?
        .first(where: { $0.name == name })?
        .value
}
