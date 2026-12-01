//
//  AnimeEntryV2_8_5.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/10/26.
//

import Foundation
import SwiftData

extension SchemaV2_8_5 {
    @Model
    public final class AnimeEntry {
        public var name: String
        public var nameTranslations: [String: String] = [:]
        public var overview: String?
        public var overviewTranslations: [String: String] = [:]
        public var onAirDate: Date?
        public var type: AnimeType
        public var linkToDetails: URL?
        public var posterPath: String?
        public var backdropPath: String?
        public var customPosterPath: String?
        public var tmdbID: Int
        public var originalLanguageCode: String?

        @Relationship(deleteRule: .cascade, inverse: \SchemaV2_8_5.AnimeEntryDetail.entry)
        public var detail: SchemaV2_8_5.AnimeEntryDetail?

        public var parentSeriesEntry: SchemaV2_8_5.AnimeEntry? = nil

        @Relationship(inverse: \SchemaV2_8_5.AnimeEntry.parentSeriesEntry)
        public var childSeasonEntries: [SchemaV2_8_5.AnimeEntry] = []

        @Relationship(deleteRule: .cascade, inverse: \SchemaV2_8_5.AnimeEntryEpisodeProgress.entry)
        public var episodeProgresses: [SchemaV2_8_5.AnimeEntryEpisodeProgress] = []

        public var onDisplay: Bool = true
        public var dateSaved: Date
        public var watchStatus: WatchStatus = WatchStatus.planToWatch
        public var dateStarted: Date?
        public var dateFinished: Date?
        public var isDateTrackingEnabled: Bool = true
        public var score: Int?
        /// Adds 0.5 to `score`.
        ///
        /// Always false when `score` is nil or 5.
        public var scoreHasHalf: Bool = false
        public var favorite: Bool = false
        public var notes: String = ""
        /// Encoded [EpisodeNote], independently clocked per episode.
        public var episodeNotesData: Data? = nil
        public var usingCustomPoster: Bool = false
        public var isRewatching: Bool = false
        public var rewatchCount: Int = 0
        /// `LibraryCategory.id` values.
        ///
        /// IDs of deleted categories can remain until the next membership write.
        public var categoryIDs: [String] = []

        public var libraryUpdatedAt: Date?
        public var trackingUpdatedAt: Date?
        /// Sync clock for `categoryIDs`.
        ///
        /// Older builds never send it, so their uploads cannot clear memberships.
        public var categoriesUpdatedAt: Date?

        public var selectedPosterPath: String? {
            usingCustomPoster ? (customPosterPath ?? posterPath) : posterPath
        }

        public init(
            name: String,
            nameTranslations: [String: String] = [:],
            overview: String? = nil,
            overviewTranslations: [String: String] = [:],
            onAirDate: Date? = nil,
            type: AnimeType,
            linkToDetails: URL? = nil,
            posterPath: String? = nil,
            backdropPath: String? = nil,
            customPosterPath: String? = nil,
            posterURL: URL? = nil,
            backdropURL: URL? = nil,
            tmdbID: Int,
            originalLanguageCode: String? = nil,
            detail: SchemaV2_8_5.AnimeEntryDetail? = nil,
            dateSaved: Date? = nil,
            dateStarted: Date? = nil,
            dateFinished: Date? = nil,
            isDateTrackingEnabled: Bool = true,
            score: Int? = nil,
            scoreHasHalf: Bool = false,
            usingCustomPoster: Bool = false,
            libraryUpdatedAt: Date? = nil,
            trackingUpdatedAt: Date? = nil
        ) {
            self.name = name
            self.nameTranslations = nameTranslations
            self.overviewTranslations = overviewTranslations
            self.overview = overview
            self.onAirDate = onAirDate
            self.type = type
            self.linkToDetails = linkToDetails
            let resolvedPosterPath =
                TMDbImagePath.storagePath(from: posterPath, fallback: posterURL)
            let resolvedCustomPosterPath = TMDbImagePath.storagePath(from: customPosterPath)
            self.posterPath = resolvedPosterPath
            self.backdropPath =
                TMDbImagePath.storagePath(from: backdropPath, fallback: backdropURL)
            self.customPosterPath =
                usingCustomPoster
                ? resolvedCustomPosterPath ?? resolvedPosterPath
                : resolvedCustomPosterPath
            self.tmdbID = tmdbID
            self.originalLanguageCode = originalLanguageCode
            self.detail = detail
            self.dateSaved = dateSaved ?? .now
            self.dateStarted = dateStarted
            self.dateFinished = dateFinished
            self.isDateTrackingEnabled = isDateTrackingEnabled
            self.score = score
            self.scoreHasHalf = scoreHasHalf
            self.usingCustomPoster = usingCustomPoster
            self.libraryUpdatedAt = libraryUpdatedAt
            self.trackingUpdatedAt = trackingUpdatedAt
        }

