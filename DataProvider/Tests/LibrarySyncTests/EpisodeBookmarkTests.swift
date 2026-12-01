//
//  EpisodeBookmarkTests.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/1.
//

import DataProvider
import Foundation
import LibrarySync
import Testing

struct EpisodeBookmarkTests {
    private let first = EpisodeNoteAnchor(seasonNumber: 1, episodeNumber: 4)
    private let special = EpisodeNoteAnchor(seasonNumber: 0, episodeNumber: 2)
    private let earlier = Date(timeIntervalSince1970: 20)
    private let later = Date(timeIntervalSince1970: 30)

    @Test func mergeUsesTheLaterClockThenPrefersRemovals() {
        let bookmark = EpisodeBookmark(anchor: first, isBookmarked: true, updatedAt: earlier)
        let removed = EpisodeBookmark(anchor: first, isBookmarked: false, updatedAt: earlier)
        let restored = EpisodeBookmark(anchor: first, isBookmarked: true, updatedAt: later)
        let validSpecial = EpisodeBookmark(anchor: special, isBookmarked: true, updatedAt: earlier)
        let invalid = [
            EpisodeBookmark(anchor: .init(seasonNumber: -1, episodeNumber: 2), isBookmarked: true),
            EpisodeBookmark(anchor: .init(seasonNumber: 1, episodeNumber: 0), isBookmarked: true)
        ]
        #expect(EpisodeBookmark.merged([bookmark, validSpecial] + invalid, [removed]) == [validSpecial, removed])
        #expect(EpisodeBookmark.merged([removed], [bookmark, validSpecial] + invalid) == [validSpecial, removed])
        #expect(EpisodeBookmark.merged([removed], [restored]) == [restored])
        #expect(EpisodeBookmark.merged([restored], [removed]) == [restored])
    }

    @Test func seasonUsesSeriesStorageAndRejectsUnsupportedAnchors() throws {
        let parent = AnimeEntry(name: "Series", type: .series, tmdbID: 1)
        let season = AnimeEntry(name: "Season", type: .season(seasonNumber: 1, parentSeriesID: 1), tmdbID: 2)
        let movie = AnimeEntry(name: "Movie", type: .movie, tmdbID: 3)
        #expect(!season.setEpisodeBookmarked(true, at: first))
        #expect(!movie.setEpisodeBookmarked(true, at: first))
        season.parentSeriesEntry = parent
        #expect(!season.setEpisodeBookmarked(true, at: special))
        #expect(!season.setEpisodeBookmarked(false, at: first))
        #expect(season.setEpisodeBookmarked(true, at: first, date: later))
        #expect(!season.setEpisodeBookmarked(true, at: first))
        #expect(parent.setEpisodeBookmarked(true, at: special))
        #expect(parent.isEpisodeBookmarked(at: first))
        #expect(season.isEpisodeBookmarked(at: first))
        #expect(!season.isEpisodeBookmarked(at: special))
        #expect(season.episodeBookmarks.map(\.anchor) == [first])
        #expect(season.storedEpisodeBookmarks.isEmpty)
        #expect(season.setEpisodeBookmarked(false, at: first, date: earlier))
        let removal = try #require(season.episodeBookmarks.first)
        #expect(!removal.isBookmarked)
        #expect(removal.updatedAt > later)
    }

    @Test func snapshotRoundTripsAndStaleSyncCannotResurrectABookmark() throws {
        let entry = AnimeEntry(name: "Series", type: .series, tmdbID: 1, dateSaved: earlier)
        entry.setEpisodeBookmarked(true, at: first, date: earlier)
        let stale = LibraryEntrySyncSnapshot(entry: entry)
        let remote = AnimeEntry(name: "Series", type: .series, tmdbID: 1)
        try remote.applyInitialSyncSnapshot(stale)
        remote.updateEpisodeNote(at: first, text: "Edited offline", date: earlier)
        remote.setEpisodeBookmarked(true, at: special, date: earlier)
        entry.setEpisodeBookmarked(false, at: first, date: later)
        let current = LibraryEntrySyncSnapshot(entry: entry)
        let snapshot = try current.merged(with: .init(entry: remote))
        let decoded = try JSONDecoder().decode(
            LibraryEntrySyncSnapshot.self, from: JSONEncoder().encode(snapshot)
        )
        #expect(decoded == snapshot)
        #expect(decoded.latestSyncClock == later)
        #expect(decoded.latestUserStateClock == later)
        try remote.applySyncSnapshot(decoded)
        try remote.applySyncSnapshot(stale)
        #expect(!remote.isEpisodeBookmarked(at: first))
        #expect(remote.isEpisodeBookmarked(at: special))
        #expect(remote.episodeNote(at: first)?.text == "Edited offline")
        let copied = UserEntryInfo(from: remote)
        #expect(try JSONDecoder().decode(UserEntryInfo.self, from: JSONEncoder().encode(copied)) == copied)
    }

    @Test func cloudDecodesV5EpisodeBookmarksAndIgnoresTheFieldBeforeV5() throws {
        let entry = AnimeEntry(name: "Series", type: .series, tmdbID: 1)
        entry.setEpisodeBookmarked(true, at: first)
        entry.setEpisodeBookmarked(false, at: first)
        entry.setEpisodeBookmarked(true, at: special)
        let snapshot = LibraryEntrySyncSnapshot(entry: entry)
        let client = CloudLibrarySyncClient()
        let record = try client.record(from: snapshot)
        let decoded = try client.snapshot(from: record)
        #expect(decoded.schemaVersion == 5)
        #expect(decoded.episodeBookmarks == snapshot.episodeBookmarks)
        record["episodeBookmarks"] = Data("broken".utf8)
        #expect(throws: CloudLibrarySyncDecodeError.corruptEpisodeBookmarksPayload) {
            try client.snapshot(from: record)
        }
        record["schemaVersion"] = 4
        #expect(try client.snapshot(from: record).episodeBookmarks.isEmpty)
    }
}
