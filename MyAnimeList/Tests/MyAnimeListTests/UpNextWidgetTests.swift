//
//  UpNextWidgetTests.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

import DataProvider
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

    @Test func relevanceStartsAnHourBeforeAnExactAiringAndEndsAtAirtime() {
        let calendar = Calendar(identifier: .gregorian)
        let now = calendar.startOfDay(for: .now)
        let firstAirtime = now.addingTimeInterval(7_200)
        let secondAirtime = firstAirtime.addingTimeInterval(1_800)
        let snapshot = UpNextWidgetSnapshot(
            hasTrackedShows: true,
            rows: [
                row(episode: 1, day: now, airtime: firstAirtime, calendar: calendar),
                row(episode: 2, day: now, airtime: secondAirtime, calendar: calendar),
                row(episode: 3, day: now, calendar: calendar)
            ]
        )

        let dates = snapshot.entryDates(from: now, calendar: calendar)
        let firstStart = firstAirtime.addingTimeInterval(-3_600)
        let secondStart = secondAirtime.addingTimeInterval(-3_600)
        #expect(dates.contains(firstStart))
        #expect(dates.contains(secondStart))
        #expect(snapshot.relevanceDuration(at: firstStart.addingTimeInterval(-1), calendar: calendar) == nil)
        #expect(snapshot.relevanceDuration(at: firstStart, calendar: calendar) == 3_600)
        #expect(snapshot.relevanceDuration(at: secondStart, calendar: calendar) == 1_800)
        #expect(snapshot.relevanceDuration(at: firstAirtime, calendar: calendar) == 1_800)
        #expect(snapshot.relevanceDuration(at: secondAirtime, calendar: calendar) == nil)
    }

    @Test func dateOnlyLeadRowSuppressesRelevanceUntilLocalMidnight() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let midnight = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 8)))
        let now = midnight.addingTimeInterval(-900)
        let airing = midnight.addingTimeInterval(900)
        let expected = row(episode: 1, day: now, calendar: calendar)
        let timed = row(episode: 2, day: midnight, airtime: airing, calendar: calendar)
        let snapshot = UpNextWidgetSnapshot(hasTrackedShows: true, rows: [timed, expected])

        #expect(snapshot.entryDates(from: now, calendar: calendar).contains(midnight))
        #expect(snapshot.upcoming(at: now, calendar: calendar).first == expected)
        #expect(snapshot.relevanceDuration(at: now, calendar: calendar) == nil)
        #expect(snapshot.upcoming(at: midnight, calendar: calendar).first == timed)
        #expect(snapshot.relevanceDuration(at: midnight, calendar: calendar) == 900)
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

    @Test func lockScreenTimeUsesCalendarDaysAfterSkippedMidnight() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Santiago"))
        let locale = Locale(identifier: "en_GB")
        func date(_ day: Int, hour: Int = 0) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: 2027, month: 9, day: day, hour: hour)))
        }
        let now = try date(5, hour: 12)
        #expect(calendar.component(.hour, from: calendar.startOfDay(for: now)) == 1)

        let clock = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).hour().minute()
        let expected: [(Date, Date.FormatStyle)] = [
            (try date(5, hour: 20), clock),
            (try date(6), clock.weekday(.abbreviated)),
            (try date(11, hour: 23), clock.weekday(.abbreviated)),
            (try date(12), clock.month(.abbreviated).day())
        ]
        for (airtime, format) in expected {
            let airing = row(episode: 1, day: airtime, airtime: airtime, calendar: calendar)
            #expect(
                airing.formattedLockScreenTime(relativeTo: now, calendar: calendar, locale: locale)
                    == airtime.formatted(format)
            )
        }
    }

    @Test func snapshotsAreVersionedDeduplicatedAndSweptWithinBudget() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = WidgetSnapshotFiles(directory: directory)
        let writer = WidgetSnapshotWriter(files: files, imageBudget: 10, imageCharge: { _ in 6 })

        #expect(UpNextWidgetSnapshot.read(from: files) == nil)
        var episode = row(episode: 1, day: .now)
        episode.thumbnail = "thumbnail.jpg"
        episode.poster = "poster.jpg"
        episode.backdrop = "backdrop.jpg"
        let snapshot = UpNextWidgetSnapshot(hasTrackedShows: true, rows: [episode])
        let images = ["thumbnail.jpg": Data([1]), "poster.jpg": Data([2]), "backdrop.jpg": Data([3])]
        func publish(_ snapshot: UpNextWidgetSnapshot, images: [String: Data] = [:]) throws -> Bool {
            let plan = try writer.plan(
                .init(upNext: snapshot), installedShelfFilters: [], availableArtwork: Set(images.keys)
            )
            var changed = false
            try writer.write(plan, images: images) { _ in changed = true }
            return changed
        }
        #expect(try publish(snapshot, images: images))
        #expect(try !publish(snapshot, images: images))
        episode.poster = nil
        episode.backdrop = nil
        #expect(UpNextWidgetSnapshot.read(from: files)?.rows == [episode])
        #expect(try FileManager.default.contentsOfDirectory(atPath: files.images.path) == ["thumbnail.jpg"])

        let empty = UpNextWidgetSnapshot(hasTrackedShows: false, rows: [])
        #expect(try publish(empty))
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
        @MainActor @Test func projectsBackdropsForLaterUpcomingRowsAsWellAsTheLead() throws {
            let entries = (1...3).map { id in
                AnimeEntry(
                    name: "Show \(id)", type: .series, posterPath: "/poster-\(id).jpg",
                    backdropPath: id == 3 ? nil : "/backdrop-\(id).jpg", tmdbID: id
                )
            }
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            let byID = Dictionary(uniqueKeysWithValues: entries.map { ($0.libraryIdentity, $0) })
            let query = AiringTimelineQuery(
                candidates: Set(byID.keys), language: .english, fetcherID: ObjectIdentifier(UpNextWidgetPublisher.self),
                now: now
            )
            let rows = entries.enumerated().map { index, entry in
                AiringTimelineRow(
                    seriesID: index + 1, entryID: entry.libraryIdentity, day: query.today,
                    episode: nil, kind: .expected(nil))
            }
            let content = AiringTimelineContent(
                today: query.today, days: [.init(date: query.today, rows: rows)], stripDays: [query.today]
            )
            let projection = try #require(
                UpNextWidgetPublisher.project(content: content, query: query, entries: byID, now: now)
            )
            let backdrops = try entries.prefix(2).map { try #require($0.backdropImage) }
            let firstBackdrops: [String?] = backdrops.map { WidgetPosterSize.backdrop.filename(for: $0.url) }
            #expect(projection.snapshot.rows.map(\.backdrop) == firstBackdrops + [nil])
            #expect(Set(projection.sources.filter { $0.variant == .backdrop }) == Set(backdrops))
            #expect(projection.snapshot.rows.last?.poster != nil)
        }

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
