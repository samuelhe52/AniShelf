//
//  ScreenSaverPublisherTests.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/11/20.
//

#if os(macOS) && DEBUG
    import SubjectFrame
    import CryptoKit
    import DataProvider
    import Foundation
    import ImageIO
    import ScreenSaverKit
    import Testing
    import UniformTypeIdentifiers

    @testable import MyAnimeList

    @MainActor
    @Suite(.serialized)
    struct ScreenSaverPublisherTests {
        @Test
        func scopeNeverWidensAndUsesTheVisiblePreferredRow() throws {
            let fixture = try Fixture()
            defer { fixture.cleanup() }
            let older = AnimeEntry(name: "Old", type: .movie, tmdbID: 1, dateSaved: .distantPast)
            older.favorite = true
            let newer = AnimeEntry(name: "Preferred", type: .movie, tmdbID: 1, dateSaved: .now)
            newer.watchStatus = .watched
            let hidden = AnimeEntry(name: "Hidden parent", type: .series, tmdbID: 2)
            hidden.setDisplayState(false)
            hidden.favorite = true
            hidden.watchStatus = .watched
            let untracked = AnimeEntry(name: "Unwatched", type: .movie, tmdbID: 3)
            try fixture.insert(older, newer, hidden, untracked)

            var settings = ScreenSaverSettings()
            settings.isEnabled = true
            #expect(fixture.draft(settings).entries.isEmpty)
            settings.scope = .watched
            #expect(fixture.draft(settings).entries.map(\.title) == ["Preferred"])
            settings.scope = .all
            #expect(fixture.draft(settings).entries.map(\.id) == ["movie:1", "movie:3"])
            newer.favorite = true
            try fixture.save()
            settings.scope = .favorites
            #expect(fixture.draft(settings).entries.map(\.id) == ["movie:1"])

            // A category scope keeps its members; a deleted or unknown category shows nothing.
            let shelf = LibraryCategory(name: "Shelf")
            fixture.store.categories = [shelf]
            untracked.categoryIDs = [shelf.id]
            try fixture.save()
            settings.scope = .category(shelf.id)
            #expect(fixture.draft(settings).entries.map(\.id) == ["movie:3"])
            #expect(ScreenSaverSettings.Scope(rawValue: settings.scope.rawValue) == settings.scope)
            fixture.store.categories = []
            #expect(fixture.draft(settings).entries.isEmpty)
        }

        @Test
        func entryTypeFiltersWithinScopeAndPersists() throws {
            let fixture = try Fixture()
            defer { fixture.cleanup() }
            let movie = AnimeEntry(name: "Movie", type: .movie, tmdbID: 1)
            let season = AnimeEntry(name: "Season", type: .season(seasonNumber: 1, parentSeriesID: 2), tmdbID: 3)
            let otherMovie = AnimeEntry(name: "Other", type: .movie, tmdbID: 4)
            movie.favorite = true
            season.favorite = true
            try fixture.insert(movie, season, otherMovie)

            var settings = ScreenSaverSettings(defaults: fixture.defaults)
            settings.isEnabled = true
            #expect(settings.entryType == .all)
            #expect(Set(fixture.draft(settings).entries.map(\.id)) == ["movie:1", "season:2:1:3"])
            settings.entryType = .movies
            #expect(fixture.draft(settings).entries.map(\.id) == ["movie:1"])
            settings.entryType = .series
            #expect(fixture.draft(settings).entries.map(\.id) == ["season:2:1:3"])
            settings.save(to: fixture.defaults)
            #expect(ScreenSaverSettings(defaults: fixture.defaults).entryType == .series)
            settings.scope = .all
            settings.entryType = .movies
            #expect(Set(fixture.draft(settings).entries.map(\.id)) == ["movie:1", "movie:4"])
        }

        @Test
        func settingsKeepLegacyDetailsAndSaveSelectionsIndependently() throws {
            let fixture = try Fixture()
            defer { fixture.cleanup() }
            let fresh = ScreenSaverSettings(defaults: fixture.defaults)
            for layout in [
                ScreenSaverManifest.Layout.backdrop, .editorialCover, .posterFocus, .coverFusion,
                .coverWall, .deckFan, .deckPile
            ] {
                #expect(fresh.details(for: layout).contains(.tagline))
            }
            #expect(!fresh.details(for: .timeline).contains(.tagline))

            fixture.defaults.set(["userScore", "year"], forKey: "screenSaverPosterFocusDetails")
            fixture.defaults.set([String](), forKey: "screenSaverBackdropDetails")

            var settings = ScreenSaverSettings(defaults: fixture.defaults)
            #expect(settings.details(for: .coverWall) == [.year, .userScore])
            #expect(settings.details(for: .backdrop).isEmpty)
            for layout in ScreenSaverManifest.Layout.allCases {
                #expect(!settings.details(for: layout).contains(.season))
            }
            settings.setDetail(.season, true, for: .deckFan)
            settings.setDetail(.tagline, false, for: .deckFan)
            settings.setDetail(.tagline, true, for: .timeline)
            settings.setDetail(.year, false, for: .coverWall)
            settings.setDetail(.tagline, true, for: .coverWall)
            settings.setDetail(.genres, false, for: .deckFan)
            settings.setDetail(.overview, true, for: .timeline)
            settings.layout = .timeline
            settings.flipDelay = 20
            settings.driftRate = 8
            settings.deckDepth = 9
            settings.pileDepth = 8
            settings.timelineHold = 4
            settings.timelineDateSource = .watchDates
            settings.timelineDatePrecision = .year
            settings.posterOverviewLines = ScreenSaverManifest.Settings.unlimitedPosterOverviewLines
            settings.save(to: fixture.defaults)

            let restored = ScreenSaverSettings(defaults: fixture.defaults)
            #expect(restored == settings)
            #expect(restored.details(for: .coverWall) == [.userScore, .tagline])
            #expect(restored.details(for: .posterFocus) == [.userScore, .tagline])
            #expect(restored.details(for: .backdrop).isEmpty)
            let fanDetails = restored.details(for: .deckFan)
            #expect(fanDetails.contains(.year))
            #expect(!fanDetails.contains(.genres) && !fanDetails.contains(.tagline))
            #expect(restored.details(for: .deckPile) == [.year, .genres, .tagline])
            #expect(restored.manifestSettings.details == [.genres, .userScore, .tagline])
            #expect(
                restored.manifestSettings.posterOverviewLines
                    == ScreenSaverManifest.Settings.unlimitedPosterOverviewLines)
        }

        @Test
        func settingsDiscardSavedDurationsOutsideThePresets() throws {
            let fixture = try Fixture()
            defer { fixture.cleanup() }
            fixture.defaults.set(9, forKey: ScreenSaverSettings.intervalKey)
            fixture.defaults.set(17, forKey: ScreenSaverSettings.flipDelayKey)
            fixture.defaults.set(7, forKey: ScreenSaverSettings.timelineHoldKey)

            let settings = ScreenSaverSettings(defaults: fixture.defaults)
            #expect(settings.interval == 12)
            #expect(settings.flipDelay == 3)
            #expect(settings.timelineHold == 8)
        }

        @Test
        func seasonUsesParentTitleSelectedPosterAndInfoLanguage() throws {
            let fixture = try Fixture()
            defer { fixture.cleanup() }
            let parent = AnimeEntry(
                name: "Library series", overview: "Library overview", type: .series, tmdbID: 11,
                detail: .init(
                    language: Language.japanese.rawValue, title: "Library series", subtitle: " \n旅の始まり。 ",
                    status: "Returning Series", genreIDs: [16, 18, 28, 35])
            )
            parent.setDisplayState(false)
            let season = AnimeEntry(
                name: "TMDb season name", onAirDate: Date(timeIntervalSince1970: 1_685_577_600),
                type: .season(seasonNumber: 2, parentSeriesID: 11), posterPath: "/original.jpg",
                backdropPath: "/scene.jpg", customPosterPath: "/chosen.jpg", tmdbID: 12,
                detail: .init(
                    language: Language.japanese.rawValue, title: "Library series", subtitle: "第2期",
                    overview: "第2期のあらすじ。", logoImagePath: "/logo.svg", genreIDs: [16, 18, 28, 35])
            )
            season.usingCustomPoster = true
            season.dateStarted = Date(timeIntervalSince1970: 1_685_836_800)
            season.dateFinished = Date(timeIntervalSince1970: 1_686_700_800)
            season.setEntryScore(EntryScore(halves: 9))
            season.parentSeriesEntry = parent
            try fixture.insert(parent, season)

            var settings = ScreenSaverSettings()
            settings.isEnabled = true
            settings.scope = .all
            settings.layout = .backdrop
            fixture.defaults.set(false, forKey: .useCurrentLocaleForAnimeInfoLanguage)
            fixture.defaults.set(Language.japanese.rawValue, forKey: .preferredAnimeInfoLanguage)
            let japanese = try #require(fixture.draft(settings).entries.only)
            #expect(japanese.id == "season:11:2:12")
            #expect(japanese.title == "Library series")
            #expect(japanese.season == "シーズン2")
            #expect(japanese.year?.contains("2023") == true)
            let manifestEntry = japanese.manifestEntry(
                poster: "images/poster.jpg", posterPixelSize: .init(width: 20, height: 30))
            #expect(manifestEntry.airDate == Date(timeIntervalSince1970: 1_685_577_600))
            #expect(manifestEntry.watchStartDate == season.dateStarted)
            #expect(manifestEntry.watchEndDate == season.dateFinished)
            #expect(manifestEntry.dateLocaleIdentifier == Language.japanese.rawValueWithRegion)
            #expect(manifestEntry.tagline == "旅の始まり。")
            #expect(manifestEntry.overview == "第2期のあらすじ。")
            #expect(japanese.poster?.url.pathComponents.suffix(2) == ["w780", "chosen.jpg"])
            #expect(japanese.previewPoster?.variant == .posterThumbnail)
            #expect(japanese.poster?.url.lastPathComponent == "chosen.jpg")
            #expect(japanese.backdrop?.pathComponents.suffix(2) == ["original", "scene.jpg"])
            #expect(japanese.logo?.url.lastPathComponent == "logo.svg")
            // The Animation genre is dropped; the rest keep their order.
            #expect(japanese.genres?.prefix(2) == ["ドラマ", "アクション"])
            #expect(japanese.status == "継続中")
            #expect(japanese.watchStatus == "見たい")
            #expect(japanese.userScore == "★ 4.5")
            #expect(
                ScreenSaverSnapshotBuilder.build(
                    from: fixture.store, settings: settings, language: .japanese, scoringEnabled: false
                ).entries.only?.userScore == nil)

            fixture.defaults.set(Language.chinese.rawValue, forKey: .preferredAnimeInfoLanguage)
            let chinese = try #require(fixture.draft(settings).entries.only)
            #expect(chinese.season == "第2季")
            #expect(chinese.genres?.first == "剧情")
            #expect(chinese.status == "连载中")
            #expect(chinese.tagline == nil)
            #expect(chinese.overview == "Library overview")

            // Text stays in the snapshot when a detail is off, so the toggle needs no new export.
            fixture.defaults.set(Language.japanese.rawValue, forKey: .preferredAnimeInfoLanguage)
            settings.setDetail(.tagline, false, for: .backdrop)
            let hidden = fixture.draft(settings)
            #expect(!hidden.settings.details.contains(.tagline))
            #expect(hidden.entries.only?.tagline == "旅の始まり。")
        }

        @Test
        func manifestReplacementAndPruningKeepTheCurrentAndPreviousImages() async throws {
            let fixture = try Fixture()
            defer { fixture.cleanup() }
            let writer = ScreenSaverSnapshotWriter(directory: fixture.snapshot)
            let a = fixture.encodedImage(1).image
            let b = fixture.encodedImage(2).image
            let c = fixture.encodedImage(3).image
            let initial = fixture.manifest(images: [a, b])
            try await writer.store(fixture.encodedImage(1))
            try await writer.store(fixture.encodedImage(2))
            _ = try await writer.publish(initial, complete: true)
            let originalFile =
                try FileManager.default.attributesOfItem(atPath: fixture.manifestURL.path())[.systemFileNumber]
                as? NSNumber
            let originalBytes = try Data(contentsOf: fixture.manifestURL)
            let missing = ScreenSaverImageExporter.Image(
                filename: String(repeating: "0", count: 64) + ".heic", pixelSize: a.pixelSize)
            try await writer.store(fixture.encodedImage(3))
            await #expect(throws: CocoaError.self) {
                _ = try await writer.publish(fixture.manifest(images: [c, missing]))
            }
            #expect(try Data(contentsOf: fixture.manifestURL) == originalBytes)
            #expect(fixture.hasImage(c))

            let userFile = fixture.snapshot.appending(component: "images").appending(component: "keep.txt")
            try Data().write(to: userFile)
            let second = fixture.manifest(images: [b])
            _ = try await writer.publish(second, complete: true, keeping: [c.filename])
            #expect(await writer.readManifest() == second)
            let replacedFile =
                try FileManager.default.attributesOfItem(atPath: fixture.manifestURL.path())[.systemFileNumber]
                as? NSNumber
            #expect(originalFile != nil && replacedFile != nil && originalFile != replacedFile)
            #expect(fixture.hasImage(a) && fixture.hasImage(b))

            let third = fixture.manifest(images: [c])
            _ = try await writer.publish(third, complete: true)
            #expect(await writer.readManifest() == third)
            #expect(!fixture.hasImage(a) && fixture.hasImage(b) && fixture.hasImage(c))
            #expect(FileManager.default.fileExists(atPath: userFile.path()))
        }

        @Test
        func cachedEmptyAnalysisExpiresWhenTheImageChangesAndAnUnreadableBackdropRemainsUsable() async throws {
            let fixture = try Fixture()
            defer { fixture.cleanup() }
            let writer = ScreenSaverSnapshotWriter(directory: fixture.snapshot)
            let encoded = fixture.encodedImage(1)
            var image = encoded.image
            image.backdropAnalysis = ArtworkAnalysis()
            try await writer.store(.init(image: image, data: encoded.data))
            let cached = try await writer.analyzedBackdrop(encoded.image)
            #expect(cached.backdropAnalysis == ArtworkAnalysis())

            // The fixture bytes aren't decodable. A stale cache must not turn a read failure into success.
            let url = fixture.snapshot.appending(path: image.path)
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSince1970: 1_600_000_000)], ofItemAtPath: url.path())
            let changed = try await writer.analyzedBackdrop(encoded.image)
            #expect(changed.backdropAnalysis == nil)
            #expect(changed.path == image.path)
            try await writer.removeArtwork(settings: ScreenSaverSettings().manifestSettings)
            #expect(!FileManager.default.fileExists(atPath: url.appendingPathExtension("saliency.json").path()))
        }

        @Test
        func changesDebounceAndUnchangedDraftsDoNotExportOrPublish() async throws {
            let fixture = try Fixture()
            defer { fixture.cleanup() }
            let entry = AnimeEntry(name: "One", type: .movie, posterPath: "/one.jpg", tmdbID: 1)
            entry.favorite = true
            try fixture.insert(entry)
            var settings = ScreenSaverSettings()
            settings.isEnabled = true
            settings.save(to: fixture.defaults)

            var builds = 0
            var exports = 0
            let publisher = ScreenSaverPublisher(
                defaults: fixture.defaults, directory: fixture.snapshot, debounce: .milliseconds(60),
                buildDraft: { settings, language in
                    builds += 1
                    return ScreenSaverSnapshotBuilder.build(from: fixture.store, settings: settings, language: language)
                },
                exportImage: { request in
                    exports += 1
                    return try fixture.encodedImage(for: request)
                }
            )
            let writer = ScreenSaverSnapshotWriter(directory: fixture.snapshot)
            try await waitUntil { publisher.status.hasPublished && !publisher.status.isPublishing }
            let generation = try #require(await writer.readManifest()).generation
            #expect(builds == 1 && exports == 1)

            for _ in 0..<3 { publisher.libraryDidChange() }
            #expect(builds == 1)
            try await waitUntil { builds == 2 }
            #expect(exports == 1)
            #expect(await writer.readManifest()?.generation == generation)

            publisher.settings.interval = 20
            try await waitUntil { await writer.readManifest()?.settings.interval == 20 }
            #expect(exports == 1)
            #expect(await writer.readManifest()?.generation != generation)

            entry.name = "Renamed"
            try fixture.save()
            publisher.libraryDidChange()
            try await waitUntil { await writer.readManifest()?.entries.first?.title == "Renamed" }
            #expect(exports == 1)

            let originalPoster = try #require(await writer.readManifest()?.entries.first?.poster)
            entry.posterPath = "/replacement.jpg"
            try fixture.save()
            publisher.libraryDidChange()
            try await waitUntil { await writer.readManifest()?.entries.first?.poster != originalPoster }
            #expect(exports == 2)

            settings.scope = .watched
            settings.save(to: fixture.defaults)
            try await waitUntil { await writer.readManifest()?.entries.isEmpty == true }

            settings.scope = .favorites
            settings.save(to: fixture.defaults)
            try await waitUntil { await writer.readManifest()?.entries.count == 1 }
            settings.isEnabled = false
            settings.save(to: fixture.defaults)
            try await waitUntil { await writer.readManifest()?.entries.isEmpty == true }
            try await waitUntil { !publisher.status.isPublishing }
            #expect(exports == 2)
            let imageFolder = fixture.snapshot.appending(component: "images")
            #expect(try FileManager.default.contentsOfDirectory(atPath: imageFolder.path()).isEmpty)
        }

        @Test
        func scopeReductionLandsWhileNewImagesArePendingAndFailedArtIsCounted() async throws {
            let fixture = try Fixture()
            defer { fixture.cleanup() }
            let kept = AnimeEntry(name: "Keep", type: .movie, posterPath: "/keep.jpg", tmdbID: 1)
            let removed = AnimeEntry(name: "Remove", type: .movie, posterPath: "/remove.jpg", tmdbID: 2)
            kept.favorite = true
            try fixture.insert(kept, removed)
            var settings = ScreenSaverSettings()
            settings.isEnabled = true
            settings.scope = .all
            settings.save(to: fixture.defaults)
            let gate = ImageGate()
            let publisher = ScreenSaverPublisher(
                defaults: fixture.defaults, directory: fixture.snapshot, debounce: .milliseconds(30),
                buildDraft: { settings, language in
                    ScreenSaverSnapshotBuilder.build(from: fixture.store, settings: settings, language: language)
                },
                exportImage: { request in
                    if case .poster(let image) = request, image.url.lastPathComponent == "slow.jpg" {
                        await gate.wait()
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    return try fixture.encodedImage(for: request)
                }
            )
            defer { gate.release() }
            let writer = ScreenSaverSnapshotWriter(directory: fixture.snapshot)
            try await waitUntil { await writer.readManifest()?.entries.count == 2 }

            let slow = AnimeEntry(name: "Slow", type: .movie, posterPath: "/slow.jpg", tmdbID: 3)
            slow.favorite = true
            try fixture.insert(slow)
            settings.scope = .favorites
            settings.save(to: fixture.defaults)

            try await waitUntil { gate.isWaiting }
            try await waitUntil { await writer.readManifest()?.entries.map(\.id) == ["movie:1"] }
            gate.release()
            try await waitUntil { !publisher.status.isPublishing }
            #expect(publisher.draft.entries.count == 2)
            #expect(publisher.status.unavailableImageCount == 1)
            #expect(await writer.readManifest()?.entries.map(\.id) == ["movie:1"])
        }

        @Test
        func anotherSaverBuildRestampsAnUnchangedSnapshot() async throws {
            let fixture = try Fixture()
            defer { fixture.cleanup() }
            let writer = ScreenSaverSnapshotWriter(directory: fixture.snapshot)
            let encoded = fixture.encodedImage(1)
            try await writer.store(encoded)
            let first = fixture.manifest(images: [encoded.image])
            _ = try await writer.publish(first)
            let next = ScreenSaverManifest(settings: first.settings, entries: first.entries, saverBuild: "next")
            _ = try await writer.publish(next)
            #expect(await writer.readManifest()?.saverBuild == "next")
        }

        @Test
        func fixtureSettingsPreserveExistingSnapshotUntilEnabled() async throws {
            let fixture = try Fixture()
            defer { fixture.cleanup() }
            let writer = ScreenSaverSnapshotWriter(directory: fixture.snapshot)
            let encoded = fixture.encodedImage(1)
            try await writer.store(encoded)
            let existing = fixture.manifest(images: [encoded.image])
            _ = try await writer.publish(existing)

            var draftsBuilt = 0
            let publisher = ScreenSaverPublisher(
                defaults: fixture.defaults, directory: fixture.snapshot, debounce: .milliseconds(30),
                preserveSnapshotUntilEnabled: true,
                buildDraft: { settings, language in
                    draftsBuilt += 1
                    return ScreenSaverSnapshotBuilder.build(from: fixture.store, settings: settings, language: language)
                }
            )
            try await waitUntil { draftsBuilt == 1 }
            #expect(await writer.readManifest() == existing)
            #expect(!publisher.status.hasPublished)

            publisher.settings.isEnabled = true
            #expect(fixture.defaults.bool(forKey: ScreenSaverSettings.enabledKey))
            try await waitUntil {
                await writer.readManifest()?.entries.isEmpty == true && !publisher.status.isPublishing
            }
            #expect(publisher.status.hasPublished)
        }

        @Test
        func enablingAnEmptyScopePublishesItsFirstManifest() async throws {
            let fixture = try Fixture()
            defer { fixture.cleanup() }
            var draftsBuilt = 0
            let publisher = ScreenSaverPublisher(
                defaults: fixture.defaults, directory: fixture.snapshot, debounce: .milliseconds(30),
                buildDraft: { settings, language in
                    draftsBuilt += 1
                    return ScreenSaverSnapshotBuilder.build(from: fixture.store, settings: settings, language: language)
                },
                exportImage: { _ in
                    Issue.record("An empty scope has no images to export")
                    throw CocoaError(.fileReadNoSuchFile)
                }
            )
            let writer = ScreenSaverSnapshotWriter(directory: fixture.snapshot)
            try await waitUntil { draftsBuilt == 1 && !publisher.status.isPublishing }
            #expect(!(await writer.hasManifest()))
            fixture.defaults.set(true, forKey: ScreenSaverSettings.enabledKey)
            try await waitUntil { await writer.readManifest()?.entries.isEmpty == true }
        }

        @Test
        func revertingScopeWhileAPartialPublicationIsActiveRestoresThePriorDraft() async throws {
            let fixture = try Fixture()
            defer { fixture.cleanup() }
            let kept = AnimeEntry(name: "Keep", type: .movie, posterPath: "/keep.jpg", tmdbID: 1)
            let removed = AnimeEntry(name: "Remove", type: .movie, posterPath: "/remove.jpg", tmdbID: 2)
            kept.favorite = true
            try fixture.insert(kept, removed)
            var settings = ScreenSaverSettings()
            settings.isEnabled = true
            settings.scope = .all
            settings.save(to: fixture.defaults)
            let gate = ImageGate()
            var pauseNextImage = false
            let publisher = ScreenSaverPublisher(
                defaults: fixture.defaults, directory: fixture.snapshot, debounce: .milliseconds(30),
                buildDraft: { settings, language in
                    ScreenSaverSnapshotBuilder.build(from: fixture.store, settings: settings, language: language)
                },
                exportImage: { request in
                    if pauseNextImage {
                        pauseNextImage = false
                        await gate.wait()
                    }
                    try Task.checkCancellation()
                    return try fixture.encodedImage(for: request)
                }
            )
            defer { gate.release() }
            let writer = ScreenSaverSnapshotWriter(directory: fixture.snapshot)
            try await waitUntil { publisher.status.hasPublished && !publisher.status.isPublishing }

            pauseNextImage = true
            kept.posterPath = "/replacement.jpg"
            try fixture.save()
            fixture.defaults.set(ScreenSaverSettings.Scope.favorites.rawValue, forKey: ScreenSaverSettings.scopeKey)
            try await waitUntil { gate.isWaiting }
            try await waitUntil { await writer.readManifest()?.entries.map(\.id) == ["movie:1"] }

            kept.posterPath = "/keep.jpg"
            try fixture.save()
            fixture.defaults.set(ScreenSaverSettings.Scope.all.rawValue, forKey: ScreenSaverSettings.scopeKey)
            try await waitUntil { await writer.readManifest()?.entries.map(\.id) == ["movie:1", "movie:2"] }
            gate.release()
            try await waitUntil { !publisher.status.isPublishing }
        }

        @Test
        func optionalArtworkFailuresKeepTheEntryAndRequiredPosterFailureDropsIt() async throws {
            let fixture = try Fixture()
            defer { fixture.cleanup() }
            let noBackdrop = AnimeEntry(
                name: "No backdrop", type: .movie, posterPath: "/portrait.jpg",
                backdropPath: "/broken.jpg", tmdbID: 1
            )
            let noLogo = AnimeEntry(
                name: "Text instead", type: .series, posterPath: "/portrait.jpg",
                backdropPath: "/landscape.jpg", tmdbID: 2,
                detail: .init(language: "en", title: "Text instead", logoImagePath: "/broken.svg")
            )
            let noPoster = AnimeEntry(
                name: "No poster", type: .movie, posterPath: "/broken.jpg", tmdbID: 3
            )
            noBackdrop.favorite = true
            noLogo.favorite = true
            try fixture.insert(noBackdrop, noLogo, noPoster)
            var settings = ScreenSaverSettings()
            settings.isEnabled = true
            settings.scope = .all
            settings.layout = .backdrop
            settings.backdropSubjectAwareText = false
            settings.save(to: fixture.defaults)
            let size = ArtworkAnalysis.gridSize
            let analysis = ArtworkAnalysis(attention: Data(repeating: 42, count: size * size))
            let publisher = ScreenSaverPublisher(
                defaults: fixture.defaults, directory: fixture.snapshot,
                buildDraft: { settings, language in
                    ScreenSaverSnapshotBuilder.build(from: fixture.store, settings: settings, language: language)
                },
                exportImage: { request in
                    switch request {
                    case .poster(let image) where image.url.lastPathComponent == "broken.jpg",
                        .logo(let image) where image.url.lastPathComponent == "broken.svg":
                        throw CocoaError(.fileReadCorruptFile)
                    case .backdrop(let url) where url.lastPathComponent == "broken.jpg":
                        throw CocoaError(.fileReadCorruptFile)
                    case .backdrop:
                        let encoded = try fixture.encodedImage(for: request)
                        var image = encoded.image
                        image.backdropAnalysis = analysis
                        return .init(image: image, data: encoded.data)
                    default:
                        return try fixture.encodedImage(for: request)
                    }
                }
            )
            try await waitUntil { publisher.status.hasPublished && !publisher.status.isPublishing }
            let writer = ScreenSaverSnapshotWriter(directory: fixture.snapshot)
            let entries = try #require(await writer.readManifest()?.entries)
            #expect(entries.map(\.id) == ["movie:1", "series:2"])
            #expect(entries.first?.backdrop == nil)
            #expect(entries.last?.backdrop != nil && entries.last?.logo == nil)
            // The map alone can determine the crop even with Smart Text Placement disabled.
            #expect(entries.last?.backdropAnalysis == analysis)
            let path = try #require(entries.last?.backdrop)
            let cached = try #require(try await writer.existingImage(named: URL(filePath: path).lastPathComponent))
            #expect(try await writer.analyzedBackdrop(cached).backdropAnalysis == analysis)
            #expect(entries.last?.title == "Text instead")
            #expect(publisher.status.unavailableImageCount == 1)
            #expect(publisher.status.failedPosterCount == 1)

            publisher.settings.scope = .favorites
            try await waitUntil { publisher.status.unavailableImageCount == 0 && !publisher.status.isPublishing }
            #expect(publisher.status.failedPosterCount == 0)
            #expect(publisher.status.hasFailedArtwork)
        }

        @Test
        func presentationEditsCommitWhileArtworkIsPendingAndScopeChangesReuseCompletedFiles() async throws {
            let fixture = try Fixture()
            defer { fixture.cleanup() }
            let fast = AnimeEntry(name: "Fast", type: .movie, posterPath: "/fast.jpg", tmdbID: 1)
            let slow = AnimeEntry(name: "Slow", type: .movie, posterPath: "/slow.jpg", tmdbID: 2)
            fast.favorite = true
            try fixture.insert(fast, slow)
            var settings = ScreenSaverSettings()
            settings.scope = .all
            settings.isEnabled = true
            settings.save(to: fixture.defaults)

            let gate = ImageGate()
            defer { gate.release() }
            var requests: [String: Int] = [:]
            let publisher = ScreenSaverPublisher(
                defaults: fixture.defaults, directory: fixture.snapshot, debounce: .seconds(30),
                buildDraft: { ScreenSaverSnapshotBuilder.build(from: fixture.store, settings: $0, language: $1) },
                exportImage: { request in
                    guard case .poster(let source) = request else { throw CocoaError(.fileReadCorruptFile) }
                    let name = source.url.lastPathComponent
                    requests[name, default: 0] += 1
                    if name == "slow.jpg", requests[name] == 1 {
                        await gate.wait()
                    }
                    try Task.checkCancellation()
                    return try fixture.encodedImage(for: request)
                }
            )
            let writer = ScreenSaverSnapshotWriter(directory: fixture.snapshot)
            try await waitUntil { gate.isWaiting }
            try await waitUntil { await writer.readManifest()?.entries.map(\.id) == ["movie:1"] }
            #expect(publisher.status.isPublishing)

            #expect(await writer.readManifest()?.settings.coverWallRows == 4)
            publisher.settings.coverWallRows = 8
            try await waitUntil { await writer.readManifest()?.settings.coverWallRows == 8 }
            #expect(ScreenSaverSettings(defaults: fixture.defaults).coverWallRows == 8)
            #expect(publisher.status.isPublishing)
            #expect(requests == ["fast.jpg": 1, "slow.jpg": 1])

            publisher.settings.layout = .timeline
            publisher.settings.setDetail(.genres, false, for: .timeline)
            publisher.settings.timelineHold = 20
            publisher.settings.timelineDateSource = .watchDates
            try await waitUntil {
                guard let manifest = await writer.readManifest() else { return false }
                return manifest.settings.layout == .timeline && manifest.settings.timelineHold == 20
                    && manifest.settings.timelineDateSource == .watchDates
                    && !manifest.settings.details.contains(.genres)
            }
            #expect(requests == ["fast.jpg": 1, "slow.jpg": 1])

            publisher.settings.scope = .favorites
            try await waitUntil { !publisher.status.isPublishing }
            gate.release()
            publisher.settings.scope = .all
            try await waitUntil { await writer.readManifest()?.entries.count == 2 }
            #expect(requests == ["fast.jpg": 1, "slow.jpg": 2])
        }

        private func waitUntil(_ predicate: () async -> Bool) async throws {
            let clock = ContinuousClock()
            let deadline = clock.now + .seconds(4)
            while !(await predicate()) {
                try #require(clock.now < deadline, "Timed out waiting for the publisher")
                try await Task.sleep(for: .milliseconds(10))
            }
        }
    }

    @MainActor
    fileprivate final class ImageGate {
        private var continuation: CheckedContinuation<Void, Never>?
        var isWaiting: Bool { continuation != nil }

        func wait() async {
            await withCheckedContinuation { continuation = $0 }
        }

        func release() {
            continuation?.resume()
            continuation = nil
        }
    }

    @MainActor
    fileprivate struct Fixture {
        let directory: URL
        let suite = "AniShelf.ScreenSaverTests.\(UUID())"
        let defaults: UserDefaults
        let store: LibraryStore

        init() throws {
            let library = try #require(LibraryFixture.fromLaunchArguments(["test", "-library-fixture", "0"]))
            directory = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
            defaults = try #require(UserDefaults(suiteName: suite))
            store = LibraryStore(
                dataProvider: library.makeBootstrap().provider, preferences: LibraryPreferences(defaults: defaults),
                allowsCloudSync: false
            )
        }

        var snapshot: URL { directory.appending(component: "snapshot") }
        var manifestURL: URL { snapshot.appending(component: "manifest.json") }

        func insert(_ entries: AnimeEntry...) throws {
            let context = store.dataProvider.dataHandler.modelContext
            for entry in entries { context.insert(entry) }
            try save()
        }

        func save() throws {
            try store.dataProvider.dataHandler.modelContext.save()
            try store.refreshLibrary()
        }

        func draft(_ settings: ScreenSaverSettings) -> ScreenSaverSnapshotDraft {
            ScreenSaverSnapshotBuilder.build(
                from: store, settings: settings, language: .resolvedAnimeInfoLanguage(defaults: defaults)
            )
        }

        func encodedImage(_ value: UInt8) -> ScreenSaverImageExporter.EncodedImage {
            let data = Data([value])
            let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            return .init(
                image: .init(filename: "\(hash).heic", pixelSize: .init(width: 10, height: 15)), data: data
            )
        }

        func encodedImage(for request: ScreenSaverImageExporter.Request) throws -> ScreenSaverImageExporter.EncodedImage
        {
            let context = try #require(
                CGContext(
                    data: nil, width: 64, height: 96, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
                ))
            context.setFillColor(CGColor(gray: 0.5, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 96))
            let pixels = try #require(context.makeImage())
            let filename = request.filename
            let type: UTType = filename.hasSuffix(".heic") ? .heic : .png
            let buffer = NSMutableData()
            let destination = try #require(
                CGImageDestinationCreateWithData(buffer, type.identifier as CFString, 1, nil)
            )
            CGImageDestinationAddImage(destination, pixels, nil)
            try #require(CGImageDestinationFinalize(destination))
            return .init(
                image: .init(filename: filename, pixelSize: .init(width: 64, height: 96)), data: buffer as Data
            )
        }

        func manifest(images: [ScreenSaverImageExporter.Image]) -> ScreenSaverManifest {
            ScreenSaverManifest(
                settings: ScreenSaverSettings().manifestSettings,
                entries: images.map { .init(id: $0.filename, poster: $0.path, posterPixelSize: $0.pixelSize) }
            )
        }

        func hasImage(_ image: ScreenSaverImageExporter.Image) -> Bool {
            let url = snapshot.appending(component: "images").appending(component: image.filename)
            return FileManager.default.fileExists(atPath: url.path())
        }

        func cleanup() {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
    }

    extension Array {
        fileprivate var only: Element? { count == 1 ? first : nil }
    }
#endif
