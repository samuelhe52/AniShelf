//
//  EntryDetailSession.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/7/14.
//

import Combine
import DataProvider
import LibrarySync
import Observation
import SwiftUI
import os

fileprivate let episodeCountRefreshLogger = Logger(
    subsystem: .bundleIdentifier,
    category: "EpisodeCountRefresh"
)

enum EntryDetailSheet: Identifiable, Equatable {
    case broadcastValidation
    case changePoster
    case sharing

    var id: Self { self }
}

struct EntryDetailPresentationState {
    var activeSheet: EntryDetailSheet?
    var showSeasonPicker = false
    var showSiblingSeasonWarning = false
    var episodeProgressCompletionPrompt: AnimeEntryEpisodeProgressCompletionPrompt?
    var dateUpdateSuggestion: AnimeEntryDateUpdateSuggestion?
    var showRewatchPrompt = false

    var blocksHostMigration: Bool {
        activeSheet != nil
            || showSeasonPicker
            || showSiblingSeasonWarning
            || episodeProgressCompletionPrompt != nil
            || dateUpdateSuggestion != nil
            || showRewatchPrompt
    }
}

struct EntryDetailConversionState {
    var inProgress = false
    var isFetchingSeasons = false
    var seasonNumberOptions: [Int] = []
}

@Observable
@MainActor
final class EntryDetailSession {
    private struct EpisodeProgressEdit {
        let previousCount: Int
        let writtenAt: Date
    }

    let instanceID = UUID()
    let entry: AnimeEntry
    let entryIdentity: LibraryEntryIdentity
    let model: EntryDetailViewModel
    let broadcast: EntryDetailBroadcastModel
    private let repository: LibraryRepository
    private let broadcastEligibilityChecker: TMDbBroadcastEligibilityChecker
    private let wasManaged: Bool
    @ObservationIgnored private var loadingTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var didManuallyRefresh = false

    var presentation = EntryDetailPresentationState()
    /// Whether Tracking is expanded. The Mac inspector opens with it expanded, since tracking
    /// is what the inspector is for; iOS opens collapsed below the hero.
    #if os(macOS)
        var isEditingDetails = true
    #else
        var isEditingDetails = false
    #endif
    var originalUserInfo: UserEntryInfo
    var originalTrackingUpdatedAt: Date?
    /// Episode notes this session edited since its baseline.
    ///
    /// Discard reverts only these, so notes that sync or another window changed meanwhile survive.
    private(set) var editedEpisodeNoteAnchors: Set<EpisodeNoteAnchor> = []
    private(set) var editedEpisodeBookmarkAnchors: Set<EpisodeNoteAnchor> = []
    @ObservationIgnored private var editedEpisodeProgress: [Int: EpisodeProgressEdit] = [:]
    var conversion = EntryDetailConversionState()
    var isPresentingNotes = false
    var hasPendingWatchedReviewOpportunity = false
    var isCharacterExpanded: Bool
    var isStaffExpanded: Bool
    #if os(macOS)
        /// The Mac inspector reuses its scroll view across entries, so a new session asks for
        /// the top instead of keeping the previous entry's offset.
        var scrollPosition = ScrollPosition(edge: .top)
    #else
        var scrollPosition = ScrollPosition()
    #endif
    private(set) var isAwaitingActiveSheetDismissalForHostChange = false

    var blocksHostMigration: Bool {
        presentation.blocksHostMigration
            || isAwaitingActiveSheetDismissalForHostChange
            || conversion.inProgress
            || isPresentingNotes
    }

    /// SwiftUI can still measure an outgoing page after SwiftData has detached its entry.
    /// `isDeleted` covers pending deletion, but resets after the delete is saved.
    var canRenderEntry: Bool {
        !entry.isDeleted && (!wasManaged || entry.modelContext != nil)
    }

