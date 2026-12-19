//
//  LibraryWidgetTests.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

import CoreGraphics
import CryptoKit
import DataProvider
import Foundation
import ImageIO
import Kingfisher
import SwiftData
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
            shelf: .init(categories: [], picks: [shelfPick])
        )
        let images = ["poster.jpg": Data([1]), "backdrop.jpg": Data([2])]

        let plan = try writer.plan(snapshots, availableArtwork: Set(images.keys))
        #expect(plan.artworkToPrepare == ["poster.jpg": .poster, "backdrop.jpg": .backdrop])
        try writer.write(plan, images: images)
        #expect(UpNextWidgetSnapshot.read(from: files)?.rows == [row])
        #expect(ContinueWatchingSnapshot.read(from: files)?.rows == [watching])
        shelfPick.poster = nil
        #expect(FromYourShelfSnapshot.read(from: files)?.picks == [shelfPick])

        try FileManager.default.removeItem(at: files.image("backdrop.jpg"))
        try writer.write(writer.plan(snapshots))
        let fallback = WidgetSnapshots(reading: files)
        #expect(fallback.imageFilenames == ["poster.jpg"])
        #expect(fallback.upNext?.rows.first?.backdrop == nil)
        #expect(fallback.continueWatching?.rows.first?.backdrop == nil)
        #expect(fallback.shelf?.picks.first?.backdrop == nil)
        #expect(fallback.shelf?.picks.first?.poster == "poster.jpg")
        #expect(fallback.shelf?.picks.first?.synopsis == shelfPick.synopsis)
    }

    @Test func shelfStorageIsIndependentOfOtherWidgetsAndSharedArtSurvivesRemoval() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = WidgetSnapshotFiles(directory: directory)
        let writer = WidgetSnapshotWriter(files: files, imageBudget: 6, imageCharge: { _ in 6 })
        var first = pick("one", poster: "unused.jpg")
        first.backdrop = "scene.jpg"
        let updates = WidgetSnapshots(
            continueWatching: .init(rows: [.init(id: "two", title: "Two", poster: "shared.jpg")]),
            shelf: .init(categories: [], picks: [first, pick("two", poster: "shared.jpg")])
        )
        let plan = try writer.plan(updates, availableArtwork: updates.imageFilenames)
        #expect(plan.artworkToPrepare == ["scene.jpg": .backdrop, "shared.jpg": .poster])
        try writer.write(plan, images: plan.artworkToPrepare.mapValues { _ in Data(repeating: 1, count: 6) })
        #expect(try writer.plan(updates, availableArtwork: updates.imageFilenames).artworkToPrepare.isEmpty)
        try writer.removeArtwork(except: [.threePicks, .continueWatching])
        #expect(FromYourShelfSnapshot.read(from: files)?.imageFilenames == ["shared.jpg", "scene.jpg"])
        try writer.removeArtwork(except: [.continueWatching])
        let retained = try #require(FromYourShelfSnapshot.read(from: files))
        #expect(retained.picks.map(\.id) == ["one", "two"])
        #expect(retained.imageFilenames.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: files.images.path) == ["shared.jpg"])
    }

    @MainActor @Test func libraryMetadataPrecedesInstallationAndArtworkRetriesUseCommittedData() async throws {
        let name = UUID().uuidString
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = try #require(UserDefaults(suiteName: name))
        defer {
            defaults.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: directory)
        }
        let provider = DataProvider(url: directory.appendingPathComponent("library.store"))
        let entry = AnimeEntry(name: "Saved", type: .series, posterPath: "/one.jpg", tmdbID: 1)
        entry.watchStatus = .watching
        entry.overview = "Synopsis"
        let context = provider.sharedModelContainer.mainContext
        context.autosaveEnabled = false
        context.insert(entry)
        try context.save()
        let store = LibraryStore(
            dataProvider: provider, dirtyQueueStore: .init(url: directory.appendingPathComponent("queue.json")),
            preferences: LibraryPreferences(defaults: defaults), hasTMDbAPIKey: { false }, allowsCloudSync: false
        )
        entry.name = "Unsaved"
        let files = WidgetSnapshotFiles(directory: directory.appendingPathComponent("Widgets"))
        let requests = Mutex(0)
        let publisher = WidgetPublisher(
            prepareArtwork: { _, needed in
                let pass = requests.withLock { count in
                    count += 1
                    return count
                }
                return pass == 1 ? [:] : needed.mapValues { _ in Data([1]) }
            }, reload: { _ in })
        var installed = WidgetInstallations(kinds: [])
        let widgets = LibraryWidgetPublisher(
            publisher: publisher, snapshotFiles: { files }, currentInstallations: { installed })
        defer { widgets.setActivity(.unavailable, library: store) }
        widgets.setActivity(.active, library: store)
        try await waitForSyncTestCondition("initial metadata") {
            FromYourShelfSnapshot.read(from: files) != nil
        }
        let initial = try #require(FromYourShelfSnapshot.read(from: files))
        #expect(initial.picks.first?.title == "Saved")
        #expect(initial.picks.first?.synopsis == nil)
        #expect(initial.imageFilenames.isEmpty)
        #expect(ContinueWatchingSnapshot.read(from: files)?.rows.first?.title == "Saved")
        #expect(requests.withLock { $0 } == 0)
        #expect(context.hasChanges)

        installed = .init(kinds: [.threePicks], shelfFilters: [.all])
        widgets.setActivity(.active, library: store)
        try await waitForSyncTestCondition("first artwork attempt") { requests.withLock { $0 } == 1 }
        widgets.setActivity(.active, library: store)
        try await waitForSyncTestCondition("retry artwork without a library edit") {
            FromYourShelfSnapshot.read(from: files)?.imageFilenames.count == 1
        }
        let full = try #require(FromYourShelfSnapshot.read(from: files))
        #expect(full.picks.first?.synopsis == "Synopsis")
        #expect(full.rotationStart == initial.rotationStart)
        #expect(ContinueWatchingSnapshot.read(from: files)?.imageFilenames.isEmpty == true)
        #expect(requests.withLock { $0 } == 2)
        try context.save()
        widgets.libraryDidChange(store)
        try await waitForSyncTestCondition("new revision visible to the reader") {
            FromYourShelfSnapshot.read(from: files)?.picks.first?.title == "Unsaved"
        }
        #expect(requests.withLock { $0 } == 2)
    }

    @Test func previewDownsamplesCachedDetailWithoutLoadingItIntoMemoryCache() async throws {
        let cache = ImageCache(name: "WidgetTests-\(UUID())")
        defer { cache.clearDiskCache() }
        let manager = KingfisherManager(downloader: .default, cache: cache)
        let detail = try #require(TMDbImage(path: "/scene.jpg", variant: .detailBackdrop))
        let preview = try #require(TMDbImage(path: "/scene.jpg", variant: .backdrop))
        let context = try #require(
            CGContext(
                data: nil, width: 3840, height: 2160, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        try #require(CGImageDestinationFinalize(destination))
        try await cache.storeToDisk(
            data as Data, forKey: detail.url.cacheKey, processorIdentifier: detail.processor.identifier)
        let result = try await preview.loadPreview(
            options: WidgetPublisher.imageOptions(for: preview) + [.onlyFromCache], manager: manager)
        #expect(result.pixelSize == CGSize(width: 1200, height: 675))
        #expect(cache.memoryStorageCacheCost == 0)
    }

    @Test func shelfReadsFromDiskWithoutDisplacingAppImages() async throws {
        let cache = ImageCache(name: "WidgetTests-\(UUID())")
        defer { cache.clearDiskCache() }
        let manager = KingfisherManager(downloader: .default, cache: cache)
        let source = try #require(TMDbImage(path: "/widget.jpg", variant: .backdrop))
        try await cache.storeToDisk(
            TestImageData.jpeg, forKey: source.url.cacheKey,
            processorIdentifier: source.processor.identifier, expiration: .days(1))

        let options = WidgetPublisher.imageOptions(for: source) + [.onlyFromCache]
        let cold = try await manager.retrieveImage(with: source.url, options: options)
        #expect(cold.cacheType == .disk)
        #expect(cache.memoryStorageCacheCost == 0)

        // An ordinary app read promotes the same file. The widget can still reuse that hit.
        _ = try await manager.retrieveImage(
            with: source.url, options: [.processor(source.processor), .onlyFromCache])
        let warm = try await manager.retrieveImage(with: source.url, options: options)
        #expect(warm.cacheType == .memory)
        #expect(cache.memoryStorageCacheCost > 0)
    }

    @MainActor @Test func threePicksAloneExportsAllMatchingArtAndReusesItAcrossLaunches() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = WidgetSnapshotFiles(directory: directory)
        let entries = (1...72).map { id in
            AnimeEntry(name: "Title \(id)", type: id == 72 ? .series : .movie, posterPath: "/\(id).jpg", tmdbID: id)
        }
        let movies = ShelfWidgetFilter(categoryID: nil, status: .all, entryType: .movies)
        let requests = Mutex<[String]>([])
        let reloads = Mutex<[WidgetSnapshotKind]>([])
        let publisher = WidgetPublisher(
            prepareArtwork: { _, needed in
                requests.withLock { $0.append(contentsOf: needed.keys) }
                return needed.mapValues { _ in Data([1]) }
            },
            reload: { kind in reloads.withLock { $0.append(kind) } }
        )
        let store = ObjectIdentifier(entries[0])
        func publish(_ revision: Int, art: Bool) async {
            await publisher.publish(
                .init(), sources: [], files: files,
                library: .init(
                    revision: .init(store: store, number: revision),
                    shelf: ShelfWidgetProjection(entries: entries, categories: []),
                    preparesArtwork: art, onlyIfUnpublished: false
                ))
        }
        await publisher.updateInstallations(.init(kinds: [.threePicks], shelfFilters: [movies]), files: files)
        await publish(1, art: true)
        let first = try #require(FromYourShelfSnapshot.read(from: files))
        #expect(first.picks.count == 72)
        #expect(first.picks(for: movies).compactMap(\.poster).count == 71)
        #expect(first.picks.first { !$0.isMovie }?.poster == nil)
        #expect(reloads.withLock { Set($0) } == [.threePicks])
        entries[0].name = "Updated"
        await publish(2, art: false)
        let updated = try #require(FromYourShelfSnapshot.read(from: files))
        #expect(updated.picks.contains { $0.title == "Updated" })
        #expect(updated.imageFilenames == first.imageFilenames)
        await publish(2, art: true)
        #expect(requests.withLock { $0.count } == 71)
        #expect(FromYourShelfSnapshot.read(from: files)?.rotationStart == first.rotationStart)

        let series = ShelfWidgetFilter(categoryID: nil, status: .all, entryType: .series)
        reloads.withLock { $0.removeAll() }
        await publisher.updateInstallations(
            .init(kinds: [.threePicks, .fromYourShelf], shelfFilters: [series]), files: files
        )
        #expect(reloads.withLock { $0 } == [.fromYourShelf])
        await publish(2, art: true)
        let last = try #require(FromYourShelfSnapshot.read(from: files))
        #expect(last.picks(for: series).compactMap(\.poster).count == 1)
        #expect(last.imageFilenames.isDisjoint(with: first.imageFilenames))
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: files.images.path)) == last.imageFilenames)
        #expect(reloads.withLock { Set($0.suffix(2)) } == [.threePicks, .fromYourShelf])
    }

    @MainActor @Test func offlineUpgradeKeepsWidgetArtworkUntilEachReplacementIsReady() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = WidgetSnapshotFiles(directory: directory)
        let entry = AnimeEntry(
            name: "Film", type: .movie, posterPath: "/poster.jpg", backdropPath: "/scene.jpg", tmdbID: 1)
        entry.watchStatus = .watching
        let (watching, sources) = LibraryWidgetPublisher.continueWatching(from: [entry], tracksProgress: false)
        let shelf = ShelfWidgetProjection(entries: [entry], categories: [])
        let row = try #require(watching.rows.first)
        let newPoster = try #require(row.poster)
        let newBackdrop = try #require(row.backdrop)
        func oldName(_ url: URL, _ size: WidgetPosterSize) -> String {
            let key = Data("\(url.absoluteString)\n\(size.rawValue)\nfocus-v3".utf8)
            return SHA256.hash(data: key).map { String(format: "%02x", $0) }.joined() + ".jpg"
        }
        let poster = oldName(try #require(entry.posterImage(.posterThumbnail)).url, .poster)
        let backdrop = oldName(try #require(entry.backdropImage).url, .backdrop)
        let oldImages = [poster: TestImageData.jpeg, backdrop: TestImageData.jpeg]
        var oldRow = row
        oldRow.poster = poster
        oldRow.backdrop = backdrop
        let writer = WidgetSnapshotWriter(files: files)
        let old = WidgetSnapshots(continueWatching: .init(rows: [oldRow]))
        try writer.write(writer.plan(old, availableArtwork: Set(oldImages.keys)), images: oldImages)

        let online = Mutex<Set<WidgetPosterSize>>([])
        let publisher = WidgetPublisher(
            prepareArtwork: { _, needed in
                needed.filter { _, size in online.withLock { $0.contains(size) } }.mapValues { _ in TestImageData.jpeg }
            }, reload: { _ in })
        await publisher.updateInstallations(
            .init(kinds: [.continueWatching, .threePicks], shelfFilters: [.all]), files: files)
        func publish(_ preparesArtwork: Bool) async {
            await publisher.publish(
                .init(continueWatching: watching), sources: sources, files: files,
                library: .init(
                    revision: .init(store: ObjectIdentifier(entry), number: 1), shelf: shelf,
                    preparesArtwork: preparesArtwork, onlyIfUnpublished: false))
        }
        for preparesArtwork in [false, true] {
            await publish(preparesArtwork)
            #expect(ContinueWatchingSnapshot.read(from: files)?.imageFilenames == [poster, backdrop])
            #expect(FromYourShelfSnapshot.read(from: files)?.imageFilenames == [backdrop])
            for (name, data) in oldImages { #expect(try Data(contentsOf: files.image(name)) == data) }
        }
        online.withLock { $0 = [.poster] }
        await publish(true)
        #expect(ContinueWatchingSnapshot.read(from: files)?.imageFilenames == [newPoster, backdrop])
        #expect(FromYourShelfSnapshot.read(from: files)?.imageFilenames == [backdrop])
        online.withLock { $0 = [.backdrop] }
        await publish(true)
        #expect(ContinueWatchingSnapshot.read(from: files)?.imageFilenames == [newPoster, newBackdrop])
        #expect(FromYourShelfSnapshot.read(from: files)?.imageFilenames == [newBackdrop])
        #expect(try Set(FileManager.default.contentsOfDirectory(atPath: files.images.path)) == [newPoster, newBackdrop])
    }

    @MainActor @Test func failedBackdropFallsBackToPosterWithoutDroppingOtherTitles() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = WidgetSnapshotFiles(directory: directory)
        let film = AnimeEntry(
            name: "Film", type: .movie, posterPath: "/poster.jpg", backdropPath: "/missing.jpg", tmdbID: 1)
        let other = AnimeEntry(name: "Other", type: .movie, tmdbID: 2)
        let publisher = WidgetPublisher(
            prepareArtwork: { _, needed in
                needed.filter { $0.value == .poster }.mapValues { _ in Data([1]) }
            }, reload: { _ in })
        await publisher.updateInstallations(.init(kinds: [.fromYourShelf], shelfFilters: [.all]), files: files)
        await publisher.publish(
            .init(), sources: [], files: files,
            library: .init(
                revision: .init(store: ObjectIdentifier(film), number: 1),
                shelf: ShelfWidgetProjection(entries: [film, other], categories: []),
                preparesArtwork: true, onlyIfUnpublished: false
            ))
        let picks = try #require(FromYourShelfSnapshot.read(from: files)?.picks)
        #expect(picks.map(\.title) == ["Film", "Other"])
        #expect(picks.first?.backdrop == nil)
        #expect(picks.first?.poster != nil)
    }

    @MainActor @Test func onlyFavoritesAndFiveStarEntriesPublishWatchMemories() {
        let entries = (1...3).map { AnimeEntry(name: "\($0)", type: .movie, tmdbID: $0) }
        let day = Date(timeIntervalSince1970: 1_700_000_000)
        for entry in entries {
            entry.dateStarted = day
            entry.dateFinished = day
        }
        entries[0].favorite = true
        entries[1].setEntryScore(EntryScore(halves: 10))
        entries[2].setEntryScore(EntryScore(halves: 9))
        let (snapshot, _) = ShelfWidgetProjection(entries: entries, categories: []).snapshot(
            filters: [.all], rotationStart: day
        )
        #expect(snapshot.picks.compactMap(\.dateStarted) == [day, day])
        #expect(snapshot.picks.filter { $0.dateFinished != nil }.map(\.title) == ["1", "2"])
    }

    @MainActor @Test func shelfUsesLocalReleaseYearAtMidnightOnJanuaryFirst() throws {
        let timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let releaseDate = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))
        let entry = AnimeEntry(name: "January release", onAirDate: releaseDate, type: .movie, tmdbID: 1)
        let projection = ShelfWidgetProjection(entries: [entry], categories: [], releaseTimeZone: timeZone)

        let (snapshot, _) = projection.snapshot(
            filters: [.all], rotationStart: releaseDate
        )
        #expect(snapshot.picks.first?.releaseYear == 2026)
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
        #expect(FromYourShelfSnapshot.read(from: files)?.picks.first?.title == "Old title")

        // The completion fallback still has to publish the shelf for revision 2.
        await publisher.publish(
            .init(continueWatching: progress(1)), sources: [], files: files,
            library: .init(
                revision: .init(store: storeID, number: 2), shelf: newShelf, preparesArtwork: false,
                onlyIfUnpublished: true
            )
        )
        #expect(ContinueWatchingSnapshot.read(from: files)?.rows.first?.progress?.watched == 1)
        #expect(FromYourShelfSnapshot.read(from: files)?.picks.first?.title == "New title")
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

        #expect(store.tracksEpisodeProgress)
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
                return requested.mapValues { _ in Data([1]) }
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
        let picks = try #require(published.shelf?.picks)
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

    @Test func shelfFiltersIntersectWithoutWideningTheSelection() {
        var movie = pick("movie", categories: ["blue"], favorite: true)
        movie.isMovie = true
        let snapshot = FromYourShelfSnapshot(
            categories: [.init(id: "blue", name: "Blue")],
            picks: [
                movie, pick("series", categories: ["blue"], favorite: true), pick("red", favorite: true),
                pick("notFavorite", categories: ["blue"])
            ])
        let filter = ShelfWidgetFilter(categoryID: "blue", status: .watching, entryType: .series, favoritesOnly: true)
        #expect(snapshot.picks(for: filter).map(\.id) == ["series"])
        #expect(snapshot.picks(for: .init(categoryID: nil, status: .all, entryType: .movies)) == [movie])
        #expect(snapshot.picks(for: .init(categoryID: "blue", status: .watched)).isEmpty)
        #expect(snapshot.picks(for: .init(categoryID: "deleted", status: .all)).isEmpty)
    }

    @Test(arguments: [300, 900, 1800, 3600, 10800, 21600, 43200, 86400], [2, 48])
    func shelfCoversEveryTitleAtEveryRateAcrossTimelineReloads(seconds: Int, count: Int) throws {
        let picks = (1...count).map { pick(String($0)) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let start = try #require(calendar.date(from: .init(year: 2026, month: 3, day: 1, hour: 7)))
        func makeRotation() -> ShelfRotation {
            ShelfRotation(
                picks: picks, interval: Double(seconds), threePicks: false, showMemories: false, calendar: calendar,
                start: start)
        }
        var rotation = makeRotation()
        var date = start
        var ids: [String] = []
        for _ in 0..<(2 * count) {
            let result = rotation.selection(at: date)
            var reloaded = makeRotation()
            #expect(reloaded.selection(at: date).picks == result.picks)
            ids.append(try #require(result.picks.first).id)
            let next = rotation.nextDate(after: date)
            if seconds < 86400 {
                #expect(next.timeIntervalSince(date) == Double(seconds))
            } else {
                #expect(next == calendar.dateInterval(of: .day, for: date)?.end)
            }
            #expect(rotation.selection(at: next.addingTimeInterval(-1)).picks == result.picks)
            date = next
        }
        #expect(Set(ids.prefix(count)).count == count)
        #expect(Set(ids.suffix(count)).count == count)
        #expect(ids[count - 1] != ids[count])
        if count > 2 { #expect(Array(ids.prefix(count)) != Array(ids.suffix(count))) }
    }

    @Test(arguments: [0, 1, 2, 3, 4, 5, 6, 7, 71])
    func threePicksNeverDuplicatesAStripOrSkipsAPartialPass(count: Int) {
        let picks = (0..<count).map { pick(String($0)) }
        var rotation = ShelfRotation(picks: picks, interval: 300, threePicks: true, showMemories: true)
        var ids: [String] = []
        for slot in 0..<max(count * 2, 2) {
            let date = Date(timeIntervalSince1970: Double(slot * 300))
            let group = rotation.selection(at: date).picks.map(\.id)
            #expect(group.count == min(count, 3))
            #expect(Set(group).count == group.count)
            ids.append(contentsOf: group)
        }
        if count > 0 {
            for i in stride(from: 0, to: ids.count, by: count) {
                #expect(Set(ids[i..<(i + count)]).count == count)
            }
        }
        if count == 2 || count == 3 { #expect(ids.first != ids[count]) }
    }

    @Test func memoriesRespectLocalAnniversariesPreferFinishesAndReturnToRotation() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        func date(_ year: Int, _ hour: Int, day: Int = 12) throws -> Date {
            try #require(calendar.date(from: .init(year: year, month: 12, day: day, hour: hour)))
        }
        var started = pick("started", favorite: true)
        var finished = pick("finished", favorite: true)
        started.dateStarted = try date(2025, 1)
        finished.dateFinished = try date(2023, 23)
        func make(_ picks: [FromYourShelfSnapshot.Pick], enabled: Bool = true, three: Bool = false) -> ShelfRotation {
            ShelfRotation(picks: picks, interval: 86400, threePicks: three, showMemories: enabled, calendar: calendar)
        }
        var rotation = make([started, finished])
        let morning = try date(2026, 9)
        #expect(try rotation.nextDate(after: date(2026, 8)) == morning)
        #expect(rotation.selection(at: morning).memory == .finished(years: 3))
        #expect(rotation.selection(at: morning).picks == [finished])
        #expect(try rotation.nextDate(after: morning) == date(2026, 10))
        #expect(try rotation.selection(at: date(2026, 10)).memory == nil)
        #expect(try rotation.selection(at: date(2026, 18, day: 13)).memory == nil)
        var alone = make([started])
        #expect(alone.selection(at: morning).memory == .started(years: 1))
        #expect(try alone.selection(at: date(2025, 9)).memory == nil)
        var disabled = make([started], enabled: false)
        var strips = make([started, finished], three: true)
        #expect(disabled.selection(at: morning).memory == nil)
        #expect(strips.selection(at: morning).memory == nil)
    }

    @Test func libraryURLsRoundTrip() {
        for route in [WidgetRoute.library, .entry("series:30 & 日本語")] {
            #expect(WidgetRoute(url: route.url) == route)
        }
        #expect(WidgetRoute(url: URL(string: "anishelf://library?entry=")!) == nil)
        #expect(WidgetRoute(url: URL(string: "anishelf://library?unknown=1")!) == nil)
    }

    private func pick(
        _ id: String, categories: [String] = [], favorite: Bool = false, poster: String? = nil
    ) -> FromYourShelfSnapshot.Pick {
        .init(id: id, title: id, status: .watching, favorite: favorite, categoryIDs: categories, poster: poster)
    }
}
