//
//  UpNextWidgetTests.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

import CoreVideo
import DataProvider
import Foundation
import ImageIO
import Synchronization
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

    @Test func weekRollsPastSimultaneousAiringsAndEmptyDaysUntilCoverageExpires() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        func midnight(_ day: Int) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: day)))
        }
        let now = try midnight(7)
        let airing = now.addingTimeInterval(3_600)
        var today = WeekAheadSchedule.Day(start: now)
        today.append(time: airing) { "first" }
        today.append(time: airing) { nil }
        today.append(time: nil) { "untimed" }
        today.append(time: nil) { "second" }
        let tomorrow = try midnight(8)
        let expiry = try midnight(11)
        // March 8 is 23 hours long, March 9 is missing, and March 10 is known empty.
        let schedule = WeekAheadSchedule(
            timeZone: calendar.timeZone, days: [today, .init(start: tomorrow), .init(start: try midnight(10))]
        )
        let dates = try [now, airing, tomorrow, midnight(9), midnight(10), expiry]
        #expect(schedule.entryDates(from: now, calendar: calendar) == dates)
        let week = schedule.week(at: now, calendar: calendar)
        #expect(week.map(\.count) == [4, 0, nil, 0, nil, nil, nil])
        #expect(week.first?.thumbnails == ["first", nil, "untimed"])
        let after = schedule.week(at: airing, calendar: calendar)
        #expect(after.first?.count == 2)
        #expect(after.first?.thumbnails == ["untimed", "second"])
        #expect(schedule.week(at: tomorrow, calendar: calendar).map(\.count) == [0, nil, 0, nil, nil, nil, nil])
        #expect(schedule.week(at: expiry, calendar: calendar).isEmpty)
    }

    @Test func weekMovesExactAiringsButNotUntimedRowsAndRejectsPartiallyCoveredLocalDays() throws {
        var publisher = Calendar(identifier: .gregorian)
        publisher.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        var reader = Calendar(identifier: .gregorian)
        reader.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        func date(_ day: Int, in calendar: Calendar) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: day)))
        }
        let now = try date(8, in: reader)
        let stamp = try date(9, in: publisher)
        var day = WeekAheadSchedule.Day(start: stamp)
        day.append(time: stamp) { "exact" }
        day.append(time: nil) { "untimed" }
        let schedule = WeekAheadSchedule(
            timeZone: publisher.timeZone,
            days: [.init(start: try date(8, in: publisher)), day, .init(start: try date(10, in: publisher))]
        )
        let week = schedule.week(at: now, calendar: reader)
        #expect(week.map(\.count) == [1, 1, nil, nil, nil, nil, nil])
        #expect(week[0].thumbnails == ["exact"])
        #expect(week[1].thumbnails == ["untimed"])
        let dates = try [now, stamp, date(9, in: reader), date(10, in: reader)]
        #expect(schedule.entryDates(from: now, calendar: reader) == dates)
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
        var day = WeekAheadSchedule.Day(start: Calendar.current.startOfDay(for: .now))
        day.append(time: nil) { episode.thumbnail }
        day.append(time: nil) { "other.jpg" }
        let snapshot = UpNextWidgetSnapshot(
            hasTrackedShows: true, rows: [episode], weekAhead: .init(timeZone: .current, days: [day])
        )
        let images = [
            "thumbnail.jpg": Data([1]), "poster.jpg": Data([2]), "backdrop.jpg": Data([3]), "other.jpg": Data([4])
        ]
        func publish(_ snapshot: UpNextWidgetSnapshot, images: [String: Data] = [:]) throws -> Bool {
            let plan = try writer.plan(
                .init(upNext: snapshot), availableArtwork: Set(images.keys)
            )
            var changed = false
            try writer.write(plan, images: images) { _ in changed = true }
            return changed
        }
        #expect(try publish(snapshot, images: images))
        #expect(try !publish(snapshot, images: images))
        episode.poster = nil
        episode.backdrop = nil
        let published = try #require(UpNextWidgetSnapshot.read(from: files))
        #expect(published.rows == [episode])
        let stack = published.weekAhead?.week(at: day.start, calendar: .current).first
        #expect(stack?.count == 2)
        #expect(stack?.thumbnails == ["thumbnail.jpg", nil])
        #expect(try FileManager.default.contentsOfDirectory(atPath: files.images.path) == ["thumbnail.jpg"])

        // A legacy oversized file must be charged at its actual size, even on a cache hit.
        try Data(repeating: 1, count: 11).write(to: files.image("thumbnail.jpg"))
        #expect(try publish(snapshot))
        #expect(UpNextWidgetSnapshot.read(from: files)?.imageFilenames.isEmpty == true)
        #expect(!FileManager.default.fileExists(atPath: files.image("thumbnail.jpg").path))

        let empty = UpNextWidgetSnapshot(hasTrackedShows: false, rows: [])
        #expect(try publish(empty))
        #expect(UpNextWidgetSnapshot.read(from: files) == empty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: files.images.path).isEmpty)

        let legacy = #"{"version":1,"hasTrackedShows":true,"airtimesOff":false,"rows":[]}"#
        try Data(legacy.utf8).write(to: files.snapshot(.upNext))
        let old = try #require(UpNextWidgetSnapshot.read(from: files))
        #expect(old.weekAhead == nil)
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
        @Test func artworkFocusSurvivesJPEGAndKeepsAnEdgeSubjectInASquare() throws {
            let context = try #require(
                CGContext(
                    data: nil, width: 800, height: 400, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
                ))
            let image = try #require(context.makeImage())
            var buffer: CVPixelBuffer?
            let status = CVPixelBufferCreate(nil, 68, 68, kCVPixelFormatType_OneComponent32Float, nil, &buffer)
            try #require(status == kCVReturnSuccess)
            let map = try #require(buffer)
            try #require(CVPixelBufferLockBaseAddress(map, []) == kCVReturnSuccess)
            let stride = CVPixelBufferGetBytesPerRow(map)
            let base = try #require(CVPixelBufferGetBaseAddress(map))
            memset(base, 0, stride * 68)
            // Two adjacent pixels fall in the same bin. Halving intensity quarters the weight.
            base.storeBytes(of: Float(1), toByteOffset: 32 * stride + 66 * 4, as: Float.self)
            base.storeBytes(of: Float(1), toByteOffset: 33 * stride + 67 * 4, as: Float.self)
            base.storeBytes(of: Float(0.5), toByteOffset: 6 * stride + 54 * 4, as: Float.self)
            CVPixelBufferUnlockBaseAddress(map, [])
            let attention = try #require(WidgetArtworkFocus.Attention(map: map))
            #expect(attention.columns[33] == 255 && attention.columns[27] == 32)
            #expect(attention.rows[16] == 255 && attention.rows[3] == 32)
            let focus = try #require(WidgetArtworkFocus.select(from: [], attention: attention))
            let data = try #require(WidgetPosterSize.backdrop.encode(image) { _ in focus })
            let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
            let decoded = try #require(WidgetArtworkFocus.read(from: source))
            #expect(decoded == focus)
            let offset = decoded.offset(
                for: CGSize(width: 800, height: 400), in: CGSize(width: 160, height: 160), hasBottomCaption: true)
            #expect(offset == CGSize(width: -80, height: 0))

            let thumbnail = try #require(WidgetPosterSize.thumbnail.encode(image) { _ in focus })
            let small = try #require(CGImageSourceCreateWithData(thumbnail as CFData, nil))
            #expect(WidgetArtworkFocus.read(from: small) == nil)
        }

        @Test func windowFollowsAttentionAcrossTheOldConfidenceCutoffAndAllowsForCaptions() throws {
            var profile = Data(repeating: 0, count: 34)
            profile[16] = 255
            let attention = WidgetArtworkFocus.Attention(columns: profile, rows: profile)
            let subject = CGRect(x: 0, y: 0, width: 0.2, height: 0.5)
            let expected = WidgetArtworkFocus(group: nil, attention: attention)
            for score: Float in [0.4, 0.6494, 0.6519, 0.9] {
                let regions = [(bounds: subject, confidence: score)]
                #expect(WidgetArtworkFocus.select(from: regions, attention: attention) == expected)
                #expect(WidgetArtworkFocus.select(from: regions, attention: nil) == nil)
            }
            let image = CGSize(width: 200, height: 400)
            let frame = CGSize(width: 200, height: 200)
            #expect(expected.offset(for: image, in: frame, hasBottomCaption: false) == .zero)
            #expect(expected.offset(for: image, in: frame, hasBottomCaption: true) == CGSize(width: 0, height: -16))
            #expect(expected.offset(for: CGSize(width: 400, height: 200), in: frame, hasBottomCaption: true) == .zero)
        }

        @Test func groupCropKeepsEverySubjectBeforeFollowingAttention() throws {
            let regions: [(bounds: CGRect, confidence: Float)] = [
                (CGRect(x: 0.42, y: 0.25, width: 0.10, height: 0.5), 0.55),
                (CGRect(x: 0.77, y: 0.25, width: 0.12, height: 0.5), 0.8),
                (CGRect(x: 0.65, y: 0.25, width: 0.10, height: 0.5), 0.9),
                (CGRect(x: 0, y: 0, width: 0.05, height: 0.05), 0.9)
            ]
            // The isolated peak would move the group out of the square.
            var profile = Data(repeating: 0, count: 34)
            profile[0] = 255
            let attention = WidgetArtworkFocus.Attention(columns: profile, rows: profile)
            let focus = try #require(WidgetArtworkFocus.select(from: regions, attention: attention))
            let image = CGSize(width: 400, height: 200)
            func offset(_ focus: WidgetArtworkFocus, width: CGFloat) -> CGSize {
                focus.offset(for: image, in: CGSize(width: width, height: 200), hasBottomCaption: false)
            }
            let square = offset(focus, width: 200)
            let left = 0.42 * image.width - 100 + square.width
            let right = 0.89 * image.width - 100 + square.width
            #expect(left > 0 && right < 200)
            #expect(offset(focus, width: 390) == .zero)
            #expect(offset(focus, width: 100).width == 150)
            let uncertain = try #require(WidgetArtworkFocus.select(from: regions.reversed(), attention: nil))
            #expect(offset(uncertain, width: 100) == .zero)
            #expect(offset(uncertain, width: 200) == square)
        }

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

        @MainActor @Test func circularAndWeekCountBeyondTheRowLimitAndLeaveIncompleteDaysUnknown() throws {
            let entries = (1...45).map { id in
                AnimeEntry(name: "Show \(id)", type: .series, posterPath: "/\(id).jpg", tmdbID: id)
            }
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            let byID = Dictionary(uniqueKeysWithValues: entries.map { ($0.libraryIdentity, $0) })
            let query = AiringTimelineQuery(
                candidates: Set(byID.keys), language: .english, fetcherID: ObjectIdentifier(UpNextWidgetPublisher.self),
                now: now, timeZone: .gmt
            )
            let tomorrow = query.today.addingTimeInterval(86_400)
            let partial = tomorrow.addingTimeInterval(86_400)
            let airing = tomorrow.addingTimeInterval(3600)
            let rows = entries.enumerated().map { index, entry in
                AiringTimelineRow(
                    seriesID: index + 1, entryID: entry.libraryIdentity, day: index < 41 ? query.today : tomorrow,
                    episode: nil,
                    kind: index < 41
                        ? .expected(nil)
                        : .exact(show: makeBroadcastTestShow(id: index + 1), airStamp: airing, dateAssessment: .agrees)
                )
            }
            let missing = AiringTimelineRow(
                seriesID: 46, entryID: .init(entryType: .series, tmdbID: 46), day: partial, episode: nil,
                kind: .expected(nil)
            )
            let content = AiringTimelineContent(
                today: query.today,
                days: [
                    .init(date: query.today, rows: Array(rows.prefix(41))),
                    .init(date: tomorrow, rows: Array(rows.suffix(4))), .init(date: partial, rows: [missing])
                ],
                stripDays: [query.today, tomorrow, partial, partial.addingTimeInterval(86_400)]
            )
            let projection = try #require(
                UpNextWidgetPublisher.project(
                    content: content, query: query, entries: byID, installedKinds: [.upNext, .weekAhead], now: now
                )
            )
            #expect(projection.snapshot.rows.count == 40)
            let schedule = try #require(projection.snapshot.weekAhead)
            let week = schedule.week(at: now, calendar: query.calendar)
            #expect(week.map(\.count) == [41, 4, nil, 0, nil, nil, nil])
            let posters = try entries[41...43].map { try #require($0.posterImage(.posterThumbnail)) }
            let filenames: [String?] = posters.map { WidgetPosterSize.thumbnail.filename(for: $0.url) }
            #expect(week[1].thumbnails == filenames)
            #expect(projection.sources.isSuperset(of: posters))
            let hidden = try #require(entries[44].posterImage(.posterThumbnail))
            #expect(!projection.sources.contains(hidden))

            // The circular accessory can be the only installed widget. Its last airtime
            // and the expiry of its last known zero both fall beyond the row timeline.
            let upNext = try #require(
                UpNextWidgetPublisher.project(content: content, query: query, entries: byID, now: now))
            #expect(upNext.snapshot.rows == projection.snapshot.rows)
            #expect(upNext.sources.count == 40)
            let counts = try #require(upNext.snapshot.weekAhead)
            let calendar = query.calendar
            #expect(counts.week(at: now, calendar: calendar).map(\.count) == week.map(\.count))
            #expect(counts.week(at: now, calendar: calendar).allSatisfy { $0.thumbnails.isEmpty })
            #expect(counts.week(at: tomorrow, calendar: calendar).first?.count == 4)
            #expect(counts.week(at: airing, calendar: calendar).first?.count == 0)
            #expect(counts.week(at: partial, calendar: calendar).first?.count == nil)
            let expiry = partial.addingTimeInterval(2 * 86_400)
            #expect(counts.week(at: expiry, calendar: calendar).isEmpty)
            #expect(
                counts.entryDates(from: now, calendar: calendar) == [
                    now, tomorrow, airing, partial, partial.addingTimeInterval(86_400), expiry
                ])
        }

        @MainActor @Test func weekRequiresFreshRecordsForCountsButKeepsCachedRows() throws {
            let entry = AnimeEntry(name: "Series", type: .series, tmdbID: 1)
            // Santiago skips midnight on September 5. September 10 must still have a known count.
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try #require(TimeZone(identifier: "America/Santiago"))
            let now = try #require(calendar.date(from: DateComponents(year: 2027, month: 9, day: 4, hour: 12)))
            let query = AiringTimelineQuery(
                candidates: [entry.libraryIdentity], language: .english,
                fetcherID: ObjectIdentifier(UpNextWidgetPublisher.self), now: now, timeZone: calendar.timeZone
            )
            func project(_ records: [Int: AiringTimelineShowRecord]) throws -> UpNextWidgetSnapshot {
                let content = AiringTimelineBuilder.content(records: records, query: query, now: now)
                #expect(content.stripDays.map { calendar.component(.hour, from: $0) } == [0, 1, 0, 0, 0, 0, 0])
                let projection = try #require(
                    UpNextWidgetPublisher.project(
                        content: content, query: query, entries: [entry.libraryIdentity: entry],
                        installedKinds: [.weekAhead], now: now
                    )
                )
                return projection.snapshot
            }
            #expect(try project([:]).weekAhead == nil)
            func record(age: TimeInterval, next: TMDbNextEpisodeSchedule? = nil) -> AiringTimelineShowRecord {
                AiringTimelineShowRecord(
                    seriesID: 1, fetchedAt: now.addingTimeInterval(-age),
                    details: .init(
                        schedule: .init(firstAirDate: nil, nextEpisode: next, seasonAirDates: [:]),
                        externalIDs: .init(tvdbID: nil, imdbID: nil)
                    ),
                    seasonNumbers: next.map { [$0.seasonNumber] } ?? [], episodes: next.map { [$0] } ?? []
                )
            }
            let closedLimit = AiringTimelinePolicy.closedRecordMaxAge
            let schedule = try #require(try project([1: record(age: closedLimit)]).weekAhead)
            #expect(schedule.week(at: now, calendar: query.calendar).map(\.count) == [0, 0, 0, 0, 0, 0, 0])
            #expect(try project([1: record(age: closedLimit + 1)]).weekAhead == nil)

            let next = TMDbNextEpisodeSchedule(seasonNumber: 1, airDate: query.calendarToday, episodeNumber: 5)
            let stale = try project([1: record(age: AiringTimelinePolicy.openRecordMaxAge + 1, next: next)])
            #expect(stale.rows.map(\.title) == ["Series"])
            #expect(stale.weekAhead == nil)
        }

        @MainActor @Test(arguments: [true, false])
        func shortVisitPublishesTimelineOrDiskCacheBeforeArtwork(earlyTimeline: Bool) async throws {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let files = WidgetSnapshotFiles(directory: directory.appendingPathComponent("Widgets"))
            let cache = AiringTimelineCache(directory: directory)
            let store = makeStore(enabled: false, bootstrapState: .completed, hasTMDbAPIKey: false)
            let entry = AnimeEntry(
                name: "Series", type: .series, posterPath: "/series.jpg", tmdbID: 1,
                detail: AnimeEntryDetail(language: "en", title: "Series", status: "Returning Series"))
            try store.repository.newEntry(entry)
            try store.refreshLibrary()
            let query = store.airingTimelineQuery(entries: store.airingTimelineEntries)
            let next = TMDbNextEpisodeSchedule(seasonNumber: 1, airDate: query.calendarToday, episodeNumber: 5)
            let record = AiringTimelineShowRecord(
                seriesID: 1, fetchedAt: .now,
                details: .init(
                    schedule: .init(firstAirDate: nil, nextEpisode: next, seasonAirDates: [:]),
                    externalIDs: .init(tvdbID: nil, imdbID: nil)), seasonNumbers: [1], episodes: [next])
            if !earlyTimeline { await cache.save(record) }
            let lookup = SyncTestSuspension<Void>()
            let reloads = Mutex<[WidgetSnapshotKind]>([])
            let publisher = WidgetPublisher(
                prepareArtwork: { _, _ in
                    Issue.record("Unexpected artwork preparation")
                    return [:]
                },
                reload: { kind in reloads.withLock { $0.append(kind) } })
            let schedule = UpNextWidgetPublisher(publisher: publisher, files: files, cache: cache) {
                await lookup.pause("widget installation lookup")
                return .init(kinds: [.upNext, .weekAhead])
            }
            schedule.setForeground(true, library: store)
            try await waitForSyncTestCondition("installation lookup") { lookup.isWaiting }
            if earlyTimeline {
                let content = AiringTimelineBuilder.content(records: [1: record], query: query, now: .now)
                schedule.publish(content: content, query: query, library: store)
                try await waitForSyncTestCondition("metadata before discovery") {
                    UpNextWidgetSnapshot.read(from: files) != nil
                }
                #expect(reloads.withLock { $0.isEmpty })
            }
            schedule.setForeground(false, library: store)
            lookup.resume(returning: ())
            try await waitForSyncTestCondition("both readers notified") { reloads.withLock { $0.count >= 2 } }
            let snapshot = try #require(UpNextWidgetSnapshot.read(from: files))
            #expect(snapshot.rows.map(\.title) == ["Series"])
            #expect(snapshot.weekAhead?.week(at: .now, calendar: query.calendar).first?.count == 1)
            #expect(snapshot.imageFilenames.isEmpty)
            #expect(reloads.withLock { Set($0) } == [.upNext, .weekAhead])
        }

        @Test func weekAheadJoiningUpNextReloadsEvenWhenTheScheduleDoesNotChangeAgain() async {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let files = WidgetSnapshotFiles(directory: directory)
            let reloads = Mutex<[WidgetSnapshotKind]>([])
            let publisher = WidgetPublisher(reload: { kind in reloads.withLock { $0.append(kind) } })
            let schedule = WidgetSnapshots(upNext: .init(hasTrackedShows: false, rows: []))
            let both = WidgetInstallations(kinds: [.upNext, .weekAhead])

            await publisher.updateInstallations(.init(kinds: [.upNext]), files: files)
            await publisher.publish(schedule, sources: [], files: files)
            #expect(reloads.withLock { $0 } == [.upNext])

            await publisher.updateInstallations(both, files: files)
            #expect(reloads.withLock { $0 } == [.upNext, .weekAhead])
            await publisher.publish(schedule, sources: [], files: files)
            await publisher.updateInstallations(both, files: files)
            #expect(reloads.withLock { $0 } == [.upNext, .weekAhead])
        }

        @MainActor @Test func weekOnlyInstallationPublishesAndReloadsSharedScheduleWithOnlyThumbnails() async throws {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let files = WidgetSnapshotFiles(directory: directory)
            let reloads = Mutex<[WidgetSnapshotKind]>([])
            let publisher = WidgetPublisher(
                prepareArtwork: { _, needed in needed.mapValues { _ in Data([1]) } },
                reload: { kind in reloads.withLock { $0.append(kind) } }
            )
            let installation = WidgetInstallations(kinds: [.weekAhead])
            await publisher.updateInstallations(installation, files: files)
            let entry = AnimeEntry(
                name: "Series", type: .series, posterPath: "/poster.jpg", backdropPath: "/backdrop.jpg", tmdbID: 1
            )
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            let query = AiringTimelineQuery(
                candidates: [entry.libraryIdentity], language: .english,
                fetcherID: ObjectIdentifier(UpNextWidgetPublisher.self), now: now, timeZone: .gmt
            )
            let row = AiringTimelineRow(
                seriesID: 1, entryID: entry.libraryIdentity, day: query.today, episode: nil, kind: .expected(nil)
            )
            let content = AiringTimelineContent(
                today: query.today, days: [.init(date: query.today, rows: [row])], stripDays: [query.today]
            )
            let projection = try #require(
                UpNextWidgetPublisher.project(
                    content: content, query: query, entries: [entry.libraryIdentity: entry],
                    installedKinds: installation.scheduleKinds, now: now
                )
            )
            await publisher.publish(.init(upNext: projection.snapshot), sources: projection.sources, files: files)
            await publisher.updateInstallations(installation, files: files)
            let published = try #require(UpNextWidgetSnapshot.read(from: files))
            let poster = try #require(entry.posterImage(.posterThumbnail))
            #expect(published.rows.map(\.title) == ["Series"])
            #expect(published.rows.first?.poster == nil)
            #expect(published.imageFilenames == [WidgetPosterSize.thumbnail.filename(for: poster.url)])
            #expect(reloads.withLock { $0 } == [.weekAhead, .weekAhead])

            await publisher.updateInstallations(.init(kinds: [.upNext, .weekAhead]), files: files)
            await publisher.publish(.init(upNext: .init(hasTrackedShows: false, rows: [])), sources: [], files: files)
            let recipients = reloads.withLock { Set($0.suffix(2)) }
            #expect(recipients == [.upNext, .weekAhead])
            await publisher.updateInstallations(.init(kinds: []), files: files)
            #expect(UpNextWidgetSnapshot.read(from: files)?.hasTrackedShows == false)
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
