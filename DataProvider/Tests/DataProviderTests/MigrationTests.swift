//
//  MigrationTests.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/5/10.
//

import Foundation
import SwiftData
import Testing

@testable import DataProvider

struct MigrationTests {
    @Test @MainActor func episodeBookmarksMigrationFromV285PreservesSharedNotesAndReopensBookmarks() throws {
        let storeURL = temporaryStoreURL(name: "episode-bookmarks-v286")
        let anchor = EpisodeNoteAnchor(seasonNumber: 1, episodeNumber: 4)
        let removed = EpisodeNoteAnchor(seasonNumber: 1, episodeNumber: 5)
        do {
            let schema = Schema(versionedSchema: SchemaV2_8_5.self)
            let container = try ModelContainer(
                for: schema, configurations: ModelConfiguration(schema: schema, url: storeURL))
            let parent = SchemaV2_8_5.AnimeEntry(name: "Series", type: .series, tmdbID: 900)
            parent.episodeNotesData = try JSONEncoder().encode([EpisodeNote(anchor: anchor, text: "Existing note")])
            let season = SchemaV2_8_5.AnimeEntry(
                name: "Season", type: .season(seasonNumber: 1, parentSeriesID: 900), tmdbID: 901)
            season.parentSeriesEntry = parent
            container.mainContext.insert(parent)
            container.mainContext.insert(season)
            try container.mainContext.save()
        }
        do {
            let provider = DataProvider(url: storeURL)
            let season = try #require(provider.getAllModels(ofType: AnimeEntry.self).first { $0.tmdbID == 901 })
            let parent = try #require(season.parentSeriesEntry)
            #expect(parent.episodeBookmarksData == nil)
            #expect(season.episodeNote(at: anchor)?.text == "Existing note")
            #expect(season.setEpisodeBookmarked(true, at: anchor))
            parent.setEpisodeBookmarked(true, at: removed)
            parent.setEpisodeBookmarked(false, at: removed)
            try provider.dataHandler.modelContext.save()
        }
        let reopened = DataProvider(url: storeURL)
        let season = try #require(reopened.getAllModels(ofType: AnimeEntry.self).first { $0.tmdbID == 901 })
        #expect(season.episodeNote(at: anchor)?.text == "Existing note")
        #expect(season.isEpisodeBookmarked(at: anchor))
        #expect(season.episodeBookmarks.map(\.isBookmarked) == [true, false])
        #expect(season.episodeBookmarks == season.parentSeriesEntry?.storedEpisodeBookmarks)
        #expect(season.episodeBookmarksData == nil)
    }

    @Test @MainActor func episodeNotesMigrationFromV284PreservesParentGraphAndOverallNotes() throws {
        let storeURL = temporaryStoreURL(name: "episode-notes-v285")
        do {
            let schema = Schema(versionedSchema: SchemaV2_8_4.self)
            let container = try ModelContainer(
                for: schema, configurations: ModelConfiguration(schema: schema, url: storeURL))
            let parent = SchemaV2_8_4.AnimeEntry(name: "Series", type: .series, tmdbID: 900)
            parent.notes = "Series overall"
            parent.onDisplay = false
            let season = SchemaV2_8_4.AnimeEntry(
                name: "Season", type: .season(seasonNumber: 1, parentSeriesID: 900), tmdbID: 901)
            season.notes = "Season overall"
            season.parentSeriesEntry = parent
            container.mainContext.insert(parent)
            container.mainContext.insert(season)
            try container.mainContext.save()
        }
        let provider = DataProvider(url: storeURL)
        let entries = try provider.getAllModels(ofType: AnimeEntry.self)
        let season = try #require(entries.first { $0.tmdbID == 901 })
        #expect(season.notes == "Season overall")
        #expect(season.parentSeriesEntry?.notes == "Series overall")
        #expect(season.parentSeriesEntry?.onDisplay == false)
        #expect(season.episodeNotes.isEmpty)
        let anchor = EpisodeNoteAnchor(seasonNumber: 1, episodeNumber: 999)
        season.updateEpisodeNote(at: anchor, text: "Persisted episode")
        try provider.dataHandler.modelContext.save()
        let reopened = DataProvider(url: storeURL)
        let restored = try #require(reopened.getAllModels(ofType: AnimeEntry.self).first { $0.tmdbID == 901 })
        #expect(restored.episodeNote(at: anchor)?.text == "Persisted episode")
        #expect(restored.storedEpisodeNotes.isEmpty)
    }

    @Test @MainActor func scoreMigrationFromV271DefaultsToNil() throws {
        let storeURL = temporaryStoreURL(name: "score-migration")

        let legacySchema = Schema(versionedSchema: SchemaV2_7_1.self)
        let legacyConfiguration = ModelConfiguration(schema: legacySchema, url: storeURL)
        let legacyContainer = try ModelContainer(for: legacySchema, configurations: legacyConfiguration)
        let legacyEntry = SchemaV2_7_1.AnimeEntry(
            name: "Legacy Entry",
            type: .movie,
            tmdbID: 7_777,
            dateSaved: referenceDate(year: 2026, month: 5, day: 1)
        )
        legacyEntry.notes = "Migrated notes"
        legacyEntry.favorite = true
        legacyContainer.mainContext.insert(legacyEntry)
        try legacyContainer.mainContext.save()

        let migratedProvider = DataProvider(url: storeURL)
        let migratedEntries = try migratedProvider.getAllModels(ofType: AnimeEntry.self)
        let migratedEntry = try #require(migratedEntries.first)

        #expect(migratedEntry.tmdbID == 7_777)
        #expect(migratedEntry.notes == "Migrated notes")
        #expect(migratedEntry.favorite)
        #expect(migratedEntry.score == nil)
    }

    @Test @MainActor func originalLanguageCodeMigrationFromV275DefaultsToNil() throws {
        let storeURL = temporaryStoreURL(name: "original-language-code-migration")

        let legacySchema = Schema(versionedSchema: SchemaV2_7_5.self)
        let legacyConfiguration = ModelConfiguration(schema: legacySchema, url: storeURL)
        let legacyContainer = try ModelContainer(for: legacySchema, configurations: legacyConfiguration)
        let legacyEntry = SchemaV2_7_5.AnimeEntry(
            name: "Legacy Entry",
            type: .series,
            tmdbID: 8_888,
            dateSaved: referenceDate(year: 2026, month: 5, day: 1)
        )
        legacyContainer.mainContext.insert(legacyEntry)
        try legacyContainer.mainContext.save()

        let migratedProvider = DataProvider(url: storeURL)
        let migratedEntries = try migratedProvider.getAllModels(ofType: AnimeEntry.self)
        let migratedEntry = try #require(migratedEntries.first)

        #expect(migratedEntry.tmdbID == 8_888)
        #expect(migratedEntry.originalLanguageCode == nil)
    }

