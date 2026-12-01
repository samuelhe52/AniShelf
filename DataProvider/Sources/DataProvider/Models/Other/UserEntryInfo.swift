//
//  UserEntryInfo.swift
//  MyAnimeList
//
//  Created by Samuel He on 2025/7/15.
//

import Foundation

/// Stores user-specific information about an entry.
public struct UserEntryInfo: Equatable, Codable {
    public struct EpisodeProgressSnapshot: Equatable, Codable {
        public var seasonNumber: Int
        public var watchedThroughEpisode: Int
        public var updatedAt: Date

        public init(
            seasonNumber: Int,
            watchedThroughEpisode: Int,
            updatedAt: Date = .now
        ) {
            self.seasonNumber = seasonNumber
            self.watchedThroughEpisode = max(0, watchedThroughEpisode)
            self.updatedAt = updatedAt
        }
    }

    /// User's watch status for this entry.
    public var watchStatus: AnimeEntry.WatchStatus

    /// Date started watching.
    public var dateStarted: Date?

    /// Date marked finished.
    public var dateFinished: Date?

    /// Whether date controls are shown for this entry.
    public var isDateTrackingEnabled: Bool

    /// User's optional whole-star score for this entry.
    public var score: Int?

    /// Adds 0.5 to ``score``.
    ///
    /// Always false when ``score`` is nil or 5.
    public var scoreHasHalf: Bool

    /// The full score, including the half star.
    public var entryScore: EntryScore? {
        EntryScore(whole: score, hasHalf: scoreHasHalf)
    }

    /// Whether the entry is marked as favorite.
    public var favorite: Bool

    /// Notes for this entry.
    public var notes: String
    public var episodeNotes: [EpisodeNote]
    public var episodeBookmarks: [EpisodeBookmark]

    /// Whether the entry is using a custom poster image.
    public var usingCustomPoster: Bool

    /// The custom poster path when ``usingCustomPoster`` is true.
    public var customPosterPath: String?

    /// Episode progress grouped by season/special partition.
    public var episodeProgresses: [EpisodeProgressSnapshot]

    /// Whether the current watch is a rewatch.
    ///
    /// Only meaningful while watching.
    public var isRewatching: Bool

    /// Number of completed rewatches, excluding the first viewing.
    public var rewatchCount: Int

    private init(
        watchStatus: AnimeEntry.WatchStatus,
        dateStarted: Date? = nil,
        dateFinished: Date? = nil,
        isDateTrackingEnabled: Bool = true,
        score: Int? = nil,
        scoreHasHalf: Bool = false,
        favorite: Bool,
        notes: String,
        episodeNotes: [EpisodeNote] = [],
        episodeBookmarks: [EpisodeBookmark] = [],
        usingCustomPoster: Bool,
        customPosterPath: String? = nil,
        episodeProgresses: [EpisodeProgressSnapshot] = [],
        isRewatching: Bool = false,
        rewatchCount: Int = 0
    ) {
        self.watchStatus = watchStatus
        self.dateStarted = dateStarted
        self.dateFinished = dateFinished
        self.isDateTrackingEnabled = isDateTrackingEnabled
        let entryScore = EntryScore(whole: score, hasHalf: scoreHasHalf)
        self.score = entryScore?.wholeStars
        self.scoreHasHalf = entryScore?.hasHalf ?? false
        self.favorite = favorite
        self.notes = notes
        self.episodeNotes = EpisodeNote.merged(episodeNotes, [])
        self.episodeBookmarks = EpisodeBookmark.merged(episodeBookmarks, [])
        self.customPosterPath = usingCustomPoster ? customPosterPath : nil
        self.usingCustomPoster = self.customPosterPath != nil
        self.episodeProgresses = Self.normalizedEpisodeProgresses(episodeProgresses)
        self.isRewatching = isRewatching && watchStatus == .watching
        self.rewatchCount = max(0, rewatchCount)
    }

