//
//  LibraryEntrySyncSnapshot.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/5/30.
//

import DataProvider
import Foundation

/// Lean user-owned state that is safe to sync through iCloud.
///
/// This snapshot intentionally excludes fetched TMDb metadata. It carries only
/// the library membership, display, tracking, poster override, notes, and
/// episode state needed to replay a user's library on another device.
public struct LibraryEntrySyncSnapshot: Codable, Equatable, Sendable {
    /// Version 5 adds independently clocked episode bookmarks.
    ///
    /// Older builds quarantine these records rather than overwrite episode bookmark state.
    public static let currentSchemaVersion = 5

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case identity
        case tmdbID
        case parentSeriesID
        case seasonNumber
        case entryType
        case onDisplay
        case dateSaved
        case watchStatus
        case dateStarted
        case dateFinished
        case isDateTrackingEnabled
        case score
        case scoreHasHalf
        case favorite
        case notes
        case episodeNotes
        case episodeBookmarks
        case usingCustomPoster
        case customPosterPath
        case customPosterURL
        case episodeProgresses
        case isRewatching
        case rewatchCount
        case libraryUpdatedAt
        case trackingUpdatedAt
        case categoryIDs
        case categoriesUpdatedAt
    }

    /// Per-season episode progress included in a sync snapshot.
    public struct EpisodeProgress: Codable, Equatable, Sendable {
        public var seasonNumber: Int
        public var watchedThroughEpisode: Int
        public var updatedAt: Date

        /// Creates normalized episode progress for one season.
        ///
        /// Negative episode counts are clamped to zero so malformed input does
        /// not advance a remote device.
        public init(seasonNumber: Int, watchedThroughEpisode: Int, updatedAt: Date) {
            self.seasonNumber = seasonNumber
            self.watchedThroughEpisode = max(0, watchedThroughEpisode)
            self.updatedAt = updatedAt
        }
    }

    public enum MergeError: Error, Equatable {
        case identityMismatch(local: LibraryEntryIdentity, remote: LibraryEntryIdentity)
    }

    public var schemaVersion: Int
    public var identity: LibraryEntryIdentity
    public var tmdbID: Int
    public var parentSeriesID: Int?
    public var seasonNumber: Int?
    public var entryType: AnimeType
    public var onDisplay: Bool
    public var dateSaved: Date
    public var watchStatus: AnimeEntry.WatchStatus
    public var dateStarted: Date?
    public var dateFinished: Date?
    public var isDateTrackingEnabled: Bool
    public var score: Int?
    /// Adds 0.5 to `score`.
    ///
    /// Always false when `score` is nil or 5.
    public var scoreHasHalf: Bool
    public var favorite: Bool
    public var notes: String
    public var episodeNotes: [EpisodeNote]
    public var episodeBookmarks: [EpisodeBookmark]
    public var usingCustomPoster: Bool
    public var customPosterPath: String?
    public var episodeProgresses: [EpisodeProgress]
    public var isRewatching: Bool
    public var rewatchCount: Int
    public var libraryUpdatedAt: Date?
    public var trackingUpdatedAt: Date?
    /// User category memberships (`LibraryCategory.id` values), in insertion order.
    public var categoryIDs: [String]
    /// Clock for `categoryIDs`.
    ///
    /// Kept separate so older builds, which never
    /// send it, cannot win a merge with an empty membership list.
    public var categoriesUpdatedAt: Date?
    /// Newest sync clock used when deciding whether remote state can clear a
    /// local dirty-queue entry.
    public var latestSyncClock: Date? {
        [
            libraryUpdatedAt,
            trackingUpdatedAt,
            categoriesUpdatedAt,
            episodeProgresses.map(\.updatedAt).max(),
            episodeNotes.map(\.updatedAt).max(),
            episodeBookmarks.map(\.updatedAt).max()
        ]
        .compactMap(\.self)
        .max()
    }

    /// Newest user-state clock used when comparing a snapshot against a tombstone.
    public var latestUserStateClock: Date? {
        max(dateSaved, latestSyncClock ?? dateSaved)
    }

    /// Creates a normalized sync snapshot.
    ///
    /// - Parameters:
    ///   - schemaVersion: Snapshot schema version. Defaults to the current
    ///     version for newly created local snapshots.
    ///   - identity: Stable identity used as the CloudKit record name.
    ///   - tmdbID: TMDb identifier for the concrete movie, series, or season.
    ///   - parentSeriesID: Parent series TMDb identifier for seasons; `nil` for
    ///     movies and series.
    ///   - seasonNumber: Season number for season entries; `nil` for movies and
    ///     series.
    ///   - entryType: AniShelf entry type, including season context.
    ///   - onDisplay: Whether the entry is currently visible in the user's
    ///     library.
    ///   - dateSaved: Local date the user saved the entry.
    ///   - watchStatus: User tracking status.
    ///   - dateStarted: User-entered start date.
    ///   - dateFinished: User-entered finish date.
    ///   - isDateTrackingEnabled: Whether automatic date suggestions are enabled.
    ///   - score: Optional user score. Values outside AniShelf's valid score
    ///     range are dropped.
    ///   - scoreHasHalf: Adds 0.5 to `score`. Dropped without a score or at 5.
    ///   - favorite: Favorite flag.
    ///   - notes: User notes.
    ///   - episodeNotes: Independently clocked notes for individual episodes.
    ///   - episodeBookmarks: Independently clocked bookmarks and removals for individual episodes.
    ///   - usingCustomPoster: Whether `customPosterPath` should be applied.
    ///   - customPosterPath: User-selected TMDb poster path. Ignored unless
    ///     `usingCustomPoster` is true.
    ///   - episodeProgresses: Per-season episode progress. Entries are
    ///     normalized to one progress value per positive season. Zero values
    ///     are clocked resets, not missing progress.
    ///   - isRewatching: Rewatch marker. Dropped unless `watchStatus` is
    ///     watching.
    ///   - rewatchCount: Completed rewatches. Negative values clamp to zero.
    ///   - libraryUpdatedAt: Clock for membership/display changes.
    ///   - trackingUpdatedAt: Clock for status, date, score, favorite, notes,
    ///     poster, rewatch, and progress changes.
    ///   - categoryIDs: Category memberships. Duplicates are dropped.
    ///   - categoriesUpdatedAt: Clock for category membership changes.
    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        identity: LibraryEntryIdentity,
        tmdbID: Int,
        parentSeriesID: Int?,
        seasonNumber: Int?,
        entryType: AnimeType,
        onDisplay: Bool,
        dateSaved: Date,
        watchStatus: AnimeEntry.WatchStatus,
        dateStarted: Date?,
        dateFinished: Date?,
        isDateTrackingEnabled: Bool,
        score: Int?,
        scoreHasHalf: Bool = false,
        favorite: Bool,
        notes: String,
        episodeNotes: [EpisodeNote] = [],
        episodeBookmarks: [EpisodeBookmark] = [],
        usingCustomPoster: Bool,
        customPosterPath: String?,
        episodeProgresses: [EpisodeProgress],
        isRewatching: Bool = false,
        rewatchCount: Int = 0,
        libraryUpdatedAt: Date?,
        trackingUpdatedAt: Date?,
        categoryIDs: [String] = [],
        categoriesUpdatedAt: Date? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.identity = identity
        self.tmdbID = tmdbID
        self.parentSeriesID = parentSeriesID
        self.seasonNumber = seasonNumber
        self.entryType = entryType
        self.onDisplay = onDisplay
        self.dateSaved = LibrarySyncTimestamp.normalized(dateSaved)
        self.watchStatus = watchStatus
        self.dateStarted = dateStarted.map(LibrarySyncTimestamp.normalized)
        self.dateFinished = dateFinished.map(LibrarySyncTimestamp.normalized)
        self.isDateTrackingEnabled = isDateTrackingEnabled
        let entryScore = EntryScore(whole: score, hasHalf: scoreHasHalf)
        self.score = entryScore?.wholeStars
        self.scoreHasHalf = entryScore?.hasHalf ?? false
        self.favorite = favorite
        self.notes = notes
        self.episodeNotes = EpisodeNote.merged(episodeNotes, [])
        self.episodeBookmarks = EpisodeBookmark.merged(episodeBookmarks, [])
        self.usingCustomPoster = usingCustomPoster
        self.customPosterPath = usingCustomPoster ? TMDbImagePath.storagePath(from: customPosterPath) : nil
        self.episodeProgresses = Self.normalizedEpisodeProgresses(episodeProgresses)
        self.isRewatching = isRewatching && watchStatus == .watching
        self.rewatchCount = max(0, rewatchCount)
        self.libraryUpdatedAt = libraryUpdatedAt.map(LibrarySyncTimestamp.normalized)
        self.trackingUpdatedAt = trackingUpdatedAt.map(LibrarySyncTimestamp.normalized)
        self.categoryIDs = Self.normalizedCategoryIDs(categoryIDs)
        self.categoriesUpdatedAt = categoriesUpdatedAt.map(LibrarySyncTimestamp.normalized)
    }

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        identity: LibraryEntryIdentity,
        tmdbID: Int,
        parentSeriesID: Int?,
        seasonNumber: Int?,
        entryType: AnimeType,
        onDisplay: Bool,
        dateSaved: Date,
        watchStatus: AnimeEntry.WatchStatus,
        dateStarted: Date?,
        dateFinished: Date?,
        isDateTrackingEnabled: Bool,
        score: Int?,
        scoreHasHalf: Bool = false,
        favorite: Bool,
        notes: String,
        episodeNotes: [EpisodeNote] = [],
        episodeBookmarks: [EpisodeBookmark] = [],
        usingCustomPoster: Bool,
        customPosterURL: URL?,
        episodeProgresses: [EpisodeProgress],
        isRewatching: Bool = false,
        rewatchCount: Int = 0,
        libraryUpdatedAt: Date?,
        trackingUpdatedAt: Date?,
        categoryIDs: [String] = [],
        categoriesUpdatedAt: Date? = nil
    ) {
        self.init(
            schemaVersion: schemaVersion,
            identity: identity,
            tmdbID: tmdbID,
            parentSeriesID: parentSeriesID,
            seasonNumber: seasonNumber,
            entryType: entryType,
            onDisplay: onDisplay,
            dateSaved: dateSaved,
            watchStatus: watchStatus,
            dateStarted: dateStarted,
            dateFinished: dateFinished,
            isDateTrackingEnabled: isDateTrackingEnabled,
            score: score,
            scoreHasHalf: scoreHasHalf,
            favorite: favorite,
            notes: notes,
            episodeNotes: episodeNotes,
            episodeBookmarks: episodeBookmarks,
            usingCustomPoster: usingCustomPoster,
            customPosterPath: TMDbImagePath.storagePath(from: customPosterURL),
            episodeProgresses: episodeProgresses,
            isRewatching: isRewatching,
            rewatchCount: rewatchCount,
            libraryUpdatedAt: libraryUpdatedAt,
            trackingUpdatedAt: trackingUpdatedAt,
            categoryIDs: categoryIDs,
            categoriesUpdatedAt: categoriesUpdatedAt
        )
    }

    /// Projects a local `AnimeEntry` into the lean sync model.
    public init(entry: AnimeEntry) {
        self.init(
            identity: entry.libraryIdentity,
            tmdbID: entry.tmdbID,
            parentSeriesID: entry.type.parentSeriesID,
            seasonNumber: entry.type.seasonNumber,
            entryType: entry.type,
            onDisplay: entry.onDisplay,
            dateSaved: entry.dateSaved,
            watchStatus: entry.watchStatus,
            dateStarted: entry.dateStarted,
            dateFinished: entry.dateFinished,
            isDateTrackingEnabled: entry.isDateTrackingEnabled,
            score: entry.score,
            scoreHasHalf: entry.scoreHasHalf,
            favorite: entry.favorite,
            notes: entry.notes,
            episodeNotes: entry.storedEpisodeNotes,
            episodeBookmarks: entry.storedEpisodeBookmarks,
            usingCustomPoster: entry.usingCustomPoster,
            customPosterPath: entry.usingCustomPoster ? entry.customPosterPath : nil,
            episodeProgresses: entry.orderedEpisodeProgresses.map {
                EpisodeProgress(
                    seasonNumber: $0.seasonNumber,
                    watchedThroughEpisode: $0.watchedThroughEpisode,
                    updatedAt: $0.updatedAt
                )
            },
            isRewatching: entry.isRewatching,
            rewatchCount: entry.rewatchCount,
            libraryUpdatedAt: entry.libraryUpdatedAt,
            trackingUpdatedAt: entry.trackingUpdatedAt,
            categoryIDs: entry.categoryIDs,
            categoriesUpdatedAt: entry.categoriesUpdatedAt
        )
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            schemaVersion: try container.decodeIfPresent(Int.self, forKey: .schemaVersion)
                ?? Self.currentSchemaVersion,
            identity: try container.decode(LibraryEntryIdentity.self, forKey: .identity),
            tmdbID: try container.decode(Int.self, forKey: .tmdbID),
            parentSeriesID: try container.decodeIfPresent(Int.self, forKey: .parentSeriesID),
            seasonNumber: try container.decodeIfPresent(Int.self, forKey: .seasonNumber),
            entryType: try container.decode(AnimeType.self, forKey: .entryType),
            onDisplay: try container.decode(Bool.self, forKey: .onDisplay),
            dateSaved: try container.decode(Date.self, forKey: .dateSaved),
            watchStatus: try container.decode(AnimeEntry.WatchStatus.self, forKey: .watchStatus),
            dateStarted: try container.decodeIfPresent(Date.self, forKey: .dateStarted),
            dateFinished: try container.decodeIfPresent(Date.self, forKey: .dateFinished),
            isDateTrackingEnabled: try container.decodeIfPresent(Bool.self, forKey: .isDateTrackingEnabled)
                ?? true,
            score: try container.decodeIfPresent(Int.self, forKey: .score),
            // Persisted JSON keeps the flag whatever its schemaVersion. Only the
            // CloudKit decoder gates it on the record version.
            scoreHasHalf: try container.decodeIfPresent(Bool.self, forKey: .scoreHasHalf) ?? false,
            favorite: try container.decode(Bool.self, forKey: .favorite),
            notes: try container.decode(String.self, forKey: .notes),
            episodeNotes: try container.decodeIfPresent([EpisodeNote].self, forKey: .episodeNotes) ?? [],
            episodeBookmarks: try container.decodeIfPresent([EpisodeBookmark].self, forKey: .episodeBookmarks) ?? [],
            usingCustomPoster: try container.decode(Bool.self, forKey: .usingCustomPoster),
            customPosterPath: try container.decodeIfPresent(String.self, forKey: .customPosterPath)
                ?? TMDbImagePath.storagePath(
                    from: try container.decodeIfPresent(URL.self, forKey: .customPosterURL)
                ),
            episodeProgresses: try container.decodeIfPresent([EpisodeProgress].self, forKey: .episodeProgresses)
                ?? [],
            isRewatching: try container.decodeIfPresent(Bool.self, forKey: .isRewatching) ?? false,
            rewatchCount: try container.decodeIfPresent(Int.self, forKey: .rewatchCount) ?? 0,
            libraryUpdatedAt: try container.decodeIfPresent(Date.self, forKey: .libraryUpdatedAt),
            trackingUpdatedAt: try container.decodeIfPresent(Date.self, forKey: .trackingUpdatedAt),
            categoryIDs: try container.decodeIfPresent([String].self, forKey: .categoryIDs) ?? [],
            categoriesUpdatedAt: try container.decodeIfPresent(Date.self, forKey: .categoriesUpdatedAt)
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(identity, forKey: .identity)
        try container.encode(tmdbID, forKey: .tmdbID)
        try container.encodeIfPresent(parentSeriesID, forKey: .parentSeriesID)
        try container.encodeIfPresent(seasonNumber, forKey: .seasonNumber)
        try container.encode(entryType, forKey: .entryType)
        try container.encode(onDisplay, forKey: .onDisplay)
        try container.encode(dateSaved, forKey: .dateSaved)
        try container.encode(watchStatus, forKey: .watchStatus)
        try container.encodeIfPresent(dateStarted, forKey: .dateStarted)
        try container.encodeIfPresent(dateFinished, forKey: .dateFinished)
        try container.encode(isDateTrackingEnabled, forKey: .isDateTrackingEnabled)
        try container.encodeIfPresent(score, forKey: .score)
        if scoreHasHalf {
            try container.encode(true, forKey: .scoreHasHalf)
        }
        try container.encode(favorite, forKey: .favorite)
        try container.encode(notes, forKey: .notes)
        try container.encode(episodeNotes, forKey: .episodeNotes)
        try container.encode(episodeBookmarks, forKey: .episodeBookmarks)
        try container.encode(usingCustomPoster, forKey: .usingCustomPoster)
        try container.encodeIfPresent(customPosterPath, forKey: .customPosterPath)
        // Write the legacy URL key so old builds whose synthesised decoder reads
        // only `customPosterURL` still recover the user's custom poster selection.
        // Drop this once backward compat with pre-V2.8 is no longer required.
        try container.encodeIfPresent(TMDbImagePath.fullURL(for: customPosterPath), forKey: .customPosterURL)
        try container.encode(episodeProgresses, forKey: .episodeProgresses)
        try container.encode(isRewatching, forKey: .isRewatching)
        try container.encode(rewatchCount, forKey: .rewatchCount)
        try container.encodeIfPresent(libraryUpdatedAt, forKey: .libraryUpdatedAt)
        try container.encodeIfPresent(trackingUpdatedAt, forKey: .trackingUpdatedAt)
        try container.encode(categoryIDs, forKey: .categoryIDs)
        try container.encodeIfPresent(categoriesUpdatedAt, forKey: .categoriesUpdatedAt)
    }

    /// Returns the last-writer-wins merge of two snapshots with the same identity.
    ///
    /// Library membership/display fields follow `libraryUpdatedAt`; tracking
    /// fields follow `trackingUpdatedAt`; category memberships follow
    /// `categoriesUpdatedAt`; episode progress merges per season by progress clock.
    public func merged(with other: LibraryEntrySyncSnapshot) throws -> LibraryEntrySyncSnapshot {
        guard identity == other.identity else {
            throw MergeError.identityMismatch(local: identity, remote: other.identity)
        }

        var merged = normalizedForComparison()
        let candidate = other.normalizedForComparison()
        let takeLibrary = try Self.prefers(
            candidate.libraryUpdatedAt,
            over: merged.libraryUpdatedAt,
            candidateValues: { try Self.canonicalLibraryValues(candidate) },
            existingValues: { try Self.canonicalLibraryValues(merged) }
        )
        if takeLibrary {
            merged.onDisplay = candidate.onDisplay
            merged.dateSaved = candidate.dateSaved
            merged.libraryUpdatedAt = candidate.libraryUpdatedAt
        }

        let takeCategories = try Self.prefers(
            candidate.categoriesUpdatedAt,
            over: merged.categoriesUpdatedAt,
            candidateValues: { try Self.canonicalData(candidate.categoryIDs) },
            existingValues: { try Self.canonicalData(merged.categoryIDs) }
        )
        if takeCategories {
            merged.categoryIDs = candidate.categoryIDs
            merged.categoriesUpdatedAt = candidate.categoriesUpdatedAt
        }

        let takeTracking = try Self.prefers(
            candidate.trackingUpdatedAt,
            over: merged.trackingUpdatedAt,
            candidateValues: { try Self.canonicalTrackingValues(candidate) },
            existingValues: { try Self.canonicalTrackingValues(merged) }
        )
        if takeTracking {
            merged.watchStatus = candidate.watchStatus
            merged.dateStarted = candidate.dateStarted
            merged.dateFinished = candidate.dateFinished
            merged.isDateTrackingEnabled = candidate.isDateTrackingEnabled
            merged.score = candidate.score
            merged.scoreHasHalf = candidate.scoreHasHalf
            merged.favorite = candidate.favorite
            merged.notes = candidate.notes
            merged.usingCustomPoster = candidate.usingCustomPoster
            merged.customPosterPath = candidate.usingCustomPoster ? candidate.customPosterPath : nil
            merged.isRewatching = candidate.isRewatching
            merged.rewatchCount = candidate.rewatchCount
            merged.trackingUpdatedAt = candidate.trackingUpdatedAt
        }

        merged.episodeNotes = EpisodeNote.merged(merged.episodeNotes, candidate.episodeNotes)
        merged.episodeBookmarks = EpisodeBookmark.merged(merged.episodeBookmarks, candidate.episodeBookmarks)
        merged.episodeProgresses = Self.mergedEpisodeProgresses(
            merged.episodeProgresses,
            candidate.episodeProgresses
        )

        return merged
    }

    private static func prefers(
        _ candidateClock: Date?,
        over existingClock: Date?,
        candidateValues: () throws -> Data,
        existingValues: () throws -> Data
    ) throws -> Bool {
        if isNewer(candidateClock, than: existingClock) { return true }
        if isNewer(existingClock, than: candidateClock) { return false }
        return try existingValues().lexicographicallyPrecedes(candidateValues())
    }

    /// Compares the user fields that are written to CloudKit, without the
    /// locally decoded schema version or sub-millisecond Date differences.
    public func hasSameWireState(as other: LibraryEntrySyncSnapshot) -> Bool {
        var lhs = normalizedForComparison()
        var rhs = other.normalizedForComparison()
        lhs.schemaVersion = 0
        rhs.schemaVersion = 0
        return lhs == rhs
    }

    private func normalizedForComparison() -> LibraryEntrySyncSnapshot {
        var copy = self
        copy.dateSaved = LibrarySyncTimestamp.normalized(dateSaved)
        copy.dateStarted = dateStarted.map(LibrarySyncTimestamp.normalized)
        copy.dateFinished = dateFinished.map(LibrarySyncTimestamp.normalized)
        copy.libraryUpdatedAt = libraryUpdatedAt.map(LibrarySyncTimestamp.normalized)
        copy.trackingUpdatedAt = trackingUpdatedAt.map(LibrarySyncTimestamp.normalized)
        copy.categoriesUpdatedAt = categoriesUpdatedAt.map(LibrarySyncTimestamp.normalized)
        copy.episodeNotes = EpisodeNote.merged(episodeNotes, [])
        copy.episodeBookmarks = EpisodeBookmark.merged(episodeBookmarks, [])
        copy.episodeProgresses = episodeProgresses.map {
            .init(
                seasonNumber: $0.seasonNumber,
                watchedThroughEpisode: $0.watchedThroughEpisode,
                updatedAt: LibrarySyncTimestamp.normalized($0.updatedAt)
            )
        }
        return copy
    }

    private static func canonicalLibraryValues(_ snapshot: LibraryEntrySyncSnapshot) throws -> Data {
        try canonicalData(LibraryValues(onDisplay: snapshot.onDisplay, dateSaved: snapshot.dateSaved))
    }

    private static func canonicalTrackingValues(_ snapshot: LibraryEntrySyncSnapshot) throws -> Data {
        try canonicalData(
            TrackingValues(
                watchStatus: snapshot.watchStatus,
                dateStarted: snapshot.dateStarted,
                dateFinished: snapshot.dateFinished,
                isDateTrackingEnabled: snapshot.isDateTrackingEnabled,
                score: snapshot.score,
                // Omitted unless true, so whole-score payloads match older builds.
                scoreHasHalf: snapshot.scoreHasHalf ? true : nil,
                favorite: snapshot.favorite,
                notes: snapshot.notes,
                usingCustomPoster: snapshot.usingCustomPoster,
                customPosterPath: snapshot.customPosterPath,
                isRewatching: snapshot.isRewatching,
                rewatchCount: snapshot.rewatchCount
            )
        )
    }

    private static func canonicalData<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }

    private struct LibraryValues: Encodable {
        var onDisplay: Bool
        var dateSaved: Date
    }

    private struct TrackingValues: Encodable {
        var watchStatus: AnimeEntry.WatchStatus
        var dateStarted: Date?
        var dateFinished: Date?
        var isDateTrackingEnabled: Bool
        var score: Int?
        var scoreHasHalf: Bool?
        var favorite: Bool
        var notes: String
        var usingCustomPoster: Bool
        var customPosterPath: String?
        var isRewatching: Bool
        var rewatchCount: Int
    }

    /// Drops empty and duplicate IDs while keeping first-seen order.
    private static func normalizedCategoryIDs(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        return ids.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    fileprivate static func isNewer(_ candidate: Date?, than existing: Date?) -> Bool {
        guard let candidate else { return false }
        guard let existing else { return true }
        return candidate > existing
    }

    /// Merges progress from both snapshots one season at a time.
    ///
    /// Each season keeps the newest progress clock, with the higher episode
    /// number winning when two updates have the same timestamp.
    private static func mergedEpisodeProgresses(
        _ lhs: [EpisodeProgress],
        _ rhs: [EpisodeProgress]
    ) -> [EpisodeProgress] {
        var progressBySeason: [Int: EpisodeProgress] = [:]
        for progress in lhs {
            if let existing = progressBySeason[progress.seasonNumber] {
                progressBySeason[progress.seasonNumber] = newerEpisodeProgress(existing, progress)
            } else {
                progressBySeason[progress.seasonNumber] = progress
            }
        }

        for progress in rhs {
            if let existing = progressBySeason[progress.seasonNumber] {
                progressBySeason[progress.seasonNumber] = newerEpisodeProgress(existing, progress)
            } else {
                progressBySeason[progress.seasonNumber] = progress
            }
        }

        return normalizedEpisodeProgresses(Array(progressBySeason.values))
    }

    /// Chooses the progress value that should win for a single season.
    private static func newerEpisodeProgress(
        _ lhs: EpisodeProgress,
        _ rhs: EpisodeProgress
    ) -> EpisodeProgress {
        if lhs.updatedAt == rhs.updatedAt {
            return lhs.watchedThroughEpisode >= rhs.watchedThroughEpisode ? lhs : rhs
        }
        return lhs.updatedAt > rhs.updatedAt ? lhs : rhs
    }

    /// Drops invalid seasons and returns one sorted value per season.
    ///
    /// Zero progress is kept so a reset can win against older progress.
    private static func normalizedEpisodeProgresses(
        _ progresses: [EpisodeProgress]
    ) -> [EpisodeProgress] {
        let normalized = progresses.map {
            EpisodeProgress(
                seasonNumber: $0.seasonNumber,
                watchedThroughEpisode: $0.watchedThroughEpisode,
                updatedAt: LibrarySyncTimestamp.normalized($0.updatedAt)
            )
        }
        return Dictionary(
            grouping: normalized.filter { $0.seasonNumber > 0 },
            by: \.seasonNumber
        )
        .values
        .compactMap { seasonProgresses in
            seasonProgresses.max { lhs, rhs in
                if lhs.updatedAt == rhs.updatedAt {
                    return lhs.watchedThroughEpisode < rhs.watchedThroughEpisode
                }
                return lhs.updatedAt < rhs.updatedAt
            }
        }
        .sorted { lhs, rhs in
            if lhs.seasonNumber == rhs.seasonNumber {
                return lhs.updatedAt > rhs.updatedAt
            }
            return lhs.seasonNumber < rhs.seasonNumber
        }
    }
}

