//
//  LibraryWidgetTests.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

import DataProvider
import Foundation
import Synchronization
import Testing

@testable import MyAnimeList

struct LibraryWidgetTests {
    @Test func backdropReferencesRoundTripAndMissingBackdropsLeavePosterFallbacks() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = WidgetSnapshotFiles(directory: directory)
        let writer = WidgetSnapshotWriter(files: files)
        let row = UpNextWidgetRow(
            episode: .init(entryID: "series:1", seriesID: 1, seasonNumber: 1, episodeNumber: 1),
            title: "One", episodeTitle: nil, day: .init(), airtime: nil, poster: "poster.jpg", backdrop: "backdrop.jpg"
        )
        let watching = ContinueWatchingSnapshot.Row(
            id: "series:1", title: "One", poster: "poster.jpg", backdrop: "backdrop.jpg"
        )
        var shelfPick = pick("series:1", poster: "poster.jpg")
        shelfPick.backdrop = "backdrop.jpg"
        shelfPick.synopsis = "A short overview."
        let snapshots = WidgetSnapshots(
            upNext: .init(hasTrackedShows: true, rows: [row]),
            continueWatching: .init(rows: [watching]),
            shelf: .init(categories: [], pools: [.init(filter: .all, picks: [shelfPick])])
        )
        let images = ["poster.jpg": Data([1]), "backdrop.jpg": Data([2])]

        let plan = try writer.plan(snapshots, installedShelfFilters: [.all], availableArtwork: Set(images.keys))
        #expect(plan.artworkToPrepare == ["poster.jpg": .poster, "backdrop.jpg": .backdrop])
        try writer.write(plan, images: images)
        #expect(UpNextWidgetSnapshot.read(from: files)?.rows == [row])
        #expect(ContinueWatchingSnapshot.read(from: files)?.rows == [watching])
        #expect(FromYourShelfSnapshot.read(from: files)?.pool(for: .all)?.picks == [shelfPick])