    public init(from entry: AnimeEntry) {
        self.watchStatus = entry.watchStatus
        self.dateStarted = entry.dateStarted
        self.dateFinished = entry.dateFinished
        self.isDateTrackingEnabled = entry.isDateTrackingEnabled
        let entryScore = entry.entryScore
        self.score = entryScore?.wholeStars
        self.scoreHasHalf = entryScore?.hasHalf ?? false
        self.favorite = entry.favorite
        self.notes = entry.notes
        self.episodeNotes = entry.episodeNotes
        self.episodeBookmarks = entry.episodeBookmarks
        customPosterPath = entry.usingCustomPoster ? entry.customPosterPath : nil
        usingCustomPoster = customPosterPath != nil
        self.episodeProgresses = Self.normalizedEpisodeProgresses(
            entry.orderedEpisodeProgresses.map {
                EpisodeProgressSnapshot(
                    seasonNumber: $0.seasonNumber,
                    watchedThroughEpisode: $0.watchedThroughEpisode,
                    updatedAt: $0.updatedAt
                )
            }
        )
        self.isRewatching = entry.isRewatching && entry.watchStatus == .watching
        self.rewatchCount = max(0, entry.rewatchCount)
    }

    /// Whether this user info is "empty", i.e. has no meaningful user data.
    public var isEmpty: Bool {
        watchStatus == .planToWatch && dateStarted == nil && dateFinished == nil
            && isDateTrackingEnabled
            && episodeNotes.allSatisfy(\.isEmpty)
            && !episodeBookmarks.contains(where: \.isBookmarked)
            && score == nil && favorite == false && notes.isEmpty && usingCustomPoster == false
            && episodeProgresses.allSatisfy { $0.watchedThroughEpisode == 0 }
            && !isRewatching && rewatchCount == 0
    }

    private enum CodingKeys: String, CodingKey {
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
        case episodeProgresses
        case isRewatching
        case rewatchCount
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            watchStatus: try container.decode(AnimeEntry.WatchStatus.self, forKey: .watchStatus),
            dateStarted: try container.decodeIfPresent(Date.self, forKey: .dateStarted),
            dateFinished: try container.decodeIfPresent(Date.self, forKey: .dateFinished),
            isDateTrackingEnabled: try container.decodeIfPresent(Bool.self, forKey: .isDateTrackingEnabled) ?? true,
            score: try container.decodeIfPresent(Int.self, forKey: .score),
            scoreHasHalf: try container.decodeIfPresent(Bool.self, forKey: .scoreHasHalf) ?? false,
            favorite: try container.decode(Bool.self, forKey: .favorite),
            notes: try container.decode(String.self, forKey: .notes),
            episodeNotes: try container.decodeIfPresent([EpisodeNote].self, forKey: .episodeNotes) ?? [],
            episodeBookmarks: try container.decodeIfPresent([EpisodeBookmark].self, forKey: .episodeBookmarks) ?? [],
            usingCustomPoster: try container.decode(Bool.self, forKey: .usingCustomPoster),
            customPosterPath: try container.decodeIfPresent(String.self, forKey: .customPosterPath),
            episodeProgresses: try container.decodeIfPresent(
                [EpisodeProgressSnapshot].self,
                forKey: .episodeProgresses
            ) ?? [],
            isRewatching: try container.decodeIfPresent(Bool.self, forKey: .isRewatching) ?? false,
            rewatchCount: try container.decodeIfPresent(Int.self, forKey: .rewatchCount) ?? 0
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        let normalizedScore = entryScore
        try container.encode(watchStatus, forKey: .watchStatus)
        try container.encodeIfPresent(dateStarted, forKey: .dateStarted)
        try container.encodeIfPresent(dateFinished, forKey: .dateFinished)
        try container.encode(isDateTrackingEnabled, forKey: .isDateTrackingEnabled)
        try container.encodeIfPresent(normalizedScore?.wholeStars, forKey: .score)
        // Whole scores keep the payload older builds already read.
        if normalizedScore?.hasHalf == true {
            try container.encode(true, forKey: .scoreHasHalf)
        }
        try container.encode(favorite, forKey: .favorite)
        try container.encode(notes, forKey: .notes)
        try container.encode(episodeNotes, forKey: .episodeNotes)
        try container.encode(episodeBookmarks, forKey: .episodeBookmarks)
        try container.encode(usingCustomPoster, forKey: .usingCustomPoster)
        try container.encodeIfPresent(customPosterPath, forKey: .customPosterPath)
        try container.encode(episodeProgresses, forKey: .episodeProgresses)
        try container.encode(isRewatching, forKey: .isRewatching)
        try container.encode(rewatchCount, forKey: .rewatchCount)
    }