    init(
        entry: AnimeEntry,
        repository: LibraryRepository,
        broadcastEligibilityChecker: TMDbBroadcastEligibilityChecker = .init(),
        broadcastResolver: TVMazeResolver = TVMazeResolver(),
        detailInfoLoader: EntryDetailInfoLoader? = nil,
        isCharacterExpanded: Bool? = nil,
        isStaffExpanded: Bool? = nil
    ) {
        self.entry = entry
        self.entryIdentity = entry.libraryIdentity
        self.wasManaged = entry.modelContext != nil
        self.repository = repository
        let broadcastEligibilityChecker = broadcastEligibilityChecker.forDetailSession()
        self.broadcastEligibilityChecker = broadcastEligibilityChecker
        self.model = EntryDetailViewModel(repository: repository, detailInfoLoader: detailInfoLoader)
        self.broadcast = EntryDetailBroadcastModel(
            entryType: entry.type,
            tmdbID: entry.tmdbID,
            eligibilityChecker: broadcastEligibilityChecker,
            resolver: broadcastResolver
        )
        self.originalUserInfo = entry.userInfo
        self.originalTrackingUpdatedAt = entry.trackingUpdatedAt
        self.isCharacterExpanded =
            isCharacterExpanded
            ?? UserDefaults.standard.bool(
                forKey: .entryDetailCharactersExpandedByDefault,
                defaultValue: true
            )
        self.isStaffExpanded =
            isStaffExpanded
            ?? UserDefaults.standard.bool(
                forKey: .entryDetailStaffExpandedByDefault,
                defaultValue: false
            )
        // The first frame shows the stored detail; the view's load task only refreshes it.
        model.prepare(for: entry, language: .resolvedAnimeInfoLanguage())
    }

