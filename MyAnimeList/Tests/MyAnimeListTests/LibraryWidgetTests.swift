//
//  LibraryWidgetTests.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

import DataProvider
import Foundation
import Testing

@testable import MyAnimeList

struct LibraryWidgetTests {
    @Test func removingAnUninstalledKindReclaimsBudgetAndKeepsSharedImages() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = WidgetSnapshotFiles(directory: directory)
        let writer = WidgetSnapshotWriter(files: files, imageBudget: 12, imageCharge: { _ in 6 })
        let now = Date.now
        let episode = UpNextWidgetRow(
            episode: .init(entryID: "series:1", seriesID: 1, seasonNumber: 1, episodeNumber: 1),
            title: "One", episodeTitle: nil, day: .init(), airtime: now, thumbnail: "a.jpg", poster: nil
        )
        let watching = ContinueWatchingSnapshot(rows: [
            .init(id: "series:1", title: "One", thumbnail: "a.jpg", poster: "b.jpg")
        ])
        let shelf = FromYourShelfSnapshot(
            categories: [],
            pools: [
                .init(filter: .all, picks: [pick("two", poster: "c.jpg")])
            ])
        let image = Data(repeating: 0, count: 6)

        let upNext = UpNextWidgetSnapshot(hasTrackedShows: true, rows: [episode])
        _ = try publish(
            .init(upNext: upNext, continueWatching: watching), using: writer,
            images: [
                "a.jpg": image, "b.jpg": image
            ])
        #expect(try publish(.init(shelf: shelf), using: writer, images: ["c.jpg": image]) == [.fromYourShelf])
        #expect(try publish(.init(shelf: shelf), using: writer, images: ["c.jpg": image]).isEmpty)
        #expect(FromYourShelfSnapshot.read(from: files)?.pool(for: .all)?.picks.first?.poster == nil)