    fileprivate static func normalizedEpisodeProgresses(
        _ episodeProgresses: [EpisodeProgressSnapshot]
    ) -> [EpisodeProgressSnapshot] {
        Dictionary(
            grouping: episodeProgresses.filter {
                $0.seasonNumber > 0
            },
            by: \.seasonNumber
        )
        .values
        .compactMap { progresses in
            progresses.max { lhs, rhs in
                if lhs.updatedAt == rhs.updatedAt {
                    return lhs.watchedThroughEpisode < rhs.watchedThroughEpisode
                }
                return lhs.updatedAt < rhs.updatedAt
            }
        }
        .sorted { lhs, rhs in
            let lhsKey = lhs.seasonNumber == 0 ? Int.max : lhs.seasonNumber
            let rhsKey = rhs.seasonNumber == 0 ? Int.max : rhs.seasonNumber
            if lhsKey == rhsKey {
                return lhs.updatedAt > rhs.updatedAt
            }
            return lhsKey < rhsKey
        }
    }

    public func isSemanticallyEquivalent(to other: UserEntryInfo) -> Bool {
        watchStatus == other.watchStatus
            && dateStarted == other.dateStarted
            && dateFinished == other.dateFinished
            && isDateTrackingEnabled == other.isDateTrackingEnabled
            && entryScore == other.entryScore
            && favorite == other.favorite
            && notes == other.notes
            && episodeNotes.filter { !$0.isEmpty }.map { EpisodeNoteValue($0) }
                == other.episodeNotes.filter { !$0.isEmpty }.map { EpisodeNoteValue($0) }
            && episodeBookmarks.filter(\.isBookmarked).map(\.anchor)
                == other.episodeBookmarks.filter(\.isBookmarked).map(\.anchor)
            && usingCustomPoster == other.usingCustomPoster
            && customPosterPath == other.customPosterPath
            && semanticEpisodeProgresses == other.semanticEpisodeProgresses
            && isRewatching == other.isRewatching
            && rewatchCount == other.rewatchCount
    }

    private struct EpisodeNoteValue: Equatable {
        let anchor: EpisodeNoteAnchor
        let text: String
        init(_ note: EpisodeNote) {
            anchor = note.anchor
            text = note.text
        }
    }

    /// Zero progress is a sync reset marker; to the user it reads the same as no progress.
    private var semanticEpisodeProgresses: [EpisodeProgressValue] {
        episodeProgresses
            .filter { $0.watchedThroughEpisode > 0 }
            .map(EpisodeProgressValue.init)
    }

    private struct EpisodeProgressValue: Equatable {
        let seasonNumber: Int
        let watchedThroughEpisode: Int

        init(_ snapshot: EpisodeProgressSnapshot) {
            seasonNumber = snapshot.seasonNumber
            watchedThroughEpisode = snapshot.watchedThroughEpisode
        }
    }
}

extension AnimeEntry.WatchStatus: CustomStringConvertible {
    public var description: String {
        switch self {
        case .planToWatch: return "Planned"
        case .watching: return "Watching"
        case .watched: return "Watched"
        case .dropped: return "Dropped"
        }
    }
}

extension UserEntryInfo: CustomStringConvertible {
    public var description: String {
        """
        Status: \(watchStatus)
        Started: \(dateStarted?.description ?? "N/A")
        Finished: \(dateFinished?.description ?? "N/A")
        Track Dates: \(isDateTrackingEnabled)
        Score: \(entryScore.map(\.exportString) ?? "No score")
        Favorite: \(favorite)
        Notes: \(notes)
        Custom Poster: \(usingCustomPoster)
        Episode Progress: \(Self.episodeProgressDescription(episodeProgresses))
        Rewatching: \(isRewatching)
        Rewatch Count: \(rewatchCount)
        Episode Notes: \(Self.episodeNotesDescription(episodeNotes))
        Bookmarked Episodes: \(bookmarkedEpisodesDescription)
        """
    }