extension AnimeEntry {
    /// Applies a merged remote snapshot to an existing local entry.
    ///
    /// This method respects the snapshot clocks instead of blindly overwriting
    /// local state.
    ///
    /// - Parameters:
    ///   - snapshot: Remote or merged snapshot for the same sync identity.
    ///   - now: Reserved clock injection point for callers/tests. Episode
    ///     progress application uses each progress value's own `updatedAt`.
    /// - Throws: `MergeError.identityMismatch` when the snapshot targets a
    ///   different sync identity.
    public func applySyncSnapshot(_ snapshot: LibraryEntrySyncSnapshot, now: Date = .now) throws {
        guard libraryIdentity == snapshot.identity else {
            throw LibraryEntrySyncSnapshot.MergeError.identityMismatch(
                local: libraryIdentity,
                remote: snapshot.identity
            )
        }

        // Re-merge against the current row. Hydration can suspend an import
        // after its first merge, while the user continues editing this entry.
        let merged = try LibraryEntrySyncSnapshot(entry: self).merged(with: snapshot)
        onDisplay = merged.onDisplay
        dateSaved = merged.dateSaved
        libraryUpdatedAt = merged.libraryUpdatedAt
        watchStatus = merged.watchStatus
        dateStarted = merged.dateStarted
        dateFinished = merged.dateFinished
        isDateTrackingEnabled = merged.isDateTrackingEnabled
        setEntryScore(merged.entryScore)
        favorite = merged.favorite
        notes = merged.notes
        storedEpisodeNotes = merged.episodeNotes
        storedEpisodeBookmarks = merged.episodeBookmarks
        let wasUsingCustomPoster = usingCustomPoster
        usingCustomPoster = merged.usingCustomPoster
        if merged.usingCustomPoster {
            customPosterPath = merged.customPosterPath
        } else if wasUsingCustomPoster {
            customPosterPath = nil
        }
        isRewatching = merged.isRewatching
        rewatchCount = merged.rewatchCount
        trackingUpdatedAt = merged.trackingUpdatedAt
        categoryIDs = merged.categoryIDs
        categoriesUpdatedAt = merged.categoriesUpdatedAt
        applySyncEpisodeProgresses(merged.episodeProgresses, now: now)
    }