    /// Owns the whole detail pipeline independently of an outgoing view's transition lifetime.
    func loadDetails(
        language: Language,
        includesTitleLogo: Bool,
        restoreMissingParent: @escaping @MainActor () async -> Void
    ) async {
        guard !Task.isCancelled else { return }
        let id = UUID()
        let task = Task { @MainActor in
            guard !Task.isCancelled else { return }
            await model.load(for: entry, language: language, includesTitleLogo: includesTitleLogo)
            guard !Task.isCancelled else { return }
            await refreshEpisodeCountsIfEligible(language: language)
            guard !Task.isCancelled else { return }
            await restoreMissingParent()
        }
        loadingTasks[id] = task
        // SwiftUI observes the refreshed detail on a later turn. Do not let a queued
        // network reply overwrite the save between now and that view update.
        let supersession = repository.entryRefreshCommitted.sink { [entryID = entry.id] refreshedID in
            if refreshedID == entryID { task.cancel() }
        }
        defer {
            supersession.cancel()
            loadingTasks[id] = nil
        }
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// Adopt the saved response without replacing the editor or its Discard baseline.
    func applyManualRefresh(language: Language) {
        guard canRenderEntry, let detail = entry.detail, detail.language == language.rawValue else { return }
        cancelDetailLoads()
        didManuallyRefresh = true
        model.applyManualRefresh(detail, for: entry, language: language)
    }

    func cancelPendingWork() {
        cancelDetailLoads()
        broadcast.cancel()
    }

    private func cancelDetailLoads() {
        for task in loadingTasks.values { task.cancel() }
        loadingTasks.removeAll()
    }

    func save() throws {
        try repository.save()
    }

    func recordEpisodeNoteEdit(at anchor: EpisodeNoteAnchor) {
        editedEpisodeNoteAnchors.insert(anchor)
    }

    func recordEpisodeBookmarkEdit(at anchor: EpisodeNoteAnchor) {
        editedEpisodeBookmarkAnchors.insert(anchor)
    }

    func recordEpisodeProgressEdit(previous: AnimeEntryEpisodeProgressSummary) {
        let season = previous.seasonNumber
        guard let progress = entry.episodeProgress(forSeason: season), progress.updatedAt != previous.updatedAt else {
            return
        }
        let earlierEdit = editedEpisodeProgress[season]
        let previousCount =
            earlierEdit?.writtenAt == previous.updatedAt ? earlierEdit?.previousCount : nil
        editedEpisodeProgress[season] = .init(
            previousCount: previousCount ?? previous.watchedThroughEpisode,
            writtenAt: progress.updatedAt
        )
    }

    func startRewatch() {
        let previousProgress = entry.episodeProgressSummaries
        guard entry.startRewatch() else { return }
        for previous in previousProgress {
            recordEpisodeProgressEdit(previous: previous)
        }
    }

    /// Saves the user's edits and makes them the new Discard baseline.
    func saveUserEdits() throws {
        try save()
        originalUserInfo = entry.userInfo
        originalTrackingUpdatedAt = entry.trackingUpdatedAt
        editedEpisodeNoteAnchors.removeAll()
        editedEpisodeBookmarkAnchors.removeAll()
        editedEpisodeProgress.removeAll()
    }

    /// Restores the baseline.
    ///
    /// Restored tracking, episode notes, bookmarks, and season progress get new clocks.
    func discardUserEdits() throws {
        var userInfo = originalUserInfo
        let originalNotes = Dictionary(
            uniqueKeysWithValues: originalUserInfo.episodeNotes.map { ($0.anchor, $0) })
        // Unedited anchors replay their current note, which restores as a no-op.
        userInfo.episodeNotes =
            entry.episodeNotes.filter { !editedEpisodeNoteAnchors.contains($0.anchor) }
            + editedEpisodeNoteAnchors.compactMap { originalNotes[$0] }
        let now = Date.now
        userInfo.episodeProgresses = entry.userInfo.episodeProgresses.map { progress in
            // Leave seasons this session didn't edit and edits superseded by sync alone.
            guard let edit = editedEpisodeProgress[progress.seasonNumber], edit.writtenAt == progress.updatedAt else {
                return progress
            }
            guard edit.previousCount != progress.watchedThroughEpisode else { return progress }
            // A zero row carries the reset through a merge even if no row existed before the edit.
            return .init(
                seasonNumber: progress.seasonNumber,
                watchedThroughEpisode: edit.previousCount,
                updatedAt: LibrarySyncTimestamp.next(now, after: progress.updatedAt)
            )
        }
        entry.updateUserInfo(from: userInfo)
        let originalBookmarks = Set(originalUserInfo.episodeBookmarks.filter(\.isBookmarked).map(\.anchor))
        for anchor in editedEpisodeBookmarkAnchors {
            entry.setEpisodeBookmarked(originalBookmarks.contains(anchor), at: anchor)
        }
        // A tracking edit may already have autosaved and synced, so restoring the old clock
        // would let that edit win the next merge. Publish the revert as a newer change.
        if entry.trackingUpdatedAt != originalTrackingUpdatedAt {
            entry.markTrackingModified()
        }
        editedEpisodeNoteAnchors.removeAll()
        editedEpisodeBookmarkAnchors.removeAll()
        try save()
        editedEpisodeProgress.removeAll()
    }

    func toggleFavorite() {
        repository.toggleFavorite(entry)
    }

    func refreshEpisodeCountsIfEligible(language: Language) async {
        // The broadcast checker shares a per-session cache with Airtime. A host remount
        // must not replay older counts over a complete manual response.
        guard !Task.isCancelled, !didManuallyRefresh else { return }
        guard
            EntryDetailBroadcastModel.passesPreliminaryGate(
                entryType: entry.type,
                seriesStatus: entry.detail?.status
            )
        else { return }

        let seriesID = entry.type.parentSeriesID ?? entry.tmdbID
        do {
            let checked = try await broadcastEligibilityChecker.checkWithDetails(
                entryType: entry.type,
                tmdbSeriesID: seriesID
            )
            guard !Task.isCancelled, !didManuallyRefresh, case .eligible = checked.result,
                let details = checked.details,
                let detail = entry.detail
            else { return }

            var previousCounts: [(AnimeEntrySeasonSummary, Int?)] = []
            let previousEpisodeCount = detail.episodeCount
            switch entry.type {
            case .series:
                if let count = details.episodeCount, count > 0 {
                    detail.episodeCount = count
                }
                for season in detail.seasons {
                    guard let count = details.seasonEpisodeCounts[season.seasonNumber], count > 0,
                        season.episodeCount != count
                    else { continue }
                    previousCounts.append((season, season.episodeCount))
                    season.episodeCount = count
                }
            case .season(let seasonNumber, _):
                if let count = details.seasonEpisodeCounts[seasonNumber], count > 0 {
                    detail.episodeCount = count
                }
            case .movie:
                return
            }

            guard detail.episodeCount != previousEpisodeCount || !previousCounts.isEmpty else { return }
            do {
                try repository.save()
                model.refreshDisplayedDetail(for: entry, language: language)
            } catch {
                detail.episodeCount = previousEpisodeCount
                for (season, count) in previousCounts { season.episodeCount = count }
                throw error
            }
        } catch {
            guard !Task.isCancelled else { return }
            episodeCountRefreshLogger.error(
                "Failed to refresh episode counts for TMDb \(seriesID, privacy: .public): \(error.localizedDescription)"
            )
        }
    }

    func updatePresentation(
        from hostPresentationID: UUID?,
        ifCurrent isCurrentHostPresentation: ((UUID) -> Bool)?,
        _ update: (inout EntryDetailPresentationState) -> Void
    ) {
        if let hostPresentationID {
            guard isCurrentHostPresentation?(hostPresentationID) == true else { return }
        }
        update(&presentation)
    }

    func dismissActiveSheetForHostChange() {
        guard presentation.activeSheet != nil else { return }
        isAwaitingActiveSheetDismissalForHostChange = true
        presentation.activeSheet = nil
    }

    func activeSheetDidDismiss() {
        isAwaitingActiveSheetDismissalForHostChange = false
    }
}

@Observable
@MainActor
final class EntryDetailSessionStore {
    private(set) var presentedSession: EntryDetailSession?
    private let broadcastEligibilityChecker: TMDbBroadcastEligibilityChecker
    private let broadcastResolver: TVMazeResolver
    private let detailInfoLoader: EntryDetailInfoLoader?

