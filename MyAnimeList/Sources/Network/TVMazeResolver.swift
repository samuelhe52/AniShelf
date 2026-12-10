//
//  TVMazeResolver.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/8/10.
//

import DataProvider
import Foundation

enum TVMazeAutomaticResolution: Equatable, Sendable {
    case resolved(TVMazeShow)
    case requiresUserAssistance
    case ineligible
}

/// Resolves AniShelf entries to hydrated TVMaze shows.
///
/// Identifier discovery and show retrieval remain internal steps. Automatic resolution never
/// performs title search, while user-initiated search stays read-only until a candidate is
/// explicitly confirmed.
struct TVMazeResolver: Sendable {
    // MARK: - Dependencies

    /// Returns a previously confirmed TVMaze show ID for a TMDb series ID.
    private let loadMappedShowID: @Sendable (Int) async throws -> Int?

    /// Records a confirmed TVMaze show ID for a TMDb series ID.
    private let saveMappedShowID: @Sendable (Int, Int) async throws -> TVMazeConfirmedMappingWriteResult

    /// Reports a persisted replacement after the mapping store commits it.
    private let onConfirmedMappingReplacement: @Sendable (TVMazeConfirmedMappingReplacement) async -> Void

    /// Finds the TVMaze show ID associated with a TVDB ID.
    private let lookupTVDBShowID: @Sendable (Int) async throws -> Int?

    /// Finds the TVMaze show ID associated with an IMDb ID.
    private let lookupIMDbShowID: @Sendable (String) async throws -> Int?

    /// Returns TVMaze's ranked title-search results.
    private let searchShows: @Sendable (String) async throws -> [TVMazeShow]

    /// Retrieves the hydrated TVMaze show, including its embedded next episode.
    private let fetchShow: @Sendable (Int) async throws -> TVMazeShow?

    // MARK: - Initialization

    @MainActor
    init(
        tvMazeClient: TVMazeClient = TVMazeClient(),
        mappingStore: TVMazeConfirmedMappingStore = .shared
    ) {
        self.init(
            loadMappedShowID: { tmdbSeriesID in
                await mappingStore.showID(forTMDbSeriesID: tmdbSeriesID)
            },
            saveMappedShowID: { tmdbSeriesID, tvMazeShowID in
                await mappingStore.confirm(
                    showID: tvMazeShowID,
                    forTMDbSeriesID: tmdbSeriesID
                )
            },
            lookupTVDBShowID: { tvdbID in
                try await tvMazeClient.lookupShowID(tvdbID: tvdbID)
            },
            lookupIMDbShowID: { imdbID in
                try await tvMazeClient.lookupShowID(imdbID: imdbID)
            },
            searchShows: { title in
                try await tvMazeClient.searchShows(named: title)
            },
            fetchShow: { tvMazeID in
                try await tvMazeClient.show(id: tvMazeID)
            },
            onConfirmedMappingReplacement: { replacement in
                await AiringTimelineStore.shared.invalidateForMappingReplacement(seriesID: replacement.tmdbSeriesID)
                await AiringReminderCoordinator.shared.disableSubscriptions(
                    forSeriesTMDbID: replacement.tmdbSeriesID,
                    matchingTVMazeShowID: replacement.previousShowID
                )
            }
        )
    }

    init(
        loadMappedShowID: @escaping @Sendable (Int) async throws -> Int?,
        saveMappedShowID:
            @escaping @Sendable (
                Int,
                Int
            ) async throws -> TVMazeConfirmedMappingWriteResult,
        lookupTVDBShowID: @escaping @Sendable (Int) async throws -> Int?,
        lookupIMDbShowID: @escaping @Sendable (String) async throws -> Int?,
        searchShows: @escaping @Sendable (String) async throws -> [TVMazeShow],
        fetchShow: @escaping @Sendable (Int) async throws -> TVMazeShow?,
        onConfirmedMappingReplacement:
            @escaping @Sendable (
                TVMazeConfirmedMappingReplacement
            ) async -> Void = { _ in }
    ) {
        self.loadMappedShowID = loadMappedShowID
        self.saveMappedShowID = saveMappedShowID
        self.lookupTVDBShowID = lookupTVDBShowID
        self.lookupIMDbShowID = lookupIMDbShowID
        self.searchShows = searchShows
        self.fetchShow = fetchShow
        self.onConfirmedMappingReplacement = onConfirmedMappingReplacement
    }