    /// Applies a remote snapshot to a newly hydrated local entry.
    ///
    /// Use this when the app had to recreate a missing entry from TMDb metadata
    /// before applying user-owned sync fields. Unlike `applySyncSnapshot`, this
    /// seeds all snapshot fields because there is no meaningful local user state
    /// to preserve.
    ///
    /// - Parameters:
    ///   - snapshot: Remote snapshot used to initialize the entry.
    ///   - now: Reserved clock injection point for callers/tests. Episode
    ///     progress application uses each progress value's own `updatedAt`.
    /// - Throws: `MergeError.identityMismatch` when the snapshot targets a
    ///   different sync identity.
    public func applyInitialSyncSnapshot(_ snapshot: LibraryEntrySyncSnapshot, now: Date = .now) throws {
        guard libraryIdentity == snapshot.identity else {
            throw LibraryEntrySyncSnapshot.MergeError.identityMismatch(
                local: libraryIdentity,
                remote: snapshot.identity
            )
        }

        onDisplay = snapshot.onDisplay
        dateSaved = snapshot.dateSaved
        libraryUpdatedAt = snapshot.libraryUpdatedAt
        watchStatus = snapshot.watchStatus
        dateStarted = snapshot.dateStarted
        dateFinished = snapshot.dateFinished
        isDateTrackingEnabled = snapshot.isDateTrackingEnabled
        setEntryScore(snapshot.entryScore)
        favorite = snapshot.favorite
        notes = snapshot.notes
        storedEpisodeNotes = snapshot.episodeNotes
        storedEpisodeBookmarks = snapshot.episodeBookmarks
        usingCustomPoster = snapshot.usingCustomPoster
        if snapshot.usingCustomPoster {
            customPosterPath = snapshot.customPosterPath
        }
        isRewatching = snapshot.isRewatching
        rewatchCount = snapshot.rewatchCount
        trackingUpdatedAt = snapshot.trackingUpdatedAt
        categoryIDs = snapshot.categoryIDs
        categoriesUpdatedAt = snapshot.categoriesUpdatedAt

        applySyncEpisodeProgresses(snapshot.episodeProgresses, now: now)
    }