    @Test @MainActor func detailGraphMigrationFromV260PreservesFieldsAndParentLinks() throws {
        let storeURL = temporaryStoreURL(name: "detail-graph-migration-v260")

        let legacySchema = Schema(versionedSchema: SchemaV2_6_0.self)
        let legacyConfiguration = ModelConfiguration(schema: legacySchema, url: storeURL)
        let legacyContainer = try ModelContainer(for: legacySchema, configurations: legacyConfiguration)

        let parentDetail = LegacyAnimeEntryDetailPayload(
            language: "en-US",
            title: "Frieren",
            subtitle: "Beyond Journey's End",
            overview: "An elf mage reflects on a long adventure.",
            status: "Ended",
            airDate: referenceDate(year: 2023, month: 9, day: 29),
            primaryLinkURL: URL(string: "https://example.com/frieren")!,
            logoImageURL: URL(string: "https://image.tmdb.org/t/p/w500/frieren-logo.png")!,
            genreIDs: [16, 18],
            voteAverage: 8.9,
            runtimeMinutes: 24,
            episodeCount: 28,
            seasonCount: 1,
            characters: [
                LegacyAnimeEntryCharacterPayload(
                    id: 101,
                    characterName: "Frieren",
                    actorName: "Atsumi Tanezaki",
                    profileURL: URL(string: "https://image.tmdb.org/t/p/w185/characters/frieren.jpg")
                )
            ],
            seasons: [
                LegacyAnimeEntrySeasonSummaryPayload(
                    id: 201,
                    seasonNumber: 1,
                    title: "Season 1",
                    posterURL: URL(string: "https://image.tmdb.org/t/p/w342/seasons/1.jpg")
                )
            ],
            episodes: [
                LegacyAnimeEntryEpisodeSummaryPayload(
                    id: 301,
                    episodeNumber: 1,
                    title: "The Journey's End",
                    airDate: referenceDate(year: 2023, month: 9, day: 29),
                    imageURL: URL(string: "https://image.tmdb.org/t/p/original/episodes/1.jpg")
                ),
                LegacyAnimeEntryEpisodeSummaryPayload(
                    id: 302,
                    episodeNumber: 2,
                    title: "A New Adventure",
                    airDate: referenceDate(year: 2023, month: 10, day: 6),
                    imageURL: URL(string: "https://image.tmdb.org/t/p/original/episodes/2.jpg")
                )
            ]
        )

        let seriesEntry = SchemaV2_6_0.AnimeEntry(
            name: "Frieren",
            nameTranslations: ["ja-JP": "葬送のフリーレン"],
            overview: "Series overview",
            overviewTranslations: ["ja-JP": "シリーズ概要"],
            onAirDate: referenceDate(year: 2023, month: 9, day: 29),
            type: .series,
            linkToDetails: URL(string: "https://example.com/series")!,
            posterURL: URL(string: "https://image.tmdb.org/t/p/original/posters/series.jpg")!,
            backdropURL: URL(string: "https://image.tmdb.org/t/p/original/backdrops/series.jpg")!,
            tmdbID: 209867,
            detail: parentDetail,
            dateSaved: referenceDate(year: 2026, month: 5, day: 1),
            dateStarted: referenceDate(year: 2026, month: 5, day: 2),
            dateFinished: referenceDate(year: 2026, month: 5, day: 3),
            usingCustomPoster: true
        )
        seriesEntry.watchStatus = .watched
        seriesEntry.favorite = true
        seriesEntry.notes = "Series notes"

        let seasonEntry = SchemaV2_6_0.AnimeEntry(
            name: "Frieren Season 1",
            type: .season(seasonNumber: 1, parentSeriesID: 209867),
            tmdbID: 307972,
            dateSaved: referenceDate(year: 2026, month: 5, day: 4),
            dateStarted: referenceDate(year: 2026, month: 5, day: 5),
            dateFinished: referenceDate(year: 2026, month: 5, day: 6)
        )
        seasonEntry.parentSeriesEntry = seriesEntry
        seasonEntry.watchStatus = .dropped
        seasonEntry.onDisplay = false
        seasonEntry.notes = "Season notes"

        legacyContainer.mainContext.insert(seriesEntry)
        legacyContainer.mainContext.insert(seasonEntry)
        try legacyContainer.mainContext.save()

        let migratedProvider = DataProvider(url: storeURL)
        let migratedEntries = try migratedProvider.getAllModels(ofType: AnimeEntry.self)

        let migratedSeries = try #require(
            migratedEntries.first(where: { $0.tmdbID == 209867 && $0.type == .series })
        )
        let migratedSeason = try #require(
            migratedEntries.first {
                guard case .season(let seasonNumber, let parentSeriesID) = $0.type else {
                    return false
                }
                return seasonNumber == 1 && parentSeriesID == 209867
            }
        )
        let migratedDetail = try #require(migratedSeries.detail)

        #expect(migratedEntries.count == 2)
        #expect(migratedSeason.parentSeriesEntry?.id == migratedSeries.id)
        #expect(migratedSeries.nameTranslations["ja-JP"] == "葬送のフリーレン")
        #expect(migratedSeries.overviewTranslations["ja-JP"] == "シリーズ概要")
        #expect(migratedSeries.favorite)
        #expect(migratedSeries.notes == "Series notes")
        #expect(migratedSeries.usingCustomPoster)
        #expect(migratedSeries.watchStatus == .watched)
        #expect(migratedSeries.score == nil)
        #expect(migratedSeason.watchStatus == .dropped)
        #expect(migratedSeason.onDisplay == false)
        #expect(migratedSeason.notes == "Season notes")
        #expect(migratedSeason.score == nil)

        #expect(migratedDetail.language == "en-US")
        #expect(migratedDetail.title == "Frieren")
        #expect(migratedDetail.subtitle == "Beyond Journey's End")
        #expect(migratedDetail.status == "Ended")
        #expect(migratedDetail.primaryLinkURL == URL(string: "https://example.com/frieren")!)
        #expect(migratedSeries.posterPath == "/posters/series.jpg")
        #expect(migratedSeries.customPosterPath == "/posters/series.jpg")
        #expect(migratedSeries.backdropPath == "/backdrops/series.jpg")
        #expect(migratedDetail.logoImagePath == "/frieren-logo.png")
        #expect(migratedDetail.genreIDs == [16, 18])
        #expect(migratedDetail.voteAverage == 8.9)
        #expect(migratedDetail.runtimeMinutes == 24)
        #expect(migratedDetail.episodeCount == 28)
        #expect(migratedDetail.seasonCount == 1)
        #expect(migratedDetail.orderedCharacters.map(\.id) == [101])
        #expect(migratedDetail.orderedStaff.isEmpty)
        #expect(migratedDetail.seasons.map(\.id) == [201])
        #expect(migratedDetail.orderedEpisodes.map(\.id) == [301, 302])
    }

    @Test @MainActor func detailOrderingMigrationFromV270PreservesChildOrderAndStaffData() throws {
        let storeURL = temporaryStoreURL(name: "detail-ordering-migration-v270")

        let legacySchema = Schema(versionedSchema: SchemaV2_7_0.self)
        let legacyConfiguration = ModelConfiguration(schema: legacySchema, url: storeURL)
        let legacyContainer = try ModelContainer(for: legacySchema, configurations: legacyConfiguration)

        let legacyDetail = SchemaV2_7_0.AnimeEntryDetail(
            language: "en-US",
            title: "Legacy Detail",
            subtitle: "Ordered Children",
            characters: [
                SchemaV2_7_0.AnimeEntryCharacter(id: 30, characterName: "Third", actorName: "Actor C"),
                SchemaV2_7_0.AnimeEntryCharacter(id: 10, characterName: "First", actorName: "Actor A"),
                SchemaV2_7_0.AnimeEntryCharacter(id: 20, characterName: "Second", actorName: "Actor B")
            ],
            staff: [
                SchemaV2_7_0.AnimeEntryStaff(
                    id: 200,
                    name: "Second",
                    role: "Director",
                    department: "Directing",
                    profileURL: URL(string: "https://example.com/staff/200")
                ),
                SchemaV2_7_0.AnimeEntryStaff(
                    id: 100,
                    name: "First",
                    role: "Writer",
                    department: "Writing",
                    profileURL: URL(string: "https://example.com/staff/100")
                )
            ],
            seasons: [
                SchemaV2_7_0.AnimeEntrySeasonSummary(id: 2, seasonNumber: 2, title: "Season 2"),
                SchemaV2_7_0.AnimeEntrySeasonSummary(id: 1, seasonNumber: 1, title: "Season 1")
            ],
            episodes: [
                SchemaV2_7_0.AnimeEntryEpisodeSummary(id: 2, episodeNumber: 2, title: "Episode 2"),
                SchemaV2_7_0.AnimeEntryEpisodeSummary(id: 1, episodeNumber: 1, title: "Episode 1")
            ]
        )
        let legacyEntry = SchemaV2_7_0.AnimeEntry(
            name: "Ordered Entry",
            type: .series,
            tmdbID: 500001,
            detail: legacyDetail,
            dateSaved: referenceDate(year: 2026, month: 5, day: 7)
        )
        legacyEntry.watchStatus = .watching
        legacyContainer.mainContext.insert(legacyEntry)
        try legacyContainer.mainContext.save()

        let migratedProvider = DataProvider(url: storeURL)
        let migratedEntries = try migratedProvider.getAllModels(ofType: AnimeEntry.self)
        let migratedEntry = try #require(migratedEntries.first(where: { $0.tmdbID == 500001 }))
        let migratedDetail = try #require(migratedEntry.detail)
        let migratedStaffByID = Dictionary(
            uniqueKeysWithValues: migratedDetail.orderedStaff.map { ($0.id, $0) }
        )

        #expect(migratedEntry.watchStatus == .watching)
        #expect(migratedDetail.orderedCharacters.map(\.id).sorted() == [10, 20, 30])
        #expect(migratedDetail.orderedStaff.map(\.id).sorted() == [100, 200])
        #expect(migratedDetail.orderedEpisodes.map(\.id) == [1, 2])
        #expect(migratedDetail.seasons.map(\.seasonNumber).sorted() == [1, 2])
        #expect(migratedStaffByID[200]?.role == "Director")
        #expect(migratedStaffByID[100]?.department == "Writing")
        #expect(migratedDetail.orderedStaff.allSatisfy { $0.orderedJobs.isEmpty })
    }

    @Test @MainActor func parentSeriesCleanupMigrationDeduplicatesHiddenParents() throws {
        let storeURL = temporaryStoreURL(name: "parent-series-cleanup-migration")

        let legacySchema = Schema(versionedSchema: SchemaV2_7_3.self)
        let legacyConfiguration = ModelConfiguration(schema: legacySchema, url: storeURL)
        let legacyContainer = try ModelContainer(for: legacySchema, configurations: legacyConfiguration)

        let visibleSeries = SchemaV2_7_3.AnimeEntry(
            name: "Frieren",
            type: .series,
            tmdbID: 209867,
            dateSaved: referenceDate(year: 2026, month: 5, day: 9)
        )
        let hiddenParentA = SchemaV2_7_3.AnimeEntry(
            name: "Frieren Hidden A",
            type: .series,
            tmdbID: 209867,
            dateSaved: referenceDate(year: 2026, month: 5, day: 1)
        )
        hiddenParentA.onDisplay = false
        let hiddenParentB = SchemaV2_7_3.AnimeEntry(
            name: "Frieren Hidden B",
            type: .series,
            tmdbID: 209867,
            dateSaved: referenceDate(year: 2026, month: 5, day: 2)
        )
        hiddenParentB.onDisplay = false
        let seasonOne = SchemaV2_7_3.AnimeEntry(
            name: "Frieren Season 1",
            type: .season(seasonNumber: 1, parentSeriesID: 209867),
            tmdbID: 307972,
            dateSaved: referenceDate(year: 2026, month: 5, day: 3)
        )
        seasonOne.parentSeriesEntry = hiddenParentA
        let seasonTwo = SchemaV2_7_3.AnimeEntry(
            name: "Frieren Season 2",
            type: .season(seasonNumber: 2, parentSeriesID: 209867),
            tmdbID: 407972,
            dateSaved: referenceDate(year: 2026, month: 5, day: 4)
        )
        seasonTwo.parentSeriesEntry = hiddenParentB

        let orphanParentA = SchemaV2_7_3.AnimeEntry(
            name: "Orphan Parent A",
            type: .series,
            tmdbID: 999001,
            dateSaved: referenceDate(year: 2026, month: 5, day: 5)
        )
        orphanParentA.onDisplay = false
        let orphanParentB = SchemaV2_7_3.AnimeEntry(
            name: "Orphan Parent B",
            type: .series,
            tmdbID: 999001,
            dateSaved: referenceDate(year: 2026, month: 5, day: 6)
        )
        orphanParentB.onDisplay = false

        visibleSeries.detail = SchemaV2_7_3.AnimeEntryDetail(language: "en", title: "Keep detail")
        hiddenParentA.detail = SchemaV2_7_3.AnimeEntryDetail(
            language: "en", title: "Discard detail",
            staff: [
                SchemaV2_7_3.AnimeEntryStaff(
                    id: 1, name: "Discard staff", role: "Director",
                    jobs: [SchemaV2_7_3.AnimeEntryStaffJob(creditID: "discard", job: "Director", episodeCount: 1)]
                )
            ]
        )
        // Keep visible duplicates, but prefer the visible parent with detail.
        let otherVisibleSeries = SchemaV2_7_3.AnimeEntry(
            name: "Other visible series", type: .series, tmdbID: 209867, usingCustomPoster: true
        )
        // With no visible parent, existing child references outrank detail and recency.
        let unreferencedHidden = SchemaV2_7_3.AnimeEntry(
            name: "Unreferenced hidden", type: .series, tmdbID: 800001,
            detail: SchemaV2_7_3.AnimeEntryDetail(language: "en", title: "Discard unreferenced detail")
        )
        unreferencedHidden.onDisplay = false
        let referencedHidden = SchemaV2_7_3.AnimeEntry(
            name: "Referenced hidden", type: .series, tmdbID: 800001,
            dateSaved: referenceDate(year: 2020, month: 1, day: 1)
        )
        referencedHidden.onDisplay = false
        let linkedSeason = SchemaV2_7_3.AnimeEntry(
            name: "Linked season", type: .season(seasonNumber: 1, parentSeriesID: 800001), tmdbID: 800002
        )
        linkedSeason.parentSeriesEntry = referencedHidden
        let unlinkedSeason = SchemaV2_7_3.AnimeEntry(
            name: "Unlinked season", type: .season(seasonNumber: 2, parentSeriesID: 800001), tmdbID: 800003
        )
        let movie = SchemaV2_7_3.AnimeEntry(name: "Movie", type: .movie, tmdbID: 800004)
        movie.parentSeriesEntry = orphanParentA

        for entry in [
            visibleSeries,
            hiddenParentA,
            hiddenParentB,
            seasonOne,
            seasonTwo,
            orphanParentA,
            orphanParentB,
            otherVisibleSeries,
            unreferencedHidden,
            referencedHidden,
            linkedSeason,
            unlinkedSeason,
            movie
        ] {
            legacyContainer.mainContext.insert(entry)
        }
        try legacyContainer.mainContext.save()

        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let retainedIDs = try Set(
            [
                visibleSeries, seasonOne, seasonTwo, otherVisibleSeries, referencedHidden, linkedSeason, unlinkedSeason,
                movie
            ]
            .map { try encoder.encode($0.persistentModelID) }
        )

        let migratedProvider = DataProvider(url: storeURL)
        let migratedEntries = try migratedProvider.getAllModels(ofType: AnimeEntry.self)

        let migratedVisibleSeries = try #require(
            migratedEntries.first(where: { $0.name == "Frieren" })
        )
        let migratedSeasons = migratedEntries.filter {
            guard case .season(_, let parentSeriesID) = $0.type else { return false }
            return parentSeriesID == 209867
        }

        #expect(migratedEntries.count == 8)
        #expect(try Set(migratedEntries.map { try encoder.encode($0.persistentModelID) }) == retainedIDs)
        #expect(migratedEntries.contains(where: { $0.tmdbID == 209867 && !$0.onDisplay }) == false)
        #expect(migratedEntries.contains(where: { $0.tmdbID == 999001 }) == false)
        #expect(migratedSeasons.count == 2)
        #expect(migratedSeasons.allSatisfy { $0.parentSeriesEntry?.id == migratedVisibleSeries.id })
        let hiddenSeasons = migratedEntries.filter { $0.type.parentSeriesID == 800001 }
        #expect(hiddenSeasons.count == 2)
        #expect(hiddenSeasons.allSatisfy { $0.parentSeriesEntry?.name == "Referenced hidden" })
        #expect(migratedEntries.first(where: { $0.tmdbID == 800004 })?.parentSeriesEntry == nil)
        #expect(try migratedProvider.getAllModels(ofType: AnimeEntryDetail.self).map(\.title) == ["Keep detail"])
        #expect(try migratedProvider.getAllModels(ofType: AnimeEntryStaff.self).isEmpty)
        #expect(try migratedProvider.getAllModels(ofType: AnimeEntryStaffJob.self).isEmpty)
    }

    @Test @MainActor func detailAndScoreMigrationFromV273PreservesJobs() throws {
        let storeURL = temporaryStoreURL(name: "detail-and-score-migration-v273")

        let legacySchema = Schema(versionedSchema: SchemaV2_7_3.self)
        let legacyConfiguration = ModelConfiguration(schema: legacySchema, url: storeURL)
        let legacyContainer = try ModelContainer(for: legacySchema, configurations: legacyConfiguration)

        let legacyDetail = SchemaV2_7_3.AnimeEntryDetail(
            language: "ja-JP",
            title: "Legacy 2.7.3 Detail",
            characters: [
                SchemaV2_7_3.AnimeEntryCharacter(
                    id: 20,
                    characterName: "Second",
                    actorName: "Actor B",
                    displayOrder: 1
                ),
                SchemaV2_7_3.AnimeEntryCharacter(
                    id: 10,
                    characterName: "First",
                    actorName: "Actor A",
                    displayOrder: 0
                )
            ],
            staff: [
                SchemaV2_7_3.AnimeEntryStaff(
                    id: 300,
                    name: "Creator",
                    role: "Directing",
                    department: "Directing",
                    jobs: [
                        SchemaV2_7_3.AnimeEntryStaffJob(
                            creditID: "music",
                            job: "Music",
                            episodeCount: 8,
                            displayOrder: 1
                        ),
                        SchemaV2_7_3.AnimeEntryStaffJob(
                            creditID: "director",
                            job: "Director",
                            episodeCount: 12,
                            displayOrder: 0
                        )
                    ],
                    displayOrder: 0
                )
            ],
            seasons: [
                SchemaV2_7_3.AnimeEntrySeasonSummary(id: 2, seasonNumber: 2, title: "Season 2"),
                SchemaV2_7_3.AnimeEntrySeasonSummary(id: 1, seasonNumber: 1, title: "Season 1")
            ],
            episodes: [
                SchemaV2_7_3.AnimeEntryEpisodeSummary(
                    id: 2,
                    episodeNumber: 2,
                    title: "Episode 2",
                    displayOrder: 1
                ),
                SchemaV2_7_3.AnimeEntryEpisodeSummary(
                    id: 1,
                    episodeNumber: 1,
                    title: "Episode 1",
                    displayOrder: 0
                )
            ]
        )
        let legacyEntry = SchemaV2_7_3.AnimeEntry(
            name: "Legacy 2.7.3 Entry",
            type: .series,
            tmdbID: 700001,
            detail: legacyDetail,
            dateSaved: referenceDate(year: 2026, month: 5, day: 8),
            score: 4
        )
        legacyEntry.watchStatus = .dropped
        legacyContainer.mainContext.insert(legacyEntry)
        try legacyContainer.mainContext.save()

        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let entryID = try encoder.encode(legacyEntry.persistentModelID)
        let detailID = try encoder.encode(legacyDetail.persistentModelID)
        let characterIDs = try Set(legacyDetail.characters.map { try encoder.encode($0.persistentModelID) })
        let staffIDs = try Set(legacyDetail.staff.map { try encoder.encode($0.persistentModelID) })
        let jobIDs = try Set(legacyDetail.staff.flatMap(\.jobs).map { try encoder.encode($0.persistentModelID) })
        let seasonIDs = try Set(legacyDetail.seasons.map { try encoder.encode($0.persistentModelID) })
        let episodeIDs = try Set(legacyDetail.episodes.map { try encoder.encode($0.persistentModelID) })

        let migratedProvider = DataProvider(url: storeURL)
        let migratedEntries = try migratedProvider.getAllModels(ofType: AnimeEntry.self)
        let migratedEntry = try #require(migratedEntries.first(where: { $0.tmdbID == 700001 }))
        let migratedDetail = try #require(migratedEntry.detail)
        let migratedStaff = try #require(migratedDetail.orderedStaff.first)

        #expect(try encoder.encode(migratedEntry.persistentModelID) == entryID)
        #expect(try encoder.encode(migratedDetail.persistentModelID) == detailID)
        #expect(try Set(migratedDetail.characters.map { try encoder.encode($0.persistentModelID) }) == characterIDs)
        #expect(try Set(migratedDetail.staff.map { try encoder.encode($0.persistentModelID) }) == staffIDs)
        #expect(
            try Set(migratedDetail.staff.flatMap(\.jobs).map { try encoder.encode($0.persistentModelID) }) == jobIDs)
        #expect(try Set(migratedDetail.seasons.map { try encoder.encode($0.persistentModelID) }) == seasonIDs)
        #expect(try Set(migratedDetail.episodes.map { try encoder.encode($0.persistentModelID) }) == episodeIDs)

        #expect(migratedEntry.score == 4)
        #expect(migratedEntry.watchStatus == .dropped)
        #expect(migratedDetail.orderedCharacters.map(\.id) == [10, 20])
        #expect(migratedDetail.seasons.map(\.seasonNumber).sorted() == [1, 2])
        #expect(migratedDetail.orderedEpisodes.map(\.id) == [1, 2])
        #expect(migratedStaff.orderedJobs.map(\.creditID) == ["director", "music"])
        #expect(migratedStaff.orderedJobs.map(\.job) == ["Director", "Music"])
    }

    @Test @MainActor func dateTrackingMigrationFromV274DefaultsToEnabled() throws {
        let storeURL = temporaryStoreURL(name: "date-tracking-migration-v274")

        let legacySchema = Schema(versionedSchema: SchemaV2_7_4.self)
        let legacyConfiguration = ModelConfiguration(schema: legacySchema, url: storeURL)
        let legacyContainer = try ModelContainer(for: legacySchema, configurations: legacyConfiguration)

        let legacyEntry = SchemaV2_7_4.AnimeEntry(
            name: "Legacy 2.7.4 Entry",
            type: .movie,
            tmdbID: 800001,
            dateSaved: referenceDate(year: 2026, month: 5, day: 10),
            dateStarted: referenceDate(year: 2026, month: 5, day: 8),
            dateFinished: referenceDate(year: 2026, month: 5, day: 9),
            score: 3
        )
        legacyEntry.watchStatus = .watched
        legacyEntry.favorite = true
        legacyEntry.notes = "Preserve me"
        legacyContainer.mainContext.insert(legacyEntry)
        try legacyContainer.mainContext.save()

        let migratedProvider = DataProvider(url: storeURL)
        let migratedEntries = try migratedProvider.getAllModels(ofType: AnimeEntry.self)
        let migratedEntry = try #require(migratedEntries.first(where: { $0.tmdbID == 800001 }))

        #expect(migratedEntry.watchStatus == .watched)
        #expect(migratedEntry.dateStarted == referenceDate(year: 2026, month: 5, day: 8))
        #expect(migratedEntry.dateFinished == referenceDate(year: 2026, month: 5, day: 9))
        #expect(migratedEntry.score == 3)
        #expect(migratedEntry.favorite)
        #expect(migratedEntry.notes == "Preserve me")
        #expect(migratedEntry.isDateTrackingEnabled)
    }

    @Test @MainActor func seasonEpisodeCountMigrationFromV277DefaultsToNil() throws {
        let storeURL = temporaryStoreURL(name: "season-episode-count-migration-v277")

        let legacySchema = Schema(versionedSchema: SchemaV2_7_7.self)
        let legacyConfiguration = ModelConfiguration(schema: legacySchema, url: storeURL)
        let legacyContainer = try ModelContainer(for: legacySchema, configurations: legacyConfiguration)

        let legacyEntry = SchemaV2_7_7.AnimeEntry(
            name: "Legacy 2.7.7 Entry",
            type: .series,
            tmdbID: 900001,
            detail: SchemaV2_7_7.AnimeEntryDetail(
                language: "en-US",
                title: "Legacy Detail",
                seasons: [
                    SchemaV2_7_7.AnimeEntrySeasonSummary(
                        id: 1,
                        seasonNumber: 1,
                        title: "Season 1"
                    )
                ]
            ),
            dateSaved: referenceDate(year: 2026, month: 5, day: 11)
        )
        legacyContainer.mainContext.insert(legacyEntry)
        try legacyContainer.mainContext.save()

        let migratedProvider = DataProvider(url: storeURL)
        let migratedEntries = try migratedProvider.getAllModels(ofType: AnimeEntry.self)
        let migratedEntry = try #require(migratedEntries.first(where: { $0.tmdbID == 900001 }))
        let migratedSeason = try #require(migratedEntry.detail?.seasons.first)

        #expect(migratedSeason.seasonNumber == 1)
        #expect(migratedSeason.episodeCount == nil)
    }

    @Test @MainActor func syncClockMigrationFromV278DefaultsToNil() throws {
        let storeURL = temporaryStoreURL(name: "sync-clock-migration-v278")

        let legacySchema = Schema(versionedSchema: SchemaV2_7_8.self)
        let legacyConfiguration = ModelConfiguration(schema: legacySchema, url: storeURL)
        let legacyContainer = try ModelContainer(for: legacySchema, configurations: legacyConfiguration)

        let legacyEntry = SchemaV2_7_8.AnimeEntry(
            name: "Legacy 2.7.8 Entry",
            type: .series,
            tmdbID: 910001,
            dateSaved: referenceDate(year: 2026, month: 5, day: 12)
        )
        legacyEntry.favorite = true
        legacyEntry.notes = "Migrated"
        legacyContainer.mainContext.insert(legacyEntry)
        try legacyContainer.mainContext.save()

        let migratedProvider = DataProvider(url: storeURL)
        let migratedEntries = try migratedProvider.getAllModels(ofType: AnimeEntry.self)
        let migratedEntry = try #require(migratedEntries.first(where: { $0.tmdbID == 910001 }))

        #expect(migratedEntry.favorite)
        #expect(migratedEntry.notes == "Migrated")
        #expect(migratedEntry.libraryUpdatedAt == nil)
        #expect(migratedEntry.trackingUpdatedAt == nil)
    }

    @Test @MainActor func launchMigrationFromV278ThroughV281PreservesGraph() throws {
        let storeURL = temporaryStoreURL(name: "launch-migration-v278-through-v281")

        let legacySchema = Schema(versionedSchema: SchemaV2_7_8.self)
        let legacyConfiguration = ModelConfiguration(schema: legacySchema, url: storeURL)
        let legacyContainer = try ModelContainer(for: legacySchema, configurations: legacyConfiguration)

        let legacyDetail = SchemaV2_7_8.AnimeEntryDetail(
            language: "en-US",
            title: "Legacy 2.7.8 Detail",
            logoImageURL: URL(string: "https://image.tmdb.org/t/p/w500/logos/legacy.png"),
            characters: [
                SchemaV2_7_8.AnimeEntryCharacter(
                    id: 401,
                    characterName: "Lead",
                    actorName: "Voice Actor",
                    profileURL: URL(string: "https://image.tmdb.org/t/p/w185/characters/lead.jpg")
                )
            ],
            seasons: [
                SchemaV2_7_8.AnimeEntrySeasonSummary(
                    id: 601,
                    seasonNumber: 1,
                    title: "Season 1",
                    posterURL: URL(string: "https://image.tmdb.org/t/p/w342/seasons/1.jpg")
                )
            ],
            episodes: [
                SchemaV2_7_8.AnimeEntryEpisodeSummary(
                    id: 701,
                    episodeNumber: 1,
                    title: "Pilot",
                    imageURL: URL(string: "https://image.tmdb.org/t/p/original/episodes/1.jpg")
                )
            ]
        )
        let parent = SchemaV2_7_8.AnimeEntry(
            name: "Parent Series",
            type: .series,
            posterURL: URL(string: "https://image.tmdb.org/t/p/original/posters/parent.jpg"),
            tmdbID: 930001,
            detail: legacyDetail,
            dateSaved: referenceDate(year: 2026, month: 5, day: 12)
        )
        let season = SchemaV2_7_8.AnimeEntry(
            name: "Season One",
            nameTranslations: [:],
            overview: nil,
            overviewTranslations: [:],
            onAirDate: nil,
            type: .season(seasonNumber: 1, parentSeriesID: 930001),
            linkToDetails: nil,
            posterURL: URL(string: "https://image.tmdb.org/t/p/original/posters/season.jpg"),
            backdropURL: nil,
            tmdbID: 930101,
            detail: nil,
            parentSeriesEntry: parent,
            episodeProgresses: [
                SchemaV2_7_8.AnimeEntryEpisodeProgress(
                    seasonNumber: 1,
                    watchedThroughEpisode: 4,
                    updatedAt: referenceDate(year: 2026, month: 5, day: 13)
                )
            ],
            onDisplay: true,
            watchStatus: .watching,
            dateSaved: referenceDate(year: 2026, month: 5, day: 13),
            dateStarted: referenceDate(year: 2026, month: 5, day: 13),
            dateFinished: nil,
            isDateTrackingEnabled: true,
            score: 5,
            favorite: true,
            notes: "Graph migration",
            usingCustomPoster: false
        )
        legacyContainer.mainContext.insert(parent)
        legacyContainer.mainContext.insert(season)
        try legacyContainer.mainContext.save()

        let migratedProvider = DataProvider(url: storeURL)
        let migratedEntries = try migratedProvider.getAllModels(ofType: AnimeEntry.self)
        let migratedParent = try #require(migratedEntries.first(where: { $0.tmdbID == 930001 }))
        let migratedSeason = try #require(migratedEntries.first(where: { $0.tmdbID == 930101 }))
        let migratedDetail = try #require(migratedParent.detail)

        #expect(migratedParent.posterPath == "/posters/parent.jpg")
        #expect(migratedSeason.posterPath == "/posters/season.jpg")
        #expect(migratedSeason.parentSeriesEntry?.tmdbID == 930001)
        #expect(migratedSeason.watchStatus == .watching)
        #expect(migratedSeason.favorite)
        #expect(migratedSeason.notes == "Graph migration")
        #expect(migratedSeason.orderedEpisodeProgresses.map(\.watchedThroughEpisode) == [4])
        #expect(migratedDetail.logoImagePath == "/logos/legacy.png")
        #expect(migratedDetail.orderedCharacters.map(\.profilePath) == ["/characters/lead.jpg"])
        #expect(migratedDetail.seasons.map(\.posterPath) == ["/seasons/1.jpg"])
        #expect(migratedDetail.orderedEpisodes.map(\.imagePath) == ["/episodes/1.jpg"])
    }

    @Test @MainActor func productionCompanyMigrationFromV280PreservesGraphWithEmptyCompanies() throws {
        let storeURL = temporaryStoreURL(name: "production-company-migration-v280")
        let legacySchema = Schema(versionedSchema: SchemaV2_8_0.self)
        let legacyConfiguration = ModelConfiguration(schema: legacySchema, url: storeURL)
        let legacyContainer = try ModelContainer(
            for: legacySchema,
            configurations: legacyConfiguration
        )
        let legacyDetail = SchemaV2_8_0.AnimeEntryDetail(
            language: "en-US",
            title: "Legacy Detail",
            runtimeMinutes: 24
        )
        let legacyEntry = SchemaV2_8_0.AnimeEntry(
            name: "Legacy Series",
            type: .series,
            tmdbID: 808_100,
            detail: legacyDetail,
            dateSaved: referenceDate(year: 2026, month: 8, day: 1)
        )
        legacyContainer.mainContext.insert(legacyEntry)
        try legacyContainer.mainContext.save()

        let migratedProvider = DataProvider(url: storeURL)
        let migratedEntry = try #require(
            try migratedProvider.getAllModels(ofType: AnimeEntry.self).first
        )
        let migratedDetail = try #require(migratedEntry.detail)

        #expect(migratedDetail.title == "Legacy Detail")
        #expect(migratedDetail.runtimeMinutes == 24)
        #expect(migratedDetail.orderedProductionCompanies.isEmpty)
    }

    @Test @MainActor func rewatchMigrationFromV281DefaultsRewatchState() throws {
        let storeURL = temporaryStoreURL(name: "rewatch-migration-v281")
        let legacySchema = Schema(versionedSchema: SchemaV2_8_1.self)
        let legacyConfiguration = ModelConfiguration(schema: legacySchema, url: storeURL)
        let legacyContainer = try ModelContainer(
            for: legacySchema,
            configurations: legacyConfiguration
        )
        let legacyEntry = SchemaV2_8_1.AnimeEntry(
            name: "Legacy Movie",
            type: .movie,
            tmdbID: 808_200,
            dateSaved: referenceDate(year: 2026, month: 9, day: 1),
            score: 4
        )
        legacyEntry.watchStatus = .watched
        legacyContainer.mainContext.insert(legacyEntry)
        try legacyContainer.mainContext.save()

        let migratedProvider = DataProvider(url: storeURL)
        let migratedEntry = try #require(
            try migratedProvider.getAllModels(ofType: AnimeEntry.self).first
        )

        #expect(migratedEntry.watchStatus == .watched)
        #expect(migratedEntry.score == 4)
        #expect(!migratedEntry.isRewatching)
        #expect(migratedEntry.rewatchCount == 0)
    }

    @Test @MainActor func categoriesMigrationFromV282DefaultsMemberships() throws {
        let storeURL = temporaryStoreURL(name: "categories-migration-v282")
        let legacySchema = Schema(versionedSchema: SchemaV2_8_2.self)
        let legacyConfiguration = ModelConfiguration(schema: legacySchema, url: storeURL)
        let legacyContainer = try ModelContainer(
            for: legacySchema,
            configurations: legacyConfiguration
        )
        let legacyEntry = SchemaV2_8_2.AnimeEntry(
            name: "Legacy Movie",
            type: .movie,
            tmdbID: 808_300,
            dateSaved: referenceDate(year: 2026, month: 10, day: 1),
            score: 5
        )
        legacyEntry.rewatchCount = 2
        legacyContainer.mainContext.insert(legacyEntry)
        try legacyContainer.mainContext.save()

        let migratedProvider = DataProvider(url: storeURL)
        let migratedEntry = try #require(
            try migratedProvider.getAllModels(ofType: AnimeEntry.self).first
        )

        #expect(migratedEntry.score == 5)
        #expect(migratedEntry.rewatchCount == 2)
        #expect(migratedEntry.categoryIDs.isEmpty)
        #expect(migratedEntry.categoriesUpdatedAt == nil)
    }

    @Test @MainActor func halfScoreMigrationFromV283KeepsWholeScores() throws {
        let storeURL = temporaryStoreURL(name: "half-score-migration-v283")
        let legacySchema = Schema(versionedSchema: SchemaV2_8_3.self)
        let legacyConfiguration = ModelConfiguration(schema: legacySchema, url: storeURL)
        let legacyContainer = try ModelContainer(
            for: legacySchema,
            configurations: legacyConfiguration
        )
        let legacyEntry = SchemaV2_8_3.AnimeEntry(
            name: "Legacy Movie",
            type: .movie,
            tmdbID: 808_400,
            dateSaved: referenceDate(year: 2026, month: 10, day: 1),
            score: 4
        )
        legacyEntry.categoryIDs = ["category-a"]
        legacyContainer.mainContext.insert(legacyEntry)
        try legacyContainer.mainContext.save()

        let migratedProvider = DataProvider(url: storeURL)
        let migratedEntry = try #require(
            try migratedProvider.getAllModels(ofType: AnimeEntry.self).first
        )

        #expect(migratedEntry.entryScore == EntryScore(whole: 4))
        #expect(!migratedEntry.scoreHasHalf)
        #expect(migratedEntry.categoryIDs == ["category-a"])
    }

    @Test @MainActor func imagePathMigrationFromV279PreservesUserState() throws {
        let storeURL = temporaryStoreURL(name: "image-path-migration-v279-user-state")

        let legacySchema = Schema(versionedSchema: SchemaV2_7_9.self)
        let legacyConfiguration = ModelConfiguration(schema: legacySchema, url: storeURL)
        let legacyContainer = try ModelContainer(for: legacySchema, configurations: legacyConfiguration)

        let legacyDetail = SchemaV2_7_9.AnimeEntryDetail(
            language: "en-US",
            title: "Legacy 2.7.9 Entry",
            primaryLinkURL: URL(string: "https://example.com/legacy-detail")!,
            logoImageURL: URL(string: "https://image.tmdb.org/t/p/w500/detail-logo.png")!,
            characters: [
                SchemaV2_7_9.AnimeEntryCharacter(
                    id: 401,
                    characterName: "Lead",
                    actorName: "Voice Actor",
                    profileURL: URL(string: "https://image.tmdb.org/t/p/w185/characters/lead.jpg"),
                    displayOrder: 0
                )
            ],
            staff: [
                SchemaV2_7_9.AnimeEntryStaff(
                    id: 501,
                    name: "Director",
                    role: "Director",
                    department: "Directing",
                    profileURL: URL(string: "https://image.tmdb.org/t/p/w185/staff/director.jpg"),
                    jobs: [
                        SchemaV2_7_9.AnimeEntryStaffJob(
                            creditID: "credit-1",
                            job: "Director",
                            episodeCount: 12,
                            displayOrder: 0
                        )
                    ],
                    displayOrder: 0
                )
            ],
            seasons: [
                SchemaV2_7_9.AnimeEntrySeasonSummary(
                    id: 601,
                    seasonNumber: 1,
                    title: "Season 1",
                    posterURL: URL(string: "https://image.tmdb.org/t/p/w342/seasons/1.jpg")
                )
            ],
            episodes: [
                SchemaV2_7_9.AnimeEntryEpisodeSummary(
                    id: 701,
                    episodeNumber: 1,
                    title: "Pilot",
                    imageURL: URL(string: "https://image.tmdb.org/t/p/original/episodes/1.jpg"),
                    displayOrder: 0
                )
            ]
        )

        let legacyEntry = SchemaV2_7_9.AnimeEntry(
            name: "Legacy 2.7.9 Entry",
            nameTranslations: ["ja-JP": "旧エントリー"],
            overview: "Legacy overview",
            overviewTranslations: [:],
            onAirDate: referenceDate(year: 2025, month: 4, day: 1),
            type: .series,
            linkToDetails: URL(string: "https://example.com/legacy")!,
            posterURL: URL(string: "https://image.tmdb.org/t/p/original/posters/legacy.jpg")!,
            backdropURL: URL(string: "https://image.tmdb.org/t/p/w1280/backdrops/legacy.jpg")!,
            tmdbID: 920001,
            originalLanguageCode: "ja",
            detail: legacyDetail,
            parentSeriesEntry: nil,
            episodeProgresses: [
                SchemaV2_7_9.AnimeEntryEpisodeProgress(
                    seasonNumber: 1,
                    watchedThroughEpisode: 7,
                    updatedAt: referenceDate(year: 2026, month: 5, day: 13)
                ),
                SchemaV2_7_9.AnimeEntryEpisodeProgress(
                    seasonNumber: 2,
                    watchedThroughEpisode: 3,
                    updatedAt: referenceDate(year: 2026, month: 5, day: 14)
                )
            ],
            onDisplay: true,
            watchStatus: .watching,
            dateSaved: referenceDate(year: 2026, month: 5, day: 12),
            dateStarted: referenceDate(year: 2026, month: 5, day: 11),
            dateFinished: nil,
            isDateTrackingEnabled: false,
            score: 4,
            favorite: true,
            notes: "Preserve state",
            usingCustomPoster: false,
            libraryUpdatedAt: referenceDate(year: 2026, month: 5, day: 15),
            trackingUpdatedAt: referenceDate(year: 2026, month: 5, day: 16)
        )
        legacyContainer.mainContext.insert(legacyEntry)
        try legacyContainer.mainContext.save()

        let migratedProvider = DataProvider(url: storeURL)
        let migratedEntries = try migratedProvider.getAllModels(ofType: AnimeEntry.self)
        let migratedEntry = try #require(migratedEntries.first(where: { $0.tmdbID == 920001 }))

        #expect(migratedEntry.originalLanguageCode == "ja")
        #expect(migratedEntry.posterPath == "/posters/legacy.jpg")
        #expect(migratedEntry.backdropPath == "/backdrops/legacy.jpg")
        #expect(migratedEntry.watchStatus == .watching)
        #expect(migratedEntry.isDateTrackingEnabled == false)
        #expect(migratedEntry.score == 4)
        #expect(migratedEntry.favorite)
        #expect(migratedEntry.notes == "Preserve state")
        #expect(migratedEntry.libraryUpdatedAt == referenceDate(year: 2026, month: 5, day: 15))
        #expect(migratedEntry.trackingUpdatedAt == referenceDate(year: 2026, month: 5, day: 16))
        #expect(migratedEntry.orderedEpisodeProgresses.map(\.seasonNumber) == [1, 2])
        #expect(migratedEntry.orderedEpisodeProgresses.map(\.watchedThroughEpisode) == [7, 3])
        #expect(
            migratedEntry.orderedEpisodeProgresses.map(\.updatedAt) == [
                referenceDate(year: 2026, month: 5, day: 13),
                referenceDate(year: 2026, month: 5, day: 14)
            ]
        )

        // Exercise the V279-specific detail bridge's URL→path conversion across every
        // child type, so a regression that drops a path slot fails here (see F12).
        let migratedDetail = try #require(migratedEntry.detail)
        #expect(migratedDetail.logoImagePath == "/detail-logo.png")
        #expect(migratedDetail.orderedCharacters.map(\.profilePath) == ["/characters/lead.jpg"])
        #expect(migratedDetail.orderedStaff.map(\.profilePath) == ["/staff/director.jpg"])
        #expect(migratedDetail.orderedStaff.flatMap { $0.orderedJobs.map(\.job) } == ["Director"])
        #expect(migratedDetail.seasons.map(\.posterPath) == ["/seasons/1.jpg"])
        #expect(migratedDetail.orderedEpisodes.map(\.imagePath) == ["/episodes/1.jpg"])
    }
}

fileprivate func referenceDate(year: Int, month: Int, day: Int) -> Date {
    Calendar(identifier: .gregorian).date(
        from: DateComponents(year: year, month: month, day: day)
    )!
}

fileprivate func temporaryStoreURL(name: String) -> URL {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("AniShelfTests-\(name)-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(
        at: directory,
        withIntermediateDirectories: true
    )
    return directory.appendingPathComponent("store.sqlite")
}