    // MARK: - Automatic Resolution

    /// Resolves an eligible entry without performing title search.
    ///
    /// Read-only callers also skip writing mappings, since replacing a saved
    /// mapping reconciles reminders for the previous show.
    func resolve(
        entryType: AnimeType,
        tmdbID: Int,
        externalIDs: TMDbSeriesExternalIDs,
        savesMatch: Bool = true
    ) async throws -> TVMazeAutomaticResolution {
        guard let tmdbSeriesID = seriesTMDbID(entryType: entryType, tmdbID: tmdbID) else {
            return .ineligible
        }

        guard let match = try await resolveShow(seriesID: tmdbSeriesID, externalIDs: externalIDs, fetch: fetchShow)
        else { return .requiresUserAssistance }
        if savesMatch && !match.wasMapped {
            try await persistMappedShowID(match.show.id, forTMDbSeriesID: tmdbSeriesID)
        }
        return .resolved(match.show)
    }

    /// Finds a show using the caller's endpoint so it can fetch the episode data it needs in one call.
    func resolveShow<Show>(
        seriesID: Int, externalIDs: TMDbSeriesExternalIDs, fetch: (Int) async throws -> Show?
    ) async throws -> (show: Show, wasMapped: Bool)? {
        if let mappedShowID = try await loadMappedShowID(seriesID),
            let show = try await fetch(mappedShowID)
        {
            return (show, true)
        }

        if let tvdbID = externalIDs.tvdbID,
            let showID = try await lookupTVDBShowID(tvdbID),
            let show = try await fetch(showID)
        {
            return (show, false)
        }

        if let imdbID = externalIDs.imdbID,
            let showID = try await lookupIMDbShowID(imdbID),
            let show = try await fetch(showID)
        {
            return (show, false)
        }

        return nil
    }

    // MARK: - User-Initiated Title Fallback

    /// Searches by title and retrieves the full candidate as one resolver operation.
    ///
    /// Calling this method does not persist a TMDb-to-TVMaze mapping. The caller must wait for
    /// explicit user confirmation before recording one.
    func resolveTitleFallback(named title: String) async throws -> TVMazeShow? {
        guard let candidate = try await searchTitleCandidates(named: title).first else {
            return nil
        }
        return try await hydrateTitleCandidate(id: candidate.id)
    }

    /// Returns every ranked title-search result without changing the saved mapping.
    func searchTitleCandidates(named title: String) async throws -> [TVMazeShow] {
        try await searchShows(title)
    }

    /// Retrieves full schedule and next-episode details for a selected search result.
    func hydrateTitleCandidate(id: Int) async throws -> TVMazeShow? {
        try await fetchShow(id)
    }

    /// Records a title-search candidate only after the user explicitly confirms it.
    ///
    /// Seasons are stored against their parent series. Movies remain ineligible and return
    /// `false` without writing a mapping.
    @discardableResult
    func confirmTitleFallbackCandidate(
        _ candidate: TVMazeShow,
        entryType: AnimeType,
        tmdbID: Int
    ) async throws -> Bool {
        guard let tmdbSeriesID = seriesTMDbID(entryType: entryType, tmdbID: tmdbID) else {
            return false
        }

        try await persistMappedShowID(candidate.id, forTMDbSeriesID: tmdbSeriesID)
        return true
    }

    private func persistMappedShowID(
        _ showID: Int,
        forTMDbSeriesID tmdbSeriesID: Int
    ) async throws {
        let result = try await saveMappedShowID(tmdbSeriesID, showID)
        guard case .replaced(let replacement) = result else { return }
        await onConfirmedMappingReplacement(replacement)
    }

    // MARK: - Entry Identity

    private func seriesTMDbID(entryType: AnimeType, tmdbID: Int) -> Int? {
        switch entryType {
        case .series:
            tmdbID
        case .season(_, let parentSeriesID):
            parentSeriesID
        case .movie:
            nil
        }
    }
}