        try writer.removeSnapshots(except: [.upNext, .fromYourShelf])
        #expect(!FileManager.default.fileExists(atPath: files.snapshot(.continueWatching).path))
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: files.images.path)) == ["a.jpg"])
        #expect(try publish(.init(shelf: shelf), using: writer, images: ["c.jpg": image]) == [.fromYourShelf])
        #expect(FromYourShelfSnapshot.read(from: files)?.pool(for: .all)?.picks.first?.poster == "c.jpg")
        #expect(UpNextWidgetSnapshot.read(from: files)?.rows == [episode])
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: files.images.path)) == ["a.jpg", "c.jpg"])
    }

    @Test func priorityWidgetArtComesOutOfTheBudgetBeforeShelfShares() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = WidgetSnapshotFiles(directory: directory)
        let writer = WidgetSnapshotWriter(files: files, imageBudget: 20, imageCharge: { _ in 4 })
        let image = Data(repeating: 0, count: 4)
        let favorites = ShelfWidgetFilter(categoryID: nil, status: .favorites)
        let filters: Set<ShelfWidgetFilter> = [.all, favorites]
        let shelf = FromYourShelfSnapshot(
            categories: [],
            pools: [
                .init(filter: .all, picks: [pick("a", poster: "a.jpg"), pick("b", poster: "b.jpg")]),
                .init(
                    filter: favorites,
                    picks: [
                        pick("c", favorite: true, poster: "c.jpg"), pick("shared", favorite: true, poster: "shared.jpg")
                    ])
            ])
        let shelfImages = Dictionary(uniqueKeysWithValues: shelf.imageFilenames.map { ($0, image) })
        let upNext = UpNextWidgetSnapshot(
            hasTrackedShows: true,
            rows: [
                .init(
                    episode: .init(entryID: "series:1", seriesID: 1, seasonNumber: 1, episodeNumber: 1),
                    title: "Up Next", episodeTitle: nil, day: .init(), airtime: .now,
                    thumbnail: "next.jpg", poster: "shared.jpg"
                )
            ])
        let watching = ContinueWatchingSnapshot(rows: [.init(id: "series:2", title: "Watching", poster: "watching.jpg")]
        )
        _ = try publish(.init(shelf: shelf), using: writer, filters: filters, images: shelfImages)
        #expect(FromYourShelfSnapshot.read(from: files) == shelf)

        let changes = try publish(
            .init(upNext: upNext, continueWatching: watching), using: writer, filters: filters,
            images: ["next.jpg": image, "watching.jpg": image]
        )
        #expect(changes == [.upNext, .continueWatching, .fromYourShelf])
        #expect(try publish(.init(shelf: shelf), using: writer, filters: filters, images: shelfImages).isEmpty)
        #expect(UpNextWidgetSnapshot.read(from: files) == upNext)
        #expect(ContinueWatchingSnapshot.read(from: files) == watching)

        let trimmedShelf = try #require(FromYourShelfSnapshot.read(from: files))
        #expect(trimmedShelf.pools.map { $0.picks.map(\.id) } == [["a", "b"], ["c", "shared"]])
        #expect(trimmedShelf.imageFilenames == ["a.jpg", "c.jpg"])
        let resident = try FileManager.default.contentsOfDirectory(atPath: files.images.path)
        #expect(Set(resident) == ["a.jpg", "c.jpg", "shared.jpg", "next.jpg", "watching.jpg"])
        #expect(try resident.reduce(0) { try $0 + Data(contentsOf: files.image($1)).count } == writer.imageBudget)
    }

    @Test func newShelfPoolGetsAnEqualShareFromAnAlreadyFullPool() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = WidgetSnapshotFiles(directory: directory)
        let writer = WidgetSnapshotWriter(files: files, imageBudget: 16, imageCharge: { _ in 4 })
        let image = Data(repeating: 0, count: 4)
        let all = FromYourShelfSnapshot.Pool(
            filter: .all, picks: ["a", "b", "c", "d"].map { pick($0, poster: "\($0).jpg") }
        )
        let favorites = ShelfWidgetFilter(categoryID: nil, status: .favorites)
        let new = FromYourShelfSnapshot.Pool(
            filter: favorites, picks: ["e", "f", "g"].map { pick($0, favorite: true, poster: "\($0).jpg") }
        )
        let original = FromYourShelfSnapshot(categories: [], pools: [all])
        let images = Dictionary(uniqueKeysWithValues: original.imageFilenames.map { ($0, image) })
        _ = try publish(.init(shelf: original), using: writer, images: images)
        #expect(FromYourShelfSnapshot.read(from: files) == original)

        let updated = FromYourShelfSnapshot(categories: [], pools: [all, new])
        let plan = try writer.plan(
            .init(shelf: updated), installedShelfFilters: [.all, favorites], availableArtwork: updated.imageFilenames
        )
        #expect(Set(plan.artworkToPrepare.keys) == ["e.jpg", "f.jpg"])
        try writer.write(plan, images: plan.artworkToPrepare.mapValues { _ in image })
        let snapshots = try #require(FromYourShelfSnapshot.read(from: files))
        #expect(snapshots.pool(for: .all)?.picks.compactMap(\.poster) == ["a.jpg", "b.jpg"])
        #expect(snapshots.pool(for: favorites)?.picks.compactMap(\.poster) == ["e.jpg", "f.jpg"])
        #expect(
            Set(try FileManager.default.contentsOfDirectory(atPath: files.images.path)) == [
                "a.jpg", "b.jpg", "e.jpg", "f.jpg"
            ])
    }

    @Test func budgetRejectedPostersStayOutOfPreparationOnRepeatedPublishes() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = WidgetSnapshotFiles(directory: directory)
        let writer = WidgetSnapshotWriter(files: files, imageBudget: 8, imageCharge: { _ in 4 })
        let shelf = FromYourShelfSnapshot(
            categories: [],
            pools: [
                .init(filter: .all, picks: ["a", "b", "c"].map { pick($0, poster: "\($0).jpg") })
            ])
        let updates = WidgetSnapshots(shelf: shelf)
        let initial = try writer.plan(updates, installedShelfFilters: [.all], availableArtwork: shelf.imageFilenames)
        #expect(Set(initial.artworkToPrepare.keys) == ["a.jpg", "b.jpg"])
        // A small encoded file is charged the same as a new file in the next planning pass.
        try writer.write(initial, images: initial.artworkToPrepare.mapValues { _ in Data([0]) })
        let repeated = try writer.plan(updates, installedShelfFilters: [.all], availableArtwork: shelf.imageFilenames)
        #expect(repeated.artworkToPrepare.isEmpty)
        #expect(repeated.snapshots.shelf?.imageFilenames == ["a.jpg", "b.jpg"])
    }

    #if os(iOS)
        @MainActor @Test func trackingPreferenceOmitsProgressAndAirDaysWithoutDroppingTheTitle() throws {
            let name = UUID().uuidString
            let defaults = try #require(UserDefaults(suiteName: name))
            defer { defaults.removePersistentDomain(forName: name) }
            let store = LibraryStore(
                dataProvider: DataProvider(inMemory: true), preferences: LibraryPreferences(defaults: defaults)
            )
            let firstAirDate = Date(timeIntervalSince1970: 1_800_000_000)
            let series = AnimeEntry(
                name: "Series", type: .series, tmdbID: 42,
                detail: AnimeEntryDetail(
                    language: "en", title: "Series",
                    seasons: [
                        .init(id: 3, seasonNumber: 3, title: "Season 3", episodeCount: 5)
                    ])
            )
            let season = AnimeEntry(
                name: "Season 3", type: .season(seasonNumber: 3, parentSeriesID: 42), tmdbID: 43,
                detail: AnimeEntryDetail(
                    language: "en", title: "Season 3", episodeCount: 5,
                    episodes: [.init(id: 5, episodeNumber: 5, title: "Fifth", airDate: firstAirDate)]
                )
            )
            series.childSeasonEntries = [season]
            series.watchStatus = .watching
            series.applyEpisodeProgressSnapshot(seasonNumber: 3, watchedThroughEpisode: 4, updatedAt: .now)

            defaults.set(true, forKey: .episodeProgressTrackingEnabled)
            store.reloadPersistedPreferences()
            let (enabled, _) = LibraryWidgetPublisher.continueWatching(
                from: [series], tracksProgress: store.tracksEpisodeProgress
            )
            let enabledRow = try #require(enabled.rows.first)
            let progress = try #require(enabledRow.progress)
            #expect(progress.seasonNumber == 3)
            #expect(progress.watched == 4)
            #expect(progress.total == 5)
            #expect(progress.unwatchedAirDays?.count == 1)

            defaults.set(false, forKey: .episodeProgressTrackingEnabled)
            store.reloadPersistedPreferences()
            let (disabled, _) = LibraryWidgetPublisher.continueWatching(
                from: [series], tracksProgress: store.tracksEpisodeProgress
            )
            let disabledRow = try #require(disabled.rows.first)
            #expect(disabledRow.id == enabledRow.id)
            #expect(disabledRow.title == enabledRow.title)
            #expect(disabledRow.progress == nil)
            #expect(series.latestEpisodeProgressSummary?.watchedThroughEpisode == 4)
        }
    #endif

    @Test func behindChangesAtLocalDayBoundariesWithoutRepublishing() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        func day(_ n: Int) -> DateComponents { DateComponents(year: 2026, month: 3, day: n) }
        func midnight(_ n: Int) throws -> Date { try #require(calendar.date(from: day(n))) }
        // March 8 has 23 hours. Two episodes share that day, and another airs the next day.
        let progress = ContinueWatchingSnapshot.Progress(
            seasonNumber: 3, watched: 4, total: 9,
            unwatchedAirDays: [day(5), day(8), day(8), day(9), day(12)]
        )
        let snapshot = ContinueWatchingSnapshot(rows: [
            .init(id: "movie:1", title: "First"),
            .init(id: "series:2", title: "Second", progress: progress)
        ])
        let decoded = try JSONDecoder().decode(ContinueWatchingSnapshot.self, from: JSONEncoder().encode(snapshot))
        let now = try midnight(7)
        let expected = [now, try midnight(8), try midnight(10), try midnight(12), try midnight(13)]
        let scheduled = decoded.entryDates(from: now, calendar: calendar, rowLimit: 3)
        #expect(scheduled == expected)
        #expect(decoded.entryDates(from: now, calendar: calendar, rowLimit: 1) == [now])
        #expect(scheduled.map { progress.behindCount(at: $0, calendar: calendar) } == [1, nil, 4, nil, 5])
    }

    @Test func unseenFiltersUseOnlyMatchingFallbackPicks() {
        let blueFavorites = ShelfWidgetFilter(categoryID: "blue", status: .favorites)
        let blueWatched = ShelfWidgetFilter(categoryID: "blue", status: .watched)
        let blue = pick("blue", categories: ["blue"], favorite: true)
        let snapshot = FromYourShelfSnapshot(
            categories: [.init(id: "blue", name: "Blue")],
            pools: [
                .init(
                    filter: .all, picks: [blue, pick("red", favorite: true), pick("otherBlue", categories: ["blue"])]),
                .init(filter: blueWatched, picks: [])
            ])

        #expect(snapshot.pool(for: blueFavorites)?.picks == [blue])
        #expect(snapshot.pool(for: blueWatched)?.picks == [])
        #expect(snapshot.pool(for: .init(categoryID: nil, status: .dropped)) == nil)
        #expect(snapshot.pool(for: .init(categoryID: "deleted", status: .favorites))?.picks == [])
    }

    @Test func shelfChangesAtTheHourWithoutRepeatingUntilThePoolCycles() {
        let first = pick("first")
        let second = pick("second")
        let pool = FromYourShelfSnapshot.Pool(filter: .all, picks: [first, second])
        let start = Date(timeIntervalSince1970: 0)
        #expect(pool.pick(at: start) == first)
        #expect(pool.pick(at: start.addingTimeInterval(3_599)) == first)
        #expect(pool.pick(at: start.addingTimeInterval(3_600)) == second)
        #expect(pool.pick(at: start.addingTimeInterval(7_200)) == first)
    }

    @Test func libraryURLsRoundTrip() {
        for route in [WidgetRoute.library, .entry("series:30 & 日本語")] {
            #expect(WidgetRoute(url: route.url) == route)
        }
        #expect(WidgetRoute(url: URL(string: "anishelf://library?entry=")!) == nil)
        #expect(WidgetRoute(url: URL(string: "anishelf://library?unknown=1")!) == nil)
    }

    private func publish(
        _ snapshots: WidgetSnapshots, using writer: WidgetSnapshotWriter, filters: Set<ShelfWidgetFilter> = [.all],
        images: [String: Data]
    ) throws -> Set<WidgetSnapshotKind> {
        let plan = try writer.plan(
            snapshots, installedShelfFilters: filters, availableArtwork: Set(images.keys)
        )
        var changed = Set<WidgetSnapshotKind>()
        try writer.write(plan, images: images) { changed.insert($0) }
        return changed
    }

    private func pick(
        _ id: String, categories: [String] = [], favorite: Bool = false, poster: String? = nil
    ) -> FromYourShelfSnapshot.Pick {
        .init(id: id, title: id, status: .watching, favorite: favorite, categoryIDs: categories, poster: poster)
    }
}
