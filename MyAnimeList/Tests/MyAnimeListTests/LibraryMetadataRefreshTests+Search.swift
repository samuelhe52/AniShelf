//
//  LibraryMetadataRefreshTests+Search.swift
//  MyAnimeListTests
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/7/31.
//

import Foundation
import SwiftData
import TMDb
import Testing

@testable import DataProvider
@testable import MyAnimeList

extension LibraryMetadataRefreshTests {
    @Test @MainActor func testLibrarySearchServiceKeepsCrossTypeTMDbCollisions() {
        let movie = AnimeEntry(name: "Collision Movie", type: .movie, tmdbID: 500_003)
        let series = AnimeEntry(name: "Collision Series", type: .series, tmdbID: 500_003)
        let service = LibrarySearchService(entriesProvider: { [movie, series] })

        service.updateResults(query: "collision")

        #expect(Set(service.results.map(\.libraryIdentity)) == Set([movie.libraryIdentity, series.libraryIdentity]))
    }

    @Test @MainActor func testLibrarySearchServiceUsesCurrentLibraryStoreEntries() throws {
        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
        store.newEntryFromEntryMetadata(
            EntryMetadata(
                name: "First Match",
                nameTranslations: [:],
                overview: nil,
                overviewTranslations: [:],
                posterURL: nil,
                backdropURL: nil,
                logoURL: nil,
                tmdbID: 500_001,
                onAirDate: nil,
                linkToDetails: nil,
                type: .movie
            )
        )
        try store.refreshLibrary()

        let service = LibrarySearchService(
            entriesProvider: { store.library }
        )

        service.updateResults(query: "first")
        #expect(service.results.map(\.tmdbID) == [500_001])

        store.newEntryFromEntryMetadata(
            EntryMetadata(
                name: "Second Match",
                nameTranslations: [:],
                overview: nil,
                overviewTranslations: [:],
                posterURL: nil,
                backdropURL: nil,
                logoURL: nil,
                tmdbID: 500_002,
                onAirDate: nil,
                linkToDetails: nil,
                type: .movie
            )
        )
        try store.refreshLibrary()

        service.updateResults(query: "second")
        #expect(service.results.map(\.tmdbID) == [500_002])
    }

    @Test @MainActor func testLibrarySearchMatchesEpisodeNotesWithinTheirSeason() {
        let series = AnimeEntry(name: "Series", type: .series, tmdbID: 500_010)
        let seasonOne = AnimeEntry(
            name: "Season 1", type: .season(seasonNumber: 1, parentSeriesID: 500_010), tmdbID: 500_011)
        let seasonTwo = AnimeEntry(
            name: "Season 2", type: .season(seasonNumber: 2, parentSeriesID: 500_010), tmdbID: 500_012)
        seasonOne.parentSeriesEntry = series
        seasonTwo.parentSeriesEntry = series
        seasonOne.updateEpisodeNote(at: .init(seasonNumber: 1, episodeNumber: 3), text: "The Lighthouse twist")
        seasonTwo.updateEpisodeNote(at: .init(seasonNumber: 2, episodeNumber: 1), text: "Deleted thought")
        seasonTwo.updateEpisodeNote(at: .init(seasonNumber: 2, episodeNumber: 1), text: "")

        let lighthouse = LibrarySearchService.matcher(for: "lighthouse")
        #expect([series, seasonOne, seasonTwo].filter(lighthouse) == [series, seasonOne])

        // Search text is cached across queries; an edit must invalidate it.
        seasonOne.updateEpisodeNote(at: .init(seasonNumber: 1, episodeNumber: 3), text: "The harbor twist")
        #expect([series, seasonOne, seasonTwo].filter(LibrarySearchService.matcher(for: "lighthouse")).isEmpty)
        #expect(
            [series, seasonOne, seasonTwo].filter(LibrarySearchService.matcher(for: "harbor")) == [series, seasonOne])
        #expect([series, seasonOne, seasonTwo].filter(LibrarySearchService.matcher(for: "deleted")).isEmpty)
    }

    @Test @MainActor func testLibrarySearchReportsWhatMatched() {
        let series = AnimeEntry(name: "Harbor Town", type: .series, tmdbID: 500_020)
        series.overview = "A quiet story about a small town. The keeper returns."
        let season = AnimeEntry(
            name: "Season 2", type: .season(seasonNumber: 2, parentSeriesID: 500_020), tmdbID: 500_021)
        season.parentSeriesEntry = series
        season.updateEpisodeNote(at: .init(seasonNumber: 2, episodeNumber: 4), text: "Ferry\nat dusk")
        let service = LibrarySearchService(entriesProvider: { [series, season] })

        service.updateResults(query: "KEEPER")
        let overview = service.matches[series.libraryIdentity]
        #expect(overview?.field == .overview)
        // A late match starts after the nearby sentence end and stays highlighted.
        #expect(overview?.snippet == "The keeper returns.")
        #expect(overview?.highlight == 4..<10)

        service.updateResults(query: "dusk")
        let note = service.matches[season.libraryIdentity]
        #expect(note?.field == .episodeNote(.init(seasonNumber: 2, episodeNumber: 4), includesSeason: false))
        #expect(note?.snippet == "Ferry at dusk")
        #expect(note?.highlight == 9..<13)
    }

}
