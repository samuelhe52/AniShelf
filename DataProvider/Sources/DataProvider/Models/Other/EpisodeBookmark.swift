//
//  EpisodeBookmark.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/1.
//

import Foundation
import Synchronization

/// An episode bookmark or a clocked removal retained to prevent stale-device resurrection.
public struct EpisodeBookmark: Codable, Equatable, Sendable, Identifiable {
    public let anchor: EpisodeNoteAnchor
    public let isBookmarked: Bool
    public let updatedAt: Date
    public var id: EpisodeNoteAnchor { anchor }

    public init(anchor: EpisodeNoteAnchor, isBookmarked: Bool, updatedAt: Date = .now) {
        self.anchor = anchor
        self.isBookmarked = isBookmarked
        self.updatedAt = LibrarySyncTimestamp.normalized(updatedAt)
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            anchor: try container.decode(EpisodeNoteAnchor.self, forKey: .anchor),
            isBookmarked: try container.decode(Bool.self, forKey: .isBookmarked),
            updatedAt: try container.decode(Date.self, forKey: .updatedAt)
        )
    }

    /// The newest value wins each anchor.
    ///
    /// A removal wins an equal-clock conflict.
    public static func merged(_ lhs: [Self], _ rhs: [Self]) -> [Self] {
        var bookmarks: [EpisodeNoteAnchor: Self] = [:]
        for bookmark in lhs + rhs where bookmark.anchor.seasonNumber >= 0 && bookmark.anchor.episodeNumber > 0 {
            if let existing = bookmarks[bookmark.anchor] {
                if existing.updatedAt > bookmark.updatedAt { continue }
                if existing.updatedAt == bookmark.updatedAt && !existing.isBookmarked { continue }
            }
            bookmarks[bookmark.anchor] = bookmark
        }
        return bookmarks.values.sorted { $0.anchor < $1.anchor }
    }
}

/// Cache the latest payload so rows can look up individual episodes without repeated decoding.
fileprivate struct DecodedEpisodeBookmarks: Sendable {
    let data: Data
    let values: [EpisodeBookmark]
    let valuesByAnchor: [EpisodeNoteAnchor: EpisodeBookmark]
}

fileprivate let lastDecodedEpisodeBookmarks = Mutex<DecodedEpisodeBookmarks?>(nil)

extension AnimeEntry {
    private var decodedEpisodeBookmarks: DecodedEpisodeBookmarks? {
        guard let episodeBookmarksData else { return nil }
        if let cached = lastDecodedEpisodeBookmarks.withLock({ $0 }), cached.data == episodeBookmarksData {
            return cached
        }
        let values = EpisodeBookmark.merged(
            (try? JSONDecoder().decode([EpisodeBookmark].self, from: episodeBookmarksData)) ?? [], []
        )
        let decoded = DecodedEpisodeBookmarks(
            data: episodeBookmarksData,
            values: values,
            valuesByAnchor: Dictionary(uniqueKeysWithValues: values.map { ($0.anchor, $0) })
        )
        lastDecodedEpisodeBookmarks.withLock { $0 = decoded }
        return decoded
    }

    /// Raw values on the series row, including removals used for replay and sync.
    public var storedEpisodeBookmarks: [EpisodeBookmark] {
        get { decodedEpisodeBookmarks?.values ?? [] }
        set {
            guard type == .series else { return }
            let values = EpisodeBookmark.merged(newValue, [])
            guard values != storedEpisodeBookmarks else { return }
            // These values contain only integers, booleans, and finite normalized dates.
            episodeBookmarksData = values.isEmpty ? nil : try! JSONEncoder().encode(values)
        }
    }

    /// Values from the series row, scoped to this season when viewed through a season entry.
    public var episodeBookmarks: [EpisodeBookmark] {
        guard let values = episodeNoteOwner?.storedEpisodeBookmarks else { return [] }
        if let season = type.seasonNumber { return values.filter { $0.anchor.seasonNumber == season } }
        return values
    }

    public func isEpisodeBookmarked(at anchor: EpisodeNoteAnchor) -> Bool {
        guard type.seasonNumber == nil || type.seasonNumber == anchor.seasonNumber else { return false }
        return episodeNoteOwner?.decodedEpisodeBookmarks?.valuesByAnchor[anchor]?.isBookmarked ?? false
    }

    @discardableResult
    public func setEpisodeBookmarked(_ isBookmarked: Bool, at anchor: EpisodeNoteAnchor, date: Date = .now) -> Bool {
        guard let owner = episodeNoteOwner,
            anchor.seasonNumber >= 0, anchor.episodeNumber > 0,
            type.seasonNumber == nil || type.seasonNumber == anchor.seasonNumber
        else { return false }
        let current = owner.decodedEpisodeBookmarks?.valuesByAnchor[anchor]
        guard (current?.isBookmarked ?? false) != isBookmarked else { return false }
        let bookmark = EpisodeBookmark(
            anchor: anchor,
            isBookmarked: isBookmarked,
            updatedAt: LibrarySyncTimestamp.next(date, after: current?.updatedAt)
        )
        owner.storedEpisodeBookmarks = owner.storedEpisodeBookmarks + [bookmark]
        return true
    }
}
