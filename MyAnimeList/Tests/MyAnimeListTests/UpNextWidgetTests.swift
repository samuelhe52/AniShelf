//
//  UpNextWidgetTests.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

import Foundation
import Testing

@testable import MyAnimeList

struct UpNextWidgetTests {
    @Test func schedulesExactAirtimesAndLocalMidnight() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        // The spring-forward day has 23 hours, and the two timed rows share an airtime.
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 8)))
        let midnight = try #require(calendar.date(byAdding: .day, value: 1, to: day))
        let now = day.addingTimeInterval(60)
        let airtime = day.addingTimeInterval(3_600)
        let expected = row(episode: 3, day: day, calendar: calendar)
        let snapshot = UpNextWidgetSnapshot(
            hasTrackedShows: true,
            rows: [row(episode: 1, day: day, airtime: airtime), row(episode: 2, day: day, airtime: airtime), expected]
        )

        #expect(snapshot.entryDates(from: now, calendar: calendar) == [now, airtime, midnight])
        #expect(snapshot.upcoming(at: airtime.addingTimeInterval(-1), calendar: calendar).count == 3)
        #expect(snapshot.upcoming(at: airtime, calendar: calendar) == [expected])
        #expect(snapshot.upcoming(at: midnight, calendar: calendar).isEmpty)
    }

    @Test func dateOnlyRowsKeepTheirCalendarDayAcrossTimeZones() throws {
        var publisher = Calendar(identifier: .gregorian)
        publisher.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        var reader = Calendar(identifier: .gregorian)
        reader.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let components = DateComponents(year: 2026, month: 12, day: 10)
        let publishedDay = try #require(publisher.date(from: components))
        let localDay = try #require(reader.date(from: components))
        let nextDay = try #require(reader.date(from: DateComponents(year: 2026, month: 12, day: 11)))
        let expected = row(episode: 1, day: publishedDay, calendar: publisher)
        let snapshot = UpNextWidgetSnapshot(hasTrackedShows: true, rows: [expected])
        let decoded = try JSONDecoder().decode(UpNextWidgetSnapshot.self, from: JSONEncoder().encode(snapshot))

        #expect(decoded.upcoming(at: localDay, calendar: reader) == [expected])
        #expect(decoded.entryDates(from: localDay, calendar: reader) == [localDay, nextDay])
        #expect(decoded.upcoming(at: nextDay, calendar: reader).isEmpty)
    }

    @Test func scheduledDayBoundariesRecoverAfterSkippedMidnight() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Sao_Paulo"))
        func date(_ day: Int, hour: Int = 0, minute: Int = 0) throws -> Date {
            try #require(
                calendar.date(from: DateComponents(year: 2018, month: 11, day: day, hour: hour, minute: minute)))
        }
        // São Paulo skipped local midnight on November 4. The next day starts at 00:00 again.
        let now = try date(3, hour: 23, minute: 30)
        let transition = try date(4, hour: 1)
        let nextMidnight = try date(5)
        let expiration = try date(6)
        let expected = row(episode: 1, day: nextMidnight, calendar: calendar)
        let snapshot = UpNextWidgetSnapshot(hasTrackedShows: true, rows: [expected])

        #expect(snapshot.entryDates(from: now, calendar: calendar) == [now, transition, nextMidnight, expiration])
    }

    @Test func snapshotsAreVersionedDeduplicatedAndSweptWithinBudget() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = WidgetSnapshotFiles(directory: directory)
        let writer = WidgetSnapshotWriter(files: files, imageBudget: 10)

        #expect(UpNextWidgetSnapshot.read(from: files) == nil)
        var episode = row(episode: 1, day: .now)
        episode.thumbnail = "thumbnail.jpg"
        episode.poster = "poster.jpg"
        let snapshot = UpNextWidgetSnapshot(hasTrackedShows: true, rows: [episode])
        let images = ["thumbnail.jpg": Data(repeating: 1, count: 6), "poster.jpg": Data(repeating: 2, count: 6)]
        #expect(try writer.write(snapshot, images: images))
        #expect(try !writer.write(snapshot, images: images))
        episode.poster = nil
        #expect(UpNextWidgetSnapshot.read(from: files)?.rows == [episode])
        #expect(try FileManager.default.contentsOfDirectory(atPath: files.images.path) == ["thumbnail.jpg"])

        let empty = UpNextWidgetSnapshot(hasTrackedShows: false, rows: [])
        #expect(try writer.write(empty))
        #expect(UpNextWidgetSnapshot.read(from: files) == empty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: files.images.path).isEmpty)

        try Data(#"{"version":2,"hasTrackedShows":true,"rows":[]}"#.utf8).write(to: files.snapshot(.upNext))
        #expect(UpNextWidgetSnapshot.read(from: files) == nil)
        try Data("broken".utf8).write(to: files.snapshot(.upNext))
        #expect(UpNextWidgetSnapshot.read(from: files) == nil)
    }

    @Test func episodeAndTimelineURLsRoundTrip() {
        let episode = WidgetRoute.Episode(entryID: "series:30 & 日本語", seriesID: 30, seasonNumber: 1, episodeNumber: 10)
        let dateOnly = WidgetRoute.Episode(entryID: "series:30", seriesID: 30, seasonNumber: nil, episodeNumber: nil)
        for route in [WidgetRoute.timeline, .episode(episode), .episode(dateOnly)] {
            #expect(WidgetRoute(url: route.url) == route)
        }
        #expect(WidgetRoute(url: URL(string: "https://timeline")!) == nil)
        #expect(WidgetRoute(url: URL(string: "anishelf://timeline?entry=series:30&series=bad")!) == nil)
    }

    #if os(iOS)
        @MainActor @Test func oneWindowClaimsEachRouteWithFallbackForDisconnectedTarget() {
            let coordinator = WidgetRouteCoordinator()
            coordinator.receive(.timeline, target: "target")
            let connected: (String) -> Bool = { ["target", "other"].contains($0) }
            #expect(coordinator.claim(for: "other", isSceneConnected: connected) == nil)
            #expect(coordinator.claim(for: "target", isSceneConnected: connected)?.route == .timeline)
            #expect(coordinator.claim(for: "target", isSceneConnected: connected) == nil)

            coordinator.receive(.timeline, target: "closed")
            #expect(coordinator.claim(for: "closed", isSceneConnected: connected) == nil)
            #expect(coordinator.claim(for: "other", isSceneConnected: connected)?.route == .timeline)
        }
    #endif

    private func row(episode: Int, day: Date, airtime: Date? = nil, calendar: Calendar = .current) -> UpNextWidgetRow {
        UpNextWidgetRow(
            episode: .init(entryID: "series:30", seriesID: 30, seasonNumber: 1, episodeNumber: episode),
            title: "Series", episodeTitle: nil,
            day: calendar.dateComponents([.year, .month, .day], from: day), airtime: airtime
        )
    }
}