    init(
        broadcastEligibilityChecker: TMDbBroadcastEligibilityChecker = .init(),
        broadcastResolver: TVMazeResolver = TVMazeResolver(),
        detailInfoLoader: EntryDetailInfoLoader? = nil
    ) {
        self.broadcastEligibilityChecker = broadcastEligibilityChecker
        self.broadcastResolver = broadcastResolver
        self.detailInfoLoader = detailInfoLoader
    }

    @discardableResult
    func synchronizePresentedDetail(
        identity: LibraryEntryIdentity?,
        repository: LibraryRepository,
        resolveEntry: (LibraryEntryIdentity) -> AnimeEntry?
    ) -> Bool {
        guard let identity else {
            presentedSession?.cancelPendingWork()
            presentedSession = nil
            return true
        }

        guard let entry = resolveEntry(identity) else {
            presentedSession?.cancelPendingWork()
            presentedSession = nil
            return false
        }
        guard presentedSession?.entry === entry else {
            presentedSession?.cancelPendingWork()
            presentedSession = EntryDetailSession(
                entry: entry,
                repository: repository,
                broadcastEligibilityChecker: broadcastEligibilityChecker,
                broadcastResolver: broadcastResolver,
                detailInfoLoader: detailInfoLoader
            )
            return true
        }

        return true
    }

    func session(for identity: LibraryEntryIdentity?) -> EntryDetailSession? {
        guard let session = presentedSession,
            session.entryIdentity == identity,
            session.canRenderEntry
        else { return nil }
        return session
    }
}