        public init(
            name: String,
            nameTranslations: [String: String],
            overview: String?,
            overviewTranslations: [String: String],
            onAirDate: Date?,
            type: AnimeType,
            linkToDetails: URL?,
            posterPath: String?,
            backdropPath: String?,
            customPosterPath: String?,
            tmdbID: Int,
            originalLanguageCode: String? = nil,
            detail: SchemaV2_8_5.AnimeEntryDetail?,
            parentSeriesEntry: SchemaV2_8_5.AnimeEntry?,
            episodeProgresses: [SchemaV2_8_5.AnimeEntryEpisodeProgress] = [],
            onDisplay: Bool,
            watchStatus: WatchStatus,
            dateSaved: Date?,
            dateStarted: Date?,
            dateFinished: Date?,
            isDateTrackingEnabled: Bool,
            score: Int?,
            scoreHasHalf: Bool = false,
            favorite: Bool,
            notes: String,
            usingCustomPoster: Bool,
            isRewatching: Bool = false,
            rewatchCount: Int = 0,
            categoryIDs: [String] = [],
            libraryUpdatedAt: Date? = nil,
            trackingUpdatedAt: Date? = nil,
            categoriesUpdatedAt: Date? = nil
        ) {
            self.name = name
            self.nameTranslations = nameTranslations
            self.overviewTranslations = overviewTranslations
            self.overview = overview
            self.onAirDate = onAirDate
            self.type = type
            self.linkToDetails = linkToDetails
            self.posterPath = TMDbImagePath.storagePath(from: posterPath)
            self.backdropPath = TMDbImagePath.storagePath(from: backdropPath)
            self.customPosterPath = TMDbImagePath.storagePath(from: customPosterPath)
            self.tmdbID = tmdbID
            self.originalLanguageCode = originalLanguageCode
            self.detail = detail
            self.parentSeriesEntry = parentSeriesEntry
            self.onDisplay = onDisplay
            self.watchStatus = watchStatus
            self.dateSaved = dateSaved ?? .now
            self.dateStarted = dateStarted
            self.dateFinished = dateFinished
            self.isDateTrackingEnabled = isDateTrackingEnabled
            self.score = score
            self.scoreHasHalf = scoreHasHalf
            self.favorite = favorite
            self.notes = notes
            self.usingCustomPoster = usingCustomPoster
            self.isRewatching = isRewatching && watchStatus == .watching
            self.rewatchCount = max(0, rewatchCount)
            self.categoryIDs = categoryIDs
            self.libraryUpdatedAt = libraryUpdatedAt
            self.trackingUpdatedAt = trackingUpdatedAt
            self.categoriesUpdatedAt = categoriesUpdatedAt
            self.episodeProgresses = episodeProgresses
            episodeProgresses.forEach { $0.entry = self }
        }

        public enum WatchStatus: Equatable, CaseIterable, Codable, Sendable {
            case planToWatch
            case watching
            case watched
            case dropped
        }
    }
}