    private var bookmarkedEpisodesDescription: String {
        let bookmarks = episodeBookmarks.filter(\.isBookmarked).map(\.anchor.plainTextLabel)
        return bookmarks.isEmpty ? "None" : bookmarks.joined(separator: ", ")
    }

    private static func episodeNotesDescription(_ episodeNotes: [EpisodeNote]) -> String {
        let notes = episodeNotes.filter { !$0.isEmpty }
        guard !notes.isEmpty else { return "None" }
        return notes.map { "\n\($0.anchor.plainTextLabel): \($0.text)" }.joined()
    }

    private static func episodeProgressDescription(
        _ episodeProgresses: [EpisodeProgressSnapshot]
    ) -> String {
        guard !episodeProgresses.isEmpty else { return "None" }
        return
            episodeProgresses
            .map { progress in
                let prefix = progress.seasonNumber == 0 ? "SP" : "S\(progress.seasonNumber)"
                return "\(prefix): \(progress.watchedThroughEpisode)"
            }
            .joined(separator: ", ")
    }
}

/// Millisecond sync timestamps stay stable across CloudKit Date round trips.
public enum LibrarySyncTimestamp {
    public static func milliseconds(_ date: Date) -> Int64 {
        // The small bias keeps a Date rebuilt from an exact millisecond from
        // falling into the preceding tick because of Double representation.
        Int64((date.timeIntervalSince1970 * 1_000 + 0.001).rounded(.down))
    }

    public static func normalized(_ date: Date) -> Date {
        Date(timeIntervalSince1970: Double(milliseconds(date)) / 1_000)
    }

    public static func next(_ proposed: Date, after previous: Date?) -> Date {
        let proposedMilliseconds = milliseconds(proposed)
        let nextMilliseconds =
            previous.map { max(proposedMilliseconds, milliseconds($0) + 1) }
            ?? proposedMilliseconds
        return Date(timeIntervalSince1970: Double(nextMilliseconds) / 1_000)
    }
}

extension AnimeEntry {
    public static let validScoreRange = 1...5

    /// Advances the library-domain sync clock without touching tracking state.
    public func markLibraryModified(at date: Date = .now) {
        libraryUpdatedAt = LibrarySyncTimestamp.next(date, after: libraryUpdatedAt)
    }

    /// Advances the tracking-domain sync clock without mutating user fields.
    public func markTrackingModified(at date: Date = .now) {
        trackingUpdatedAt = LibrarySyncTimestamp.next(date, after: trackingUpdatedAt)
    }

    /// Seeds the library-domain sync clock for a newly saved entry.
    public func markCreatedForLibrary(at date: Date = .now) {
        libraryUpdatedAt = LibrarySyncTimestamp.next(date, after: libraryUpdatedAt)
    }

    /// Low-level display setter that does not advance `libraryUpdatedAt`.
    public func setDisplayState(_ isOnDisplay: Bool) {
        onDisplay = isOnDisplay
    }

    /// User-facing display toggle that also advances `libraryUpdatedAt`.
    public func updateDisplayState(_ isOnDisplay: Bool, at date: Date = .now) {
        setDisplayState(isOnDisplay)
        markLibraryModified(at: date)
    }

    /// Low-level setter that does not advance `trackingUpdatedAt`.
    ///
    /// Use `updateDateTrackingEnabled(_:at:)` for user actions that should
    /// participate in sync conflict resolution.
    public func setDateTrackingEnabled(_ isEnabled: Bool) {
        isDateTrackingEnabled = isEnabled
    }

    @discardableResult
    public func updateDateTrackingEnabled(_ isEnabled: Bool, at date: Date = .now) -> Bool {
        guard isDateTrackingEnabled != isEnabled else { return false }
        setDateTrackingEnabled(isEnabled)
        markTrackingModified(at: date)
        return true
    }

    /// Low-level setter that does not advance `trackingUpdatedAt`.
    ///
    /// Use `updateWatchStatus(_:at:)` for user actions that should participate
    /// in sync conflict resolution.
    public func setWatchStatus(_ status: WatchStatus) {
        watchStatus = status
        if status != .watching {
            isRewatching = false
        }
    }