    /// Applies a delete tombstone when it is newer than local user-state clocks.
    ///
    /// Delete sync hides the entry rather than removing the local row, preserving
    /// enough local metadata for later rehydration and conflict resolution.
    public func applySyncTombstone(_ tombstone: LibraryEntrySyncTombstone) throws {
        guard libraryIdentity == tombstone.identity else {
            throw LibraryEntrySyncSnapshot.MergeError.identityMismatch(
                local: libraryIdentity,
                remote: tombstone.identity
            )
        }
        applySyncTombstone(deletedAt: tombstone.deletedAt)
    }

    /// Applies a delete tombstone when it is newer than local user-state clocks.
    ///
    /// Delete sync hides the entry rather than removing the local row, preserving
    /// enough local metadata for later rehydration and conflict resolution.
    private func applySyncTombstone(deletedAt: Date) {
        if let latestLocalClock = [
            dateSaved, libraryUpdatedAt, trackingUpdatedAt, categoriesUpdatedAt,
            episodeProgresses.map(\.updatedAt).max(),
            storedEpisodeNotes.map(\.updatedAt).max()
        ]
        .compactMap(\.self)
        .max() {
            guard
                LibrarySyncTimestamp.milliseconds(deletedAt)
                    > LibrarySyncTimestamp.milliseconds(latestLocalClock)
            else { return }
        }
        onDisplay = false
    }