        try FileManager.default.removeItem(at: files.image("backdrop.jpg"))
        try writer.write(writer.plan(snapshots, installedShelfFilters: [.all]))
        let fallback = WidgetSnapshots(reading: files)
        #expect(fallback.imageFilenames == ["poster.jpg"])
        #expect(fallback.upNext?.rows.first?.backdrop == nil)
        #expect(fallback.continueWatching?.rows.first?.backdrop == nil)
        #expect(fallback.shelf?.pool(for: .all)?.picks.first?.backdrop == nil)
        #expect(fallback.shelf?.pool(for: .all)?.picks.first?.poster == "poster.jpg")
        #expect(fallback.shelf?.pool(for: .all)?.picks.first?.synopsis == shelfPick.synopsis)
    }

    @Test func shelfBudgetCoversDistinctPicksBeforeAdmittingAlternatePosters() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let writer = WidgetSnapshotWriter(
            files: .init(directory: directory), imageBudget: 12, imageCharge: { _ in 6 }
        )
        var withBackdrop = pick("one", poster: "one-poster.jpg")
        withBackdrop.backdrop = "one-backdrop.jpg"
        let posterOnly = pick("two", poster: "two-poster.jpg")
        let snapshots = WidgetSnapshots(
            shelf: .init(categories: [], pools: [.init(filter: .all, picks: [withBackdrop, posterOnly])])
        )
        let plan = try writer.plan(
            snapshots, installedShelfFilters: [.all], availableArtwork: snapshots.imageFilenames
        )
        #expect(plan.artworkToPrepare == ["one-backdrop.jpg": .backdrop, "two-poster.jpg": .poster])
    }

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

    @Test func residentShelfPostersSurviveUntilPriorityArtworkIsReady() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = WidgetSnapshotFiles(directory: directory)
        let writer = WidgetSnapshotWriter(files: files, imageBudget: 8, imageCharge: { _ in 4 })
        let image = Data(repeating: 0, count: 4)
        let shelf = FromYourShelfSnapshot(
            categories: [],
            pools: [.init(filter: .all, picks: [pick("a", poster: "a.jpg"), pick("b", poster: "b.jpg")])]
        )
        _ = try publish(.init(shelf: shelf), using: writer, images: ["a.jpg": image, "b.jpg": image])

        let watching = ContinueWatchingSnapshot(rows: [.init(id: "c", title: "C", poster: "c.jpg")])
        let updates = WidgetSnapshots(continueWatching: watching)
        try writer.write(writer.plan(updates, installedShelfFilters: [.all]))
        let pending = try writer.plan(updates, installedShelfFilters: [.all], availableArtwork: ["c.jpg"])
        #expect(Set(pending.artworkToPrepare.keys) == ["c.jpg"])
        #expect(FromYourShelfSnapshot.read(from: files)?.imageFilenames == ["a.jpg", "b.jpg"])
        #expect(FileManager.default.fileExists(atPath: files.image("b.jpg").path))

        _ = try publish(updates, using: writer, images: ["c.jpg": image])
        #expect(FromYourShelfSnapshot.read(from: files)?.imageFilenames == ["a.jpg"])
        #expect(ContinueWatchingSnapshot.read(from: files)?.imageFilenames == ["c.jpg"])
        #expect(!FileManager.default.fileExists(atPath: files.image("b.jpg").path))
    }

    #if os(iOS)
        @MainActor @Test(arguments: [48, 71])
        func shelfPublishesSuccessiveBoundedWindowsEvenWhenLaunchesSkipDays(count: Int) throws {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let files = WidgetSnapshotFiles(directory: directory)
            let writer = WidgetSnapshotWriter(files: files)
            let entries = (1...count).map { AnimeEntry(name: "Title \($0)", type: .movie, tmdbID: $0) }
            let projection = ShelfWidgetProjection(entries: entries, categories: [])
            let interval = FromYourShelfSnapshot.rotationInterval
            let limit = FromYourShelfSnapshot.poolLimit
            var shown = Set<String>()
            for page in 0..<((count + limit - 1) / limit) {
                let start = Date(timeIntervalSince1970: Double(page * 48 + 4) * interval)
                let (snapshot, _) = projection.snapshot(
                    filters: [.all], previous: FromYourShelfSnapshot.read(from: files), now: start,
                    preparesArtwork: true
                )
                _ = try publish(.init(shelf: snapshot), using: writer, images: [:])
                let pool = try #require(snapshot.pool(for: .all))
                #expect(pool.picks.count == limit)
                #expect(pool.pageStartID == pool.picks.first?.id)
                for hour in 0..<limit {
                    let date = start.addingTimeInterval(Double(hour) * interval)
                    #expect(pool.pick(at: date)?.id == pool.picks[hour].id)
                }
                shown.formUnion(pool.picks.map(\.id))
            }
            #expect(shown == Set(entries.map { $0.libraryIdentity.rawID }))
        }

        @MainActor @Test func dataOnlyShelfPublishKeepsThePageAndArtUntilForegroundRollover() throws {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let files = WidgetSnapshotFiles(directory: directory)
            let writer = WidgetSnapshotWriter(files: files)
            let entries = (1...48).map { id in
                AnimeEntry(name: "Title \(id)", type: .movie, posterPath: "/\(id).jpg", tmdbID: id)
            }
            let initial = ShelfWidgetProjection(entries: entries, categories: [])
            let initialDate = Date(timeIntervalSince1970: 0)
            let laterDate = initialDate.addingTimeInterval(48 * FromYourShelfSnapshot.rotationInterval)
            let (first, _) = initial.snapshot(filters: [.all], previous: nil, now: initialDate, preparesArtwork: true)
            let images = Dictionary(uniqueKeysWithValues: first.imageFilenames.map { ($0, Data([0])) })
            #expect(images.count == FromYourShelfSnapshot.poolLimit)
            _ = try publish(.init(shelf: first), using: writer, images: images)

            let firstPool = try #require(first.pool(for: .all))
            let edited = try #require(entries.first { $0.libraryIdentity.rawID == firstPool.pageStartID })
            edited.name = "Updated title"
            let updated = ShelfWidgetProjection(entries: entries, categories: [])
            let (background, sources) = updated.snapshot(
                filters: [.all], previous: FromYourShelfSnapshot.read(from: files), now: laterDate,
                preparesArtwork: false
            )
            #expect(sources.isEmpty)
            _ = try publish(.init(shelf: background), using: writer, images: [:])
            let committed = try #require(FromYourShelfSnapshot.read(from: files))
            let backgroundPool = try #require(committed.pool(for: .all))
            #expect(backgroundPool.pageStartID == firstPool.pageStartID)
            #expect(backgroundPool.firstHour == firstPool.firstHour)
            #expect(backgroundPool.picks.map(\.id) == firstPool.picks.map(\.id))
            #expect(backgroundPool.picks.first?.title == "Updated title")
            #expect(committed.imageFilenames == first.imageFilenames)
            #expect(Set(try FileManager.default.contentsOfDirectory(atPath: files.images.path)) == first.imageFilenames)

            let (foreground, _) = updated.snapshot(
                filters: [.all], previous: committed, now: laterDate, preparesArtwork: true
            )
            let nextPool = try #require(foreground.pool(for: .all))
            #expect(Set(nextPool.picks.map(\.id)).isDisjoint(with: firstPool.picks.map(\.id)))
            #expect(nextPool.firstHour == FromYourShelfSnapshot.rotationHour(at: laterDate))
        }

        @MainActor @Test func shelfRolloverKeepsItsIllustratedPageUntilAllAdmittedPostersAreReady() async throws {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let files = WidgetSnapshotFiles(directory: directory)
            let writer = WidgetSnapshotWriter(files: files)
            let entries = (1...48).map { id in
                AnimeEntry(name: "Title \(id)", type: .movie, posterPath: "/\(id).jpg", tmdbID: id)
            }
            let projection = ShelfWidgetProjection(entries: entries, categories: [])
            let (first, _) = projection.snapshot(
                filters: [.all], previous: nil, now: Date(timeIntervalSince1970: 0), preparesArtwork: true
            )
            let posters = first.imageFilenames
            let image = Data([0])
            #expect(posters.count == FromYourShelfSnapshot.poolLimit)
            _ = try publish(
                .init(shelf: first), using: writer,
                images: Dictionary(uniqueKeysWithValues: posters.map { ($0, image) }))

            let attempts = Mutex(0)
            let rollover = Date(timeIntervalSince1970: 48 * 3_600 + 3_599)
            let clock = Mutex(rollover)
            let publisher = WidgetPublisher(
                prepareArtwork: { _, needed in
                    #expect(
                        FromYourShelfSnapshot.read(from: files)?.pool(for: .all)?.picks == first.pool(for: .all)?.picks)
                    #expect(posters.allSatisfy { FileManager.default.fileExists(atPath: files.image($0).path) })
                    let attempt = attempts.withLock { count in
                        count += 1
                        return count
                    }
                    switch attempt {
                    case 1: return .init()  // Offline.
                    case 2:
                        return .init(
                            images: Dictionary(uniqueKeysWithValues: needed.keys.dropFirst().map { ($0, image) }))
                    default:
                        clock.withLock { $0 = rollover.addingTimeInterval(2) }
                        return .init(images: needed.mapValues { _ in image })
                    }
                }, reload: { _ in }, now: { clock.withLock { $0 } }
            )
            await publisher.updateInstallations(.init(kinds: [.fromYourShelf], shelfFilters: [.all]), files: files)
            let library = WidgetPublisher.LibraryPublication(
                revision: .init(store: ObjectIdentifier(entries[0]), number: 1),
                shelf: projection, preparesArtwork: true, onlyIfUnpublished: false
            )
            for _ in 0..<2 {
                await publisher.publish(.init(), sources: [], files: files, library: library)
                let kept = try #require(FromYourShelfSnapshot.read(from: files)?.pool(for: .all))
                #expect(kept.picks == first.pool(for: .all)?.picks)
                #expect(kept.pageStartID == first.pool(for: .all)?.pageStartID)
                #expect(kept.rolloverRetryStartedAt != nil)
                #expect(Set(try FileManager.default.contentsOfDirectory(atPath: files.images.path)) == posters)
            }
            await publisher.publish(.init(), sources: [], files: files, library: library)
            let next = try #require(FromYourShelfSnapshot.read(from: files))
            let firstIDs = try #require(first.pool(for: .all)).picks.map(\.id)
            let nextIDs = try #require(next.pool(for: .all)).picks.map(\.id)
            #expect(Set(nextIDs).isDisjoint(with: firstIDs))
            #expect(next.imageFilenames.count == FromYourShelfSnapshot.poolLimit)
            #expect(next.pool(for: .all)?.rolloverRetryStartedAt == nil)
            let publishedPool = try #require(next.pool(for: .all))
            let publicationDate = clock.withLock { $0 }
            #expect(publishedPool.firstHour == FromYourShelfSnapshot.rotationHour(at: publicationDate))
            #expect(publishedPool.pick(at: publicationDate)?.id == nextIDs.first)
            #expect(publishedPool.pick(at: publicationDate.addingTimeInterval(3_600))?.id == nextIDs.dropFirst().first)
            #expect(Set(try FileManager.default.contentsOfDirectory(atPath: files.images.path)) == next.imageFilenames)
        }

        @MainActor @Test(arguments: [true, false])
        func shelfRolloverAdvancesWithMissingArtwork(permanentFailure: Bool) async throws {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let files = WidgetSnapshotFiles(directory: directory)
            let writer = WidgetSnapshotWriter(files: files)
            let entries = (1...48).map { id in
                AnimeEntry(name: "Title \(id)", type: .movie, posterPath: "/\(id).jpg", tmdbID: id)
            }
            let projection = ShelfWidgetProjection(entries: entries, categories: [])
            let start = Date(timeIntervalSince1970: 0)
            let (first, _) = projection.snapshot(filters: [.all], previous: nil, now: start, preparesArtwork: true)
            let firstPool = try #require(first.pool(for: .all))
            let image = Data([0])
            _ = try publish(
                .init(shelf: first), using: writer,
                images: Dictionary(uniqueKeysWithValues: first.imageFilenames.map { ($0, image) }))

            let rollover = start.addingTimeInterval(48 * 3600)
            let clock = Mutex(rollover)
            let prepare: WidgetPublisher.ArtworkPreparation = { _, needed in
                guard let missing = needed.keys.min() else { return .init() }
                return .init(
                    images: needed.filter { $0.key != missing }.mapValues { _ in image },
                    permanentlyUnavailable: permanentFailure ? [missing] : []
                )
            }
            let installations = WidgetInstallations(kinds: [.fromYourShelf], shelfFilters: [.all])
            let library = WidgetPublisher.LibraryPublication(
                revision: .init(store: ObjectIdentifier(entries[0]), number: 1),
                shelf: projection, preparesArtwork: true, onlyIfUnpublished: false
            )
            let publisher = WidgetPublisher(prepareArtwork: prepare, reload: { _ in }, now: { clock.withLock { $0 } })
            await publisher.updateInstallations(installations, files: files)
            await publisher.publish(.init(), sources: [], files: files, library: library)

            if !permanentFailure {
                let kept = try #require(FromYourShelfSnapshot.read(from: files)?.pool(for: .all))
                #expect(kept.picks == firstPool.picks)
                #expect(kept.pageStartID == firstPool.pageStartID)
                #expect(kept.rolloverRetryStartedAt == rollover)
                #expect(
                    Set(try FileManager.default.contentsOfDirectory(atPath: files.images.path)) == first.imageFilenames)

                // A restarted publisher uses the deadline persisted on the illustrated page.
                clock.withLock { $0 = rollover.addingTimeInterval(6 * 3600) }
                let restarted = WidgetPublisher(
                    prepareArtwork: prepare, reload: { _ in }, now: { clock.withLock { $0 } }
                )
                await restarted.updateInstallations(installations, files: files)
                await restarted.publish(.init(), sources: [], files: files, library: library)
            }

            let next = try #require(FromYourShelfSnapshot.read(from: files))
            let nextPool = try #require(next.pool(for: .all))
            #expect(nextPool.pageStartID != firstPool.pageStartID)
            #expect(Set(nextPool.picks.map(\.id)).isDisjoint(with: firstPool.picks.map(\.id)))
            #expect(nextPool.rolloverRetryStartedAt == nil)
            #expect(next.imageFilenames.count == FromYourShelfSnapshot.poolLimit - 1)
            #expect(Set(try FileManager.default.contentsOfDirectory(atPath: files.images.path)) == next.imageFilenames)
        }

        @MainActor @Test func shelfUsesLocalReleaseYearAtMidnightOnJanuaryFirst() throws {
            let timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            let releaseDate = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))
            let entry = AnimeEntry(name: "January release", onAirDate: releaseDate, type: .movie, tmdbID: 1)
            let projection = ShelfWidgetProjection(entries: [entry], categories: [], releaseTimeZone: timeZone)

            let (snapshot, _) = projection.snapshot(
                filters: [.all], previous: nil, now: releaseDate, preparesArtwork: false
            )
            #expect(snapshot.pool(for: .all)?.picks.first?.releaseYear == 2026)
        }

        @MainActor @Test func newerContinueWatchingRevisionWinsAndLeavesShelfWritable() async throws {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let files = WidgetSnapshotFiles(directory: directory)
            let publisher = WidgetPublisher(prepareArtwork: { _, _ in .init() }, reload: { _ in })
            await publisher.updateInstallations(
                .init(kinds: [.continueWatching, .fromYourShelf], shelfFilters: [.all]), files: files
            )
            let entry = AnimeEntry(name: "Old title", type: .series, tmdbID: 42)
            let storeID = ObjectIdentifier(entry)
            let oldShelf = ShelfWidgetProjection(entries: [entry], categories: [])
            entry.name = "New title"
            let newShelf = ShelfWidgetProjection(entries: [entry], categories: [])
            func progress(_ watched: Int) -> ContinueWatchingSnapshot {
                .init(rows: [
                    .init(
                        id: entry.libraryIdentity.rawID, title: entry.name,
                        progress: .init(seasonNumber: 1, watched: watched, total: 12, unwatchedAirDays: nil)
                    )
                ])
            }

            // A newer Continue Watching publication arrives before an older full projection.
            await publisher.publish(
                .init(continueWatching: progress(1)), sources: [], files: files,
                library: .init(
                    revision: .init(store: storeID, number: 2), shelf: nil, preparesArtwork: false,
                    onlyIfUnpublished: false
                )
            )
            await publisher.publish(
                .init(continueWatching: progress(0)), sources: [], files: files,
                library: .init(
                    revision: .init(store: storeID, number: 1), shelf: oldShelf, preparesArtwork: false,
                    onlyIfUnpublished: false
                )
            )
            #expect(ContinueWatchingSnapshot.read(from: files)?.rows.first?.progress?.watched == 1)
            #expect(FromYourShelfSnapshot.read(from: files)?.pool(for: .all)?.picks.first?.title == "Old title")

            // The completion fallback still has to publish the shelf for revision 2.
            await publisher.publish(
                .init(continueWatching: progress(1)), sources: [], files: files,
                library: .init(
                    revision: .init(store: storeID, number: 2), shelf: newShelf, preparesArtwork: false,
                    onlyIfUnpublished: true
                )
            )
            #expect(ContinueWatchingSnapshot.read(from: files)?.rows.first?.progress?.watched == 1)
            #expect(FromYourShelfSnapshot.read(from: files)?.pool(for: .all)?.picks.first?.title == "New title")
        }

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

            let enabledRevision = store.widgetDataRevision
            defaults.set(false, forKey: .episodeProgressTrackingEnabled)
            store.reloadPersistedPreferences()
            #expect(store.widgetDataRevision == enabledRevision + 1)
            let (disabled, _) = LibraryWidgetPublisher.continueWatching(
                from: [series], tracksProgress: store.tracksEpisodeProgress
            )
            let disabledRow = try #require(disabled.rows.first)
            #expect(disabledRow.id == enabledRow.id)
            #expect(disabledRow.title == enabledRow.title)
            #expect(disabledRow.progress == nil)
            #expect(series.latestEpisodeProgressSummary?.watchedThroughEpisode == 4)
        }

        @MainActor @Test func publisherPreparesBackdropsForWatchingSpotlightAndEveryShelfPick() async throws {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let files = WidgetSnapshotFiles(directory: directory)
            let longSynopsis = String(repeating: "旅", count: 410)
            let entries = (1...2).map { id in
                let entry = AnimeEntry(
                    name: "Show \(id)", overview: "  Original\n synopsis  ",
                    overviewTranslations: ["ja-JP": "別の紹介", "zh-CN": id == 1 ? "  \(longSynopsis)  " : " \n "],
                    type: .series, posterPath: "/poster-\(id).jpg",
                    backdropPath: "/backdrop-\(id).jpg", tmdbID: id
                )
                entry.watchStatus = .watching
                return entry
            }
            let (watching, sources) = LibraryWidgetPublisher.continueWatching(from: entries, tracksProgress: false)
            let lead = try #require(watching.rows.first)
            let other = try #require(watching.rows.last)
            let backdrops = try entries.map { try #require($0.backdropImage) }
            let expected = Dictionary(
                uniqueKeysWithValues: zip(entries, backdrops).map { entry, source in
                    (entry.libraryIdentity.rawID, WidgetPosterSize.backdrop.filename(for: source.url))
                })
            #expect(lead.backdrop == expected[lead.id])
            #expect(other.thumbnail != nil)
            #expect(other.backdrop == nil)
            #expect(sources.filter { $0.variant == .backdrop }.count == 1)

            let publisher = WidgetPublisher(
                prepareArtwork: { sources, requested in
                    #expect(Set(sources.filter { $0.variant == .backdrop }) == Set(backdrops))
                    #expect(Set(requested.filter { $0.value == .backdrop }.keys) == Set(expected.values))
                    return .init(images: requested.mapValues { _ in Data([1]) })
                },
                reload: { _ in }
            )
            await publisher.updateInstallations(
                .init(kinds: [.continueWatching, .fromYourShelf], shelfFilters: [.all]), files: files
            )
            await publisher.publish(
                .init(continueWatching: watching), sources: sources, files: files,
                library: .init(
                    revision: .init(store: ObjectIdentifier(entries[0]), number: 1),
                    shelf: ShelfWidgetProjection(entries: entries, categories: [], appLocalization: "zh-Hans"),
                    preparesArtwork: true, onlyIfUnpublished: false
                )
            )
            let published = WidgetSnapshots(reading: files)
            #expect(published.continueWatching?.rows.first?.backdrop == expected[lead.id])
            let picks = try #require(published.shelf?.pool(for: .all)?.picks)
            #expect(picks.count == expected.count)
            for pick in picks {
                #expect(pick.backdrop == expected[pick.id])
            }
            #expect(
                picks.first { $0.id == entries[0].libraryIdentity.rawID }?.synopsis
                    == String(longSynopsis.prefix(399)) + "…")
            #expect(picks.first { $0.id == entries[1].libraryIdentity.rawID }?.synopsis == "Original synopsis")
            #expect(expected.values.allSatisfy { FileManager.default.fileExists(atPath: files.image($0).path) })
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

        // A custom interval counts from the page's first hour, so the page still opens on its first pick.
        let paged = FromYourShelfSnapshot.Pool(filter: .all, picks: [first, second], firstHour: 5)
        let pageStart = Date(timeIntervalSince1970: 5 * 3_600)
        let sixHours: TimeInterval = 21_600
        #expect(paged.pick(at: pageStart, every: sixHours) == first)
        #expect(paged.pick(at: pageStart.addingTimeInterval(sixHours - 1), every: sixHours) == first)
        #expect(paged.pick(at: pageStart.addingTimeInterval(sixHours), every: sixHours) == second)
        #expect(paged.rotationDate(at: 1, every: sixHours) == pageStart.addingTimeInterval(sixHours))
    }

    @Test func threePicksRotateWholeGroupsFromThePageStartAndWrapWithoutSkippingTitles() {
        let picks = ["a", "b", "c", "d", "e"].map { pick($0) }
        let pool = FromYourShelfSnapshot.Pool(filter: .all, picks: picks, firstHour: 5)
        let start = Date(timeIntervalSince1970: 5 * 3_600)
        let interval: TimeInterval = 1_800
        func ids(after seconds: TimeInterval) -> [String]? {
            pool.threePicks(at: start.addingTimeInterval(seconds), every: interval)?.map(\.id)
        }

        #expect(ids(after: -1) == ["c", "d", "e"])
        #expect(ids(after: 0) == ["a", "b", "c"])
        #expect(ids(after: interval - 1) == ["a", "b", "c"])
        #expect(ids(after: interval) == ["d", "e", "a"])
        #expect(ids(after: 2 * interval) == ["b", "c", "d"])
    }

    @Test func threePicksRotateTheLeadOnShortShelvesAndLeaveSinglePicksToTheOriginalLayout() {
        let a = pick("a")
        let b = pick("b")
        let c = pick("c")
        let next = Date(timeIntervalSince1970: 3_600)
        func group(_ picks: [FromYourShelfSnapshot.Pick]) -> [FromYourShelfSnapshot.Pick]? {
            let pool = FromYourShelfSnapshot.Pool(filter: .all, picks: picks)
            return pool.threePicks(at: next, every: 3_600)
        }

        #expect(group([]) == nil)
        #expect(group([a]) == nil)
        #expect(group([a, b]) == [b, a])
        #expect(group([a, b, c]) == [b, c, a])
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