    /// Changes the status for a user action.
    ///
    /// Finishing a marked rewatch counts one more completed rewatch. Leaving
    /// Watching for any other status clears the rewatch marker without counting.
    @discardableResult
    public func updateWatchStatus(_ status: WatchStatus, at date: Date = .now) -> Bool {
        guard watchStatus != status else { return false }
        if isRewatching && status == .watched {
            rewatchCount += 1
        }
        setWatchStatus(status)
        markTrackingModified(at: date)
        return true
    }

    /// Marks or unmarks the current watch as a rewatch.
    ///
    /// Only applies while watching.
    @discardableResult
    public func updateRewatching(_ isRewatching: Bool, at date: Date = .now) -> Bool {
        let resolved = isRewatching && watchStatus == .watching
        guard self.isRewatching != resolved else { return false }
        self.isRewatching = resolved
        markTrackingModified(at: date)
        return true
    }

    /// Marks a watching entry as a rewatch and clears its episode progress so
    /// the rewatch is tracked from the first episode.
    @discardableResult
    public func startRewatch(at date: Date = .now) -> Bool {
        guard watchStatus == .watching else { return false }
        var changed = updateRewatching(true, at: date)
        for seasonNumber in Set(episodeProgresses.map(\.seasonNumber)) {
            changed = updateEpisodeProgress(seasonNumber: seasonNumber, watchedThroughEpisode: 0, at: date) || changed
        }
        return changed
    }

    @discardableResult
    public func updateRewatchCount(_ count: Int, at date: Date = .now) -> Bool {
        let resolved = max(0, count)
        guard rewatchCount != resolved else { return false }
        rewatchCount = resolved
        markTrackingModified(at: date)
        return true
    }

    /// The full score, including the half star.
    public var entryScore: EntryScore? {
        EntryScore(whole: score, hasHalf: scoreHasHalf)
    }

    /// Low-level setter for a whole score that does not advance `trackingUpdatedAt`.
    ///
    /// Clears any half star. Out-of-range values clear the score.
    public func setScore(_ score: Int?) {
        setEntryScore(EntryScore(whole: score))
    }

    /// Low-level setter that writes both stored score fields without advancing
    /// `trackingUpdatedAt`.
    ///
    /// Use `updateEntryScore(_:at:)` for user actions that should participate in
    /// sync conflict resolution.
    public func setEntryScore(_ score: EntryScore?) {
        self.score = score?.wholeStars
        scoreHasHalf = score?.hasHalf ?? false
    }

    /// Sets a whole score for a user action.
    ///
    /// Clears any half star.
    @discardableResult
    public func updateScore(_ score: Int?, at date: Date = .now) -> Bool {
        updateEntryScore(EntryScore(whole: score), at: date)
    }

    /// Sets the score for a user action and advances `trackingUpdatedAt` when the
    /// whole stars or the half star change.
    @discardableResult
    public func updateEntryScore(_ score: EntryScore?, at date: Date = .now) -> Bool {
        guard entryScore != score else { return false }
        setEntryScore(score)
        markTrackingModified(at: date)
        return true
    }

    @discardableResult
    public func updateFavorite(_ isFavorite: Bool, at date: Date = .now) -> Bool {
        guard favorite != isFavorite else { return false }
        favorite = isFavorite
        markTrackingModified(at: date)
        return true
    }

    public func toggleFavorite(at date: Date = .now) {
        updateFavorite(!favorite, at: date)
    }

    /// Adds or removes one category and advances `categoriesUpdatedAt`.
    ///
    /// Pass `knownCategoryIDs` to drop IDs of deleted categories in the same write;
    /// category deletion leaves those IDs on entries instead of rewriting every entry.
    @discardableResult
    public func updateCategoryMembership(
        _ categoryID: String,
        isMember: Bool,
        knownCategoryIDs: Set<String>? = nil,
        at date: Date = .now
    ) -> Bool {
        var ids = categoryIDs
        if let knownCategoryIDs {
            ids.removeAll { !knownCategoryIDs.contains($0) }
        }
        if isMember {
            if !ids.contains(categoryID) { ids.append(categoryID) }
        } else {
            ids.removeAll { $0 == categoryID }
        }
        guard ids != categoryIDs else { return false }
        categoryIDs = ids
        categoriesUpdatedAt = LibrarySyncTimestamp.next(date, after: categoriesUpdatedAt)
        return true
    }