    /// Applies per-season progress without regressing local progress.
    ///
    /// A remote progress value must have a newer timestamp, or the same
    /// timestamp with a higher episode count, before it updates the entry.
    private func applySyncEpisodeProgresses(
        _ progresses: [LibraryEntrySyncSnapshot.EpisodeProgress],
        now: Date
    ) {
        for progress in progresses {
            if let localProgress = episodeProgress(forSeason: progress.seasonNumber) {
                guard
                    LibrarySyncTimestamp.milliseconds(progress.updatedAt)
                        > LibrarySyncTimestamp.milliseconds(localProgress.updatedAt)
                        || (LibrarySyncTimestamp.milliseconds(progress.updatedAt)
                            == LibrarySyncTimestamp.milliseconds(localProgress.updatedAt)
                            && progress.watchedThroughEpisode > localProgress.watchedThroughEpisode)
                else {
                    continue
                }
            }
            applyEpisodeProgressSnapshot(
                seasonNumber: progress.seasonNumber,
                watchedThroughEpisode: progress.watchedThroughEpisode,
                updatedAt: progress.updatedAt
            )
        }
    }
}

extension LibraryEntrySyncSnapshot {
    /// The full score, including the half star.
    public var entryScore: EntryScore? {
        EntryScore(whole: score, hasHalf: scoreHasHalf)
    }
}