    /// Replaces all category memberships and advances `categoriesUpdatedAt`.
    ///
    /// Use when another entry's memberships carry over, such as during series/season conversion.
    @discardableResult
    public func updateCategoryIDs(_ ids: [String], at date: Date = .now) -> Bool {
        guard ids != categoryIDs else { return false }
        categoryIDs = ids
        categoriesUpdatedAt = LibrarySyncTimestamp.next(date, after: categoriesUpdatedAt)
        return true
    }

    @discardableResult
    public func updateNotes(_ notes: String, at date: Date = .now) -> Bool {
        guard self.notes != notes else { return false }
        self.notes = notes
        markTrackingModified(at: date)
        return true
    }

    @discardableResult
    public func updateDateStarted(_ dateStarted: Date?, at date: Date = .now) -> Bool {
        guard self.dateStarted != dateStarted else { return false }
        self.dateStarted = dateStarted
        markTrackingModified(at: date)
        return true
    }

    @discardableResult
    public func updateDateFinished(_ dateFinished: Date?, at date: Date = .now) -> Bool {
        guard self.dateFinished != dateFinished else { return false }
        self.dateFinished = dateFinished
        markTrackingModified(at: date)
        return true
    }

    @discardableResult
    public func updateCustomPosterURL(_ posterURL: URL?, at date: Date = .now) -> Bool {
        let posterPath = TMDbImagePath.storagePath(from: posterURL)
        guard usingCustomPoster != true || customPosterPath != posterPath else { return false }
        usingCustomPoster = true
        customPosterPath = posterPath
        markTrackingModified(at: date)
        return true
    }

    /// Rebuilds tracking and notes without advancing top-level clocks.
    ///
    /// Episode bookmarks have their own per-anchor replay and are left unchanged.
    /// This is for replay-style flows such as restoring previous edits,
    /// importing a `UserEntryInfo` snapshot, or other callers that already own
    /// their clock semantics. For user actions, prefer
    /// `updateUserInfoFromUserAction(_:at:)`.
    public func updateUserInfo(from userInfo: UserEntryInfo) {
        watchStatus = userInfo.watchStatus
        dateStarted = userInfo.dateStarted
        dateFinished = userInfo.dateFinished
        isDateTrackingEnabled = userInfo.isDateTrackingEnabled
        setEntryScore(userInfo.entryScore)
        favorite = userInfo.favorite
        notes = userInfo.notes
        restoreEpisodeNotes(userInfo.episodeNotes)
        customPosterPath = userInfo.usingCustomPoster ? userInfo.customPosterPath : nil
        usingCustomPoster = customPosterPath != nil
        isRewatching = userInfo.isRewatching && userInfo.watchStatus == .watching
        rewatchCount = max(0, userInfo.rewatchCount)
        episodeProgresses.forEach { modelContext?.delete($0) }
        episodeProgresses.removeAll()
        for progress in filteredEpisodeProgresses(from: userInfo) {
            applyEpisodeProgressSnapshot(
                seasonNumber: progress.seasonNumber,
                watchedThroughEpisode: progress.watchedThroughEpisode,
                updatedAt: progress.updatedAt
            )
        }
    }

    /// Rebuilds tracking and notes and advances `trackingUpdatedAt`.
    public func updateUserInfoFromUserAction(_ userInfo: UserEntryInfo, at date: Date = .now) {
        updateUserInfo(from: userInfo)
        markTrackingModified(at: date)
    }

    private func filteredEpisodeProgresses(from userInfo: UserEntryInfo) -> [UserEntryInfo.EpisodeProgressSnapshot] {
        switch type {
        case .movie:
            return []
        case .series:
            return userInfo.episodeProgresses.filter { $0.seasonNumber > 0 }
        case .season(let seasonNumber, _):
            guard seasonNumber > 0 else { return [] }
            return userInfo.episodeProgresses.filter { $0.seasonNumber == seasonNumber }
        }
    }
}
