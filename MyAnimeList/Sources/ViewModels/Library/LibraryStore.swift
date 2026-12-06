//
//  LibraryStore.swift
//  MyAnimeList
//
//  Created by Samuel He on 2025/3/22.
//

import Combine
import DataProvider
import Foundation
import LibrarySync
import SwiftData
import SwiftUI
import os

let libraryStoreLogger = Logger(subsystem: .bundleIdentifier, category: "LibraryStore")

@Observable @MainActor
class LibraryStore {
    // MARK: - Dependencies

    @ObservationIgnored let dataProvider: DataProvider
    @ObservationIgnored let repository: LibraryRepository
    @ObservationIgnored let syncChangeRecorder: LibrarySyncChangeRecorder
    @ObservationIgnored private(set) var syncCoordinator: LibrarySyncCoordinator?
    @ObservationIgnored private var syncScheduler: LibrarySyncScheduler?
    @ObservationIgnored private var ordinarySyncTasks: [UUID: Task<LibrarySyncCoordinator.SyncOutcome, Never>] =
        [:]
    @ObservationIgnored private var shouldResumeInterruptedCloudSyncBootstrap = false
    @ObservationIgnored let preferences: LibraryPreferences
    @ObservationIgnored private let cloudSyncStateController: LibraryCloudSyncStateController
    @ObservationIgnored private var isApplyingRemoteCloudSyncedPreferences = false
    @ObservationIgnored private var lastObservedCloudSyncedPreferencesHash = ""
    @ObservationIgnored private var cancellables = Set<AnyCancellable>()
    @ObservationIgnored private var saveObserver: ModelContextSaveObserver?
    @ObservationIgnored private var deferredLibraryRefreshDepth = 0
    @ObservationIgnored private var deferredSaveChanges = ModelContextSaveChanges(
        insertedIdentifiers: [], updatedIdentifiers: [], deletedIdentifiers: []
    )
    @ObservationIgnored private var deferredSavesIncludeBackgroundWrite = false
    @ObservationIgnored private var membershipSnapshot = LibraryMembershipSnapshot()
    @ObservationIgnored private var airingReminderPruningEnabled: Bool
    #if os(macOS)
        private(set) var screenSaverPublisher: ScreenSaverPublisher?
    #endif
    /// False for generated fixture libraries (docs-ai 026): no sync coordinator or scheduler
    /// exists, so every sync path, including Settings' enable and retry, does nothing.
    @ObservationIgnored let allowsCloudSync: Bool
    private(set) var libraryRevision = 0
    /// Changes after a save from a context other than the main one, such as Refresh All's
    /// writer.
    ///
    /// Merging those values into the UI's models bypasses their observation, so
    /// display caches read this to rebuild their row snapshots.
    private(set) var backgroundWriteRevision = 0

    #if os(iOS)
        @ObservationIgnored private(set) var widgetDataRevision = 0
    #endif

    // MARK: - State

    private(set) var library: [AnimeEntry]
    private(set) var duplicateEntryGroups: [LibraryDuplicateEntryGroup] = []
    /// Store-wide so duplicate repair sheets in every window share one in-flight resolution.
    ///
    /// Only `resolveDuplicateEntryGroup` should write this.
    var isResolvingDuplicateEntryGroup = false
    /// Store-wide so a Refresh All started from any window, Settings, or the menu bar runs once.
    ///
    /// Only `LibraryProfileSettingsActions` should write this.
    var isRefreshingAllMetadata = false
    /// Seasons whose missing parent series this launch already tried to restore.
    ///
    /// Only `restoreMissingParentSeries(for:)` should write this.
    @ObservationIgnored var parentSeriesRestoreAttemptedIDs: Set<PersistentIdentifier> = []
    @ObservationIgnored var infoFetcher: InfoFetcher
    var language: Language = .resolvedAnimeInfoLanguage()
    /// Read at each fetch so a settings change applies to the next library write.
    var posterLanguage: PosterLanguagePreference { preferences.loadPosterLanguage() }
    private(set) var libraryCloudSyncStatus: LibraryCloudSyncStatus

    // MARK: - Browse Preferences

    // Filters, category, and the display list are per window (`LibraryBrowseScope`, docs-ai
    // 028). Sort and group here are the preferences new windows start from.

    var hideDroppedByDefault: Bool = false {
        willSet {
            preferences.saveHideDroppedByDefault(newValue)
            libraryStoreLogger.debug("Updated hide dropped by default to \(newValue)")
        }
    }
    var defaultNewEntryWatchStatus: AnimeEntry.WatchStatus = .planToWatch {
        willSet {
            preferences.saveDefaultWatchStatus(newValue)
            libraryStoreLogger.debug("Updated default new entry watch status to \(newValue.preferenceValue)")
        }
    }
    var defaultFilters: Set<AnimeFilter> = [] {
        willSet {
            preferences.saveDefaultFilters(newValue)
            libraryStoreLogger.debug("Updated default filters to \(newValue.map(\.id).sorted())")
        }
    }
    var autoPrefetchImagesOnAddAndRestore: Bool = false {
        willSet {
            preferences.saveAutoPrefetchImagesOnAddAndRestore(newValue)
            libraryStoreLogger.debug("Updated auto prefetch images on add and restore to \(newValue)")
        }
    }
    var groupStrategy: LibraryGroupStrategy = .none {
        willSet {
            preferences.saveGroupStrategy(newValue)
            libraryStoreLogger.debug("Updated group strategy to \(newValue.rawValue)")
        }
    }
    var sortStrategy: AnimeSortStrategy = .dateStarted {
        willSet {
            preferences.saveSortStrategy(newValue)
            libraryStoreLogger.debug("Updated sort strategy to \(newValue.rawValue)")
        }
    }
    var sortReversed: Bool = true {
        willSet {
            preferences.saveSortReversed(newValue)
            libraryStoreLogger.debug("Updated sort reversed to \(newValue)")
        }
    }

    // MARK: - Categories State

    /// Switch for library categories, enabled by default.
    ///
    /// Turning it off keeps categories and memberships.
    var categoriesEnabled: Bool = true {
        willSet {
            preferences.saveCategoriesEnabled(newValue)
            libraryStoreLogger.debug("Updated categories enabled to \(newValue)")
        }
    }
    /// Optional pinned switcher for List and Grid; retained when categories are disabled.
    var categoryStripEnabled: Bool = true {
        willSet { preferences.saveCategoryStripEnabled(newValue) }
    }
    /// Category definitions in display order.
    ///
    /// Write through the category operations.
    var categories: [LibraryCategory] = [] {
        willSet { preferences.saveCategories(newValue) }
        didSet {
            #if os(macOS)
                // A screen saver showing a category must empty when that category is deleted.
                screenSaverPublisher?.libraryDidChange()
            #elseif os(iOS)
                widgetDataRevision &+= 1
                LibraryWidgetPublisher.shared.libraryDidChange(self)
            #endif
        }
    }

    #if os(iOS)
        private(set) var tracksEpisodeProgress = false

        func recordWidgetEpisode(entryID: String, season: Int, episode: Int) throws {
            // Match the episode shown by the widget so replaying a stale action cannot
            // overwrite newer progress or apply to a different season.
            guard preferences.load().tracksEpisodeProgress, !requiresDuplicateRepair,
                let entry = library.first(where: { $0.libraryIdentity.rawID == entryID }),
                entry.watchStatus == .watching,
                let progress = LibraryWidgetPublisher.currentProgress(for: entry),
                progress.seasonNumber == season,
                episode > 0, progress.watchedThroughEpisode == episode - 1,
                progress.episodeCount.map({ episode <= $0 }) ?? true
            else { return }

            let context = dataProvider.dataHandler.modelContext
            if context.hasChanges { try repository.save() }
            guard entry.updateEpisodeProgress(seasonNumber: season, watchedThroughEpisode: episode) else { return }
            do {
                try repository.save()
            } catch {
                context.rollback()
                throw error
            }
        }
    #endif

    /// Whether the library already holds an entry, regardless of the active category or filters.
    func containsEntry(_ identity: LibraryEntryIdentity) -> Bool {
        library.contains { $0.libraryIdentity == identity }
    }

    var requiresDuplicateRepair: Bool {
        !duplicateEntryGroups.isEmpty
    }

    init(
        dataProvider: DataProvider,
        dirtyQueueStore: LibraryEntrySyncDirtyQueueStore? = nil,
        preferences: LibraryPreferences = .init(),
        hasTMDbAPIKey: @escaping @MainActor () -> Bool = {
            guard let key = TMDbAPIKeyStorage().retrieveKey() else { return false }
            return !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        },
        airingReminderCoordinator: AiringReminderCoordinator? = nil,
        airingReminderPruningEnabled: Bool = false,
        allowsCloudSync: Bool = true
    ) {
        self.dataProvider = dataProvider
        self.allowsCloudSync = allowsCloudSync
        let syncChangeRecorder = LibrarySyncChangeRecorder(dataProvider: dataProvider, dirtyQueueStore: dirtyQueueStore)
        let repository = LibraryRepository(
            dataProvider: dataProvider,
            syncChangeRecorder: syncChangeRecorder
        )
        self.syncChangeRecorder = syncChangeRecorder
        self.repository = repository
        self.preferences = preferences
        let snapshot = preferences.load()
        self.cloudSyncStateController = .init(
            preferences: preferences,
            hasTMDbAPIKey: hasTMDbAPIKey
        )
        self.infoFetcher = .init()
        self.library = []
        self.libraryCloudSyncStatus = snapshot.cloudSyncStatus
        self.airingReminderPruningEnabled = airingReminderPruningEnabled
        self.shouldResumeInterruptedCloudSyncBootstrap =
            snapshot.cloudSyncStatus.isEnabled && snapshot.cloudSyncStatus.bootstrapState == .running
        reloadPersistedPreferences()
        lastObservedCloudSyncedPreferencesHash = preferences.cloudSyncedSettingsPayloadHash()
        setupUpdateLibrary()
        setupTMDbAPIConfigurationChangeMonitor()
        if !dataProvider.inMemory {
            airingReminderCoordinator?.cardProvider = { [weak repository] subscription in
                guard let entry = repository?.existingEntry(identityRawID: subscription.entryIdentityRawID)
                else { return nil }
                let watched = EpisodeProgressDisplay.watchedEpisodeCount(
                    for: entry, tracksEpisodes: UserDefaults.standard.isEpisodeProgressTrackingEnabled
                )
                let posterPath = entry.selectedPosterPath.flatMap { path in
                    AiringReminderPosterAttachment.isCached(posterPath: path) ? path : nil
                }
                return AiringReminderCardSnapshot(
                    posterPath: posterPath,
                    // The Gallery's rule: whole-entry progress, never the subscribed season's.
                    watchedEpisodeCount: watched > 0 ? watched : nil,
                    episodeCount: entry.detail?.episodeCount
                )
            }
            setupCloudSyncedPreferencesMonitor()
        }
        do {
            try refreshLibrary()
        } catch {
            libraryStoreLogger.fault(
                "Initial library fetch failed: \(String(describing: error), privacy: .public)"
            )
        }
        if allowsCloudSync {
            self.syncCoordinator = LibrarySyncCoordinator(store: self)
            setupLibrarySyncScheduling()
        }
    }

    #if os(macOS)
        func startScreenSaverPublisher(
            defaults: UserDefaults, directory: URL, preserveSnapshotUntilEnabled: Bool
        ) {
            guard screenSaverPublisher == nil else { return }
            screenSaverPublisher = ScreenSaverPublisher(
                defaults: defaults, directory: directory, preserveSnapshotUntilEnabled: preserveSnapshotUntilEnabled
            ) {
                [weak self] settings, language in
                guard let self else { return .init(settings: settings.manifestSettings, entries: []) }
                return ScreenSaverSnapshotBuilder.build(
                    from: self, settings: settings, language: language, scoringEnabled: defaults.isLibraryScoringEnabled
                )
            }
        }
    #endif

    func reloadPersistedPreferences() {
        let snapshot = preferences.load()
        language = snapshot.resolvedAnimeInfoLanguage
        if groupStrategy != snapshot.groupStrategy {
            groupStrategy = snapshot.groupStrategy
        }
        if sortStrategy != snapshot.sortStrategy {
            sortStrategy = snapshot.sortStrategy
        }
        if sortReversed != snapshot.sortReversed {
            sortReversed = snapshot.sortReversed
        }
        if hideDroppedByDefault != snapshot.hideDroppedByDefault {
            hideDroppedByDefault = snapshot.hideDroppedByDefault
        }
        if defaultNewEntryWatchStatus != snapshot.defaultWatchStatus {
            defaultNewEntryWatchStatus = snapshot.defaultWatchStatus
        }
        if defaultFilters != snapshot.defaultFilters {
            defaultFilters = snapshot.defaultFilters
        }
        if autoPrefetchImagesOnAddAndRestore != snapshot.autoPrefetchImagesOnAddAndRestore {
            autoPrefetchImagesOnAddAndRestore = snapshot.autoPrefetchImagesOnAddAndRestore
        }
        if categoriesEnabled != snapshot.categoriesEnabled {
            categoriesEnabled = snapshot.categoriesEnabled
        }
        if categoryStripEnabled != snapshot.categoryStripEnabled {
            categoryStripEnabled = snapshot.categoryStripEnabled
        }
        if categories != snapshot.categories {
            categories = snapshot.categories
        }
        if libraryCloudSyncStatus != snapshot.cloudSyncStatus {
            libraryCloudSyncStatus = snapshot.cloudSyncStatus
        }
        #if os(iOS)
            if tracksEpisodeProgress != snapshot.tracksEpisodeProgress {
                tracksEpisodeProgress = snapshot.tracksEpisodeProgress
                widgetDataRevision &+= 1
                LibraryWidgetPublisher.shared.progressTrackingDidChange(self)
            }
        #endif
        // Open windows keep their browse state; each applies new default filters itself.
    }

    func applyRemoteCloudSyncedPreferences(_ snapshot: LibrarySettingsSyncSnapshot) {
        libraryStoreLogger.info(
            "Applying iCloud settings snapshot updated at \(snapshot.updatedAt, privacy: .public) with \(snapshot.payload.count, privacy: .public) keys."
        )
        isApplyingRemoteCloudSyncedPreferences = true
        preferences.applyCloudSyncedSettingsSnapshot(snapshot)
        preferences.saveCloudSyncedDefaultsUpdatedAt(snapshot.updatedAt)
        lastObservedCloudSyncedPreferencesHash = preferences.cloudSyncedSettingsPayloadHash()
        reloadPersistedPreferences()
        infoFetcher = .init()
        isApplyingRemoteCloudSyncedPreferences = false
    }

    // MARK: - Library Loading & Observers

    func refreshLibrary() throws {
        libraryStoreLogger.debug("[\(Date().debugDescription)] Refreshing library...")
        let visibleEntries = try repository.visibleLibraryEntries()
        let entriesByIdentity = Dictionary(grouping: visibleEntries, by: \.libraryIdentity)
        let previouslyRequiredDuplicateRepair = requiresDuplicateRepair

        duplicateEntryGroups = entriesByIdentity.values.compactMap { entries in
            guard entries.count > 1 else { return nil }
            return LibraryDuplicateEntryGroup(entries: entries)
        }
        .sorted { $0.identity.rawID < $1.identity.rawID }

        library = entriesByIdentity.values.compactMap {
            AnimeEntryDuplicateResolver.preferredEntry(from: $0)
        }
        membershipSnapshot = LibraryMembershipSnapshot(entriesByIdentity: entriesByIdentity)
        libraryRevision &+= 1

        if requiresDuplicateRepair {
            for group in duplicateEntryGroups {
                libraryStoreLogger.fault(
                    "Found \(group.entries.count, privacy: .public) visible library rows for identity \(group.identity.rawID, privacy: .private); showing the preferred row until repair completes."
                )
            }
            if !previouslyRequiredDuplicateRepair {
                cancelAllLibraryCloudSyncWork()
            }
        }
        pruneAiringReminderSubscriptions()
        #if os(macOS)
            screenSaverPublisher?.libraryDidChange()
        #elseif os(iOS)
            LibraryWidgetPublisher.shared.libraryDidChange(self)
        #endif
    }

    func enableAiringReminderPruning() {
        guard !airingReminderPruningEnabled else { return }
        airingReminderPruningEnabled = true
        libraryStoreLogger.info("Enabled airing reminder subscription pruning.")
        pruneAiringReminderSubscriptions()
    }

    func setupUpdateLibrary() {
        saveObserver = ModelContextSaveObserver { [weak self] changes in
            self?.handleLibrarySaveNotification(changes)
        }
    }

    private func handleLibrarySaveNotification(_ changes: ModelContextSaveChanges) {
        // Compare with the current container: restoring a backup replaces it, and saves from
        // another store must not refresh this library.
        if let containerID = changes.containerID,
            containerID != ObjectIdentifier(dataProvider.sharedModelContainer)
        {
            return
        }
        #if os(iOS)
            if changes.invalidatedAllIdentifiers || !changes.insertedIdentifiers.isEmpty
                || !changes.updatedIdentifiers.isEmpty || !changes.deletedIdentifiers.isEmpty
            {
                widgetDataRevision &+= 1
            }
        #endif
        let isBackgroundWrite =
            changes.contextID.map {
                $0 != ObjectIdentifier(dataProvider.sharedModelContainer.mainContext)
            } ?? false
        if deferredLibraryRefreshDepth > 0 {
            deferredSaveChanges.formUnion(changes)
            deferredSavesIncludeBackgroundWrite = deferredSavesIncludeBackgroundWrite || isBackgroundWrite
            return
        }
        applySaveChanges(changes, includesBackgroundWrite: isBackgroundWrite)
    }

    private func applySaveChanges(_ changes: ModelContextSaveChanges, includesBackgroundWrite: Bool) {
        if includesBackgroundWrite { backgroundWriteRevision &+= 1 }
        do {
            // Read changed entry IDs through a fresh context: a background writer's saved
            // visibility must not be classified from the UI context's older registered object.
            // Child-only saves never create this context or fetch an entry.
            var reader: ModelContext?
            let needsRefresh = try membershipSnapshot.requiresRefresh(after: changes) { id in
                if reader == nil {
                    reader = ModelContext(dataProvider.sharedModelContainer)
                    reader?.autosaveEnabled = false
                }
                var descriptor = FetchDescriptor<AnimeEntry>(predicate: #Predicate { $0.persistentModelID == id })
                descriptor.fetchLimit = 1
                return try reader?.fetch(descriptor).first
            }
            if needsRefresh {
                try refreshLibrary()
            } else {
                #if os(macOS)
                    screenSaverPublisher?.libraryDidChange()
                #elseif os(iOS)
                    LibraryWidgetPublisher.shared.libraryDidChange(self)
                #endif
            }
        } catch {
            libraryStoreLogger.error("Error refreshing library: \(error)")
        }
    }

    private func pruneAiringReminderSubscriptions() {
        guard airingReminderPruningEnabled else {
            libraryStoreLogger.debug(
                "Skipped airing reminder subscription pruning while library activity is blocked."
            )
            return
        }
        let validEntryIdentityRawIDs = Set(
            library.lazy
                .map { $0.libraryIdentity.rawID }
        )
        let pruningRevision = libraryRevision
        libraryStoreLogger.debug(
            "Requesting airing reminder subscription reconciliation against \(validEntryIdentityRawIDs.count, privacy: .public) visible library entries at revision \(pruningRevision, privacy: .public)."
        )
        Task { @MainActor [weak self] in
            guard let self, self.libraryRevision == pruningRevision else {
                libraryStoreLogger.debug(
                    "Skipped superseded airing reminder subscription reconciliation for library revision \(pruningRevision, privacy: .public)."
                )
                return
            }
            await AiringReminderCoordinator.shared.pruneSubscriptions(
                validEntryIdentityRawIDs: validEntryIdentityRawIDs
            )
        }
    }

    func performWithDeferredLibrarySaveRefresh<T>(_ operation: () async throws -> T) async rethrows -> T {
        deferredLibraryRefreshDepth += 1
        do {
            let result = try await operation()
            await drainQueuedMainThreadSaveNotifications()
            finishDeferredLibrarySaveRefresh()
            return result
        } catch {
            await drainQueuedMainThreadSaveNotifications()
            finishDeferredLibrarySaveRefresh()
            throw error
        }
    }

    private func finishDeferredLibrarySaveRefresh() {
        guard deferredLibraryRefreshDepth > 0 else { return }
        deferredLibraryRefreshDepth -= 1
        guard deferredLibraryRefreshDepth == 0 else { return }
        let changes = deferredSaveChanges
        let includesBackgroundWrite = deferredSavesIncludeBackgroundWrite
        deferredSaveChanges = .init(insertedIdentifiers: [], updatedIdentifiers: [], deletedIdentifiers: [])
        deferredSavesIncludeBackgroundWrite = false
        applySaveChanges(changes, includesBackgroundWrite: includesBackgroundWrite)
    }

    private func drainQueuedMainThreadSaveNotifications() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async {
                continuation.resume()
            }
        }
    }

    func rebuildSyncChangeTracking() {
        syncChangeRecorder.rebuildBaseline()
    }

    func cancelLibrarySyncAndWaitForDuplicateRepair() async {
        cancelAllLibraryCloudSyncWork()
        await syncCoordinator?.waitUntilAllSyncFinishes()
    }

    /// Runs an async write scope without treating its SwiftData saves as local sync edits.
    ///
    /// Callers can wrap arbitrary async store mutations here, including work that saves through
    /// detached model actors rather than only the main-context `repository.save()`. After the
    /// operation completes, the sync recorder baseline is rebuilt from the resulting store state.
    func performWithoutSyncRecording<T>(_ operation: () async throws -> T) async throws -> T {
        let result = try await syncChangeRecorder.withSuppressedRecordingAsync {
            try await operation()
        }
        rebuildSyncChangeTracking()
        return result
    }

    func syncLibrary(trigger: LibrarySyncCoordinator.Trigger) {
        Task {
            await performLibrarySyncResult(trigger: trigger)
        }
    }

    func flushPendingLocalLibrarySyncAndWait() async -> LibrarySyncScheduler.FlushOutcome {
        let outcome = await syncScheduler?.flushPendingLocalSyncAndWait() ?? .noPendingWork
        await syncCoordinator?.waitUntilAllSyncFinishes()
        return outcome
    }

    var needsBackgroundLibrarySyncProtection: Bool {
        hasPendingLocalLibrarySyncWork()
            || syncCoordinator?.hasActiveSyncRequest == true
            || libraryCloudSyncStatus.isSyncInProgress
    }

    func cancelLibrarySyncForBackgroundExpiration() {
        cancelOrdinaryLibrarySyncTasks()
        syncCoordinator?.cancelAllSync()
        recordLibraryCloudSyncCancellation()
    }

    @discardableResult
    func performLibrarySync(trigger: LibrarySyncCoordinator.Trigger) async -> Bool {
        await performLibrarySyncResult(trigger: trigger).succeeded
    }

    func performLibrarySyncResult(trigger: LibrarySyncCoordinator.Trigger) async
        -> LibrarySyncCoordinator.SyncResult
    {
        guard !requiresDuplicateRepair else {
            return .skipped(.duplicateRepairRequired)
        }
        guard let syncCoordinator else { return .permanentFailure }
        guard !Task.isCancelled else { return .skipped(.disabled) }
        let shouldBootstrapDefaultEnablement =
            libraryCloudSyncStatus.isEnabled
            && libraryCloudSyncStatus.bootstrapState == .notStarted
        // First enable on a purged account leaves bootstrap failed, which
        // blocks ordinary passes. Retry the bootstrap without recreating the
        // zone, so it succeeds only once another device has uploaded again.
        let shouldRecheckDeletedCloudLibrary =
            libraryCloudSyncStatus.isEnabled
            && libraryCloudSyncStatus.bootstrapState == .failed
            && libraryCloudSyncStatus.cloudLibraryDeletedByUser
        if shouldResumeInterruptedCloudSyncBootstrap || shouldBootstrapDefaultEnablement
            || shouldRecheckDeletedCloudLibrary
        {
            guard cloudSyncStateController.hasRequiredBootstrapInputs() else {
                recordLibraryCloudSyncSkipped(
                    trigger: trigger,
                    reason: .missingTMDbAPIKey
                )
                return .skipped(.missingTMDbAPIKey)
            }
            shouldResumeInterruptedCloudSyncBootstrap = false
            return await bootstrapLibraryCloudSyncEnablement()
        }

        let taskID = UUID()
        let syncTask = Task {
            await syncCoordinator.syncOutcome(trigger: trigger)
        }
        ordinarySyncTasks[taskID] = syncTask

        let outcome = await withTaskCancellationHandler {
            await syncTask.value
        } onCancel: {
            syncTask.cancel()
        }
        ordinarySyncTasks[taskID] = nil
        guard libraryCloudSyncStatus.isEnabled else { return .skipped(.disabled) }
        if outcome.shouldHandleResult, let syncScheduler {
            syncScheduler.recordExternalSyncResult(outcome.result)
        } else if outcome.shouldHandleResult, outcome.result == .success {
            resetOrdinaryLibrarySyncRetryBackoff()
        }
        return outcome.result
    }

    @discardableResult
    func enableLibraryCloudSync() async -> Bool {
        // Re-enable must not inherit the result of the pass just canceled by
        // the off toggle. Preserve the enabled intent while waiting for cleanup.
        updateLibraryCloudSyncStatus {
            $0.isEnabled = true
            $0.bootstrapState = .running
        }
        await syncCoordinator?.waitUntilCanceledSyncFinishes()
        guard libraryCloudSyncStatus.isEnabled, !Task.isCancelled else { return false }
        return await bootstrapLibraryCloudSyncEnablement().succeeded
    }

    func bootstrapLibraryCloudSyncEnablement(
        isUserRetry: Bool = false,
        recreatingDeletedZone: Bool = false
    ) async -> LibrarySyncCoordinator.SyncResult {
        await bootstrapLibraryCloudSyncEnablementOutcome(
            isUserRetry: isUserRetry,
            recreatingDeletedZone: recreatingDeletedZone
        ).result
    }

    func bootstrapLibraryCloudSyncEnablementOutcome(
        isUserRetry: Bool = false,
        recreatingDeletedZone: Bool = false,
        canHandleResult: Bool = false
    ) async -> LibrarySyncCoordinator.SyncOutcome {
        updateLibraryCloudSyncStatus { status in
            status.isEnabled = true
            status.bootstrapState = .running
            status.lastCompletedScope = nil
            status.pendingConflictSummary = nil
            status.currentPhase = nil
            status.lastFailurePhase = nil
            status.lastFailureReason = nil
            status.lastRetryAfterSeconds = nil
            status.degradedReason = nil
            status.lastResult = nil
        }
        guard cloudSyncStateController.hasRequiredBootstrapInputs() else {
            recordLibraryCloudSyncFailure(
                trigger: .firstEnableBootstrap,
                phase: nil,
                result: .permanentFailure,
                reason: "A TMDb API key is required before iCloud library sync can be enabled.",
                degradedReason: "iCloud library sync enablement is blocked until a TMDb API key is configured."
            )
            updateLibraryCloudSyncStatus { status in
                status.bootstrapState = .failed
            }
            return .init(.permanentFailure, shouldHandleResult: canHandleResult)
        }
        guard let syncCoordinator else {
            recordLibraryCloudSyncFailure(
                trigger: .firstEnableBootstrap,
                phase: nil,
                result: .permanentFailure,
                reason: "The iCloud library sync coordinator was unavailable.",
                degradedReason: "iCloud library sync enablement is blocked because the sync coordinator is unavailable."
            )
            updateLibraryCloudSyncStatus { status in
                status.bootstrapState = .failed
            }
            return .init(.permanentFailure, shouldHandleResult: canHandleResult)
        }
        return await syncCoordinator.bootstrapFirstEnablementOutcome(
            preference: nil, isUserRetry: isUserRetry,
            recreatingDeletedZone: recreatingDeletedZone,
            canHandleResult: canHandleResult
        )
    }

    @discardableResult
    func resolveLibraryCloudSyncConflicts(preference: LibraryCloudSyncConflictPreference) async -> Bool {
        guard cloudSyncStateController.canResolveFirstEnablementConflict(libraryCloudSyncStatus) else {
            return false
        }
        guard let syncCoordinator else { return false }
        return await syncCoordinator.bootstrapFirstEnablement(preference: preference).succeeded
    }

    func cancelLibraryCloudSyncEnablement() {
        guard cloudSyncStateController.canCancelFirstEnablement(libraryCloudSyncStatus) else {
            return
        }
        cancelAllLibraryCloudSyncWork()
        resetLibraryCloudSyncDisabledState(resetRetryState: false)
    }

    func disableLibraryCloudSync() {
        cancelAllLibraryCloudSyncWork()
        resetLibraryCloudSyncDisabledState(resetRetryState: true)
    }

    func resetLibraryCloudSyncAfterBackupRestore() {
        cancelAllLibraryCloudSyncWork()
        syncScheduler?.resetRetryBackoff()
        preferences.clearUnknownCloudSyncedSettingsTypes()
        updateLibraryCloudSyncStatus { status in
            status = .defaultValue
        }
    }

    func resetLibraryCloudSyncChangeTokens() {
        preferences.clearUnknownCloudSyncedSettingsTypes()
        guard let syncCoordinator else {
            CloudLibrarySyncChangeTokenStore().removeAllTokens()
            return
        }
        syncCoordinator.removeAllChangeTokens()
    }

    /// Refetches the iCloud library from scratch and reconciles it with this device.
    ///
    /// `recreatingDeletedZone` saves the iCloud library again after the user
    /// deleted it in iCloud settings. Only the **Upload This Library** action
    /// passes `true`, after the user confirms. The bootstrap then finds an
    /// empty zone and uploads every local entry.
    @discardableResult
    func rebuildLibraryCloudSync(recreatingDeletedZone: Bool = false) async -> Bool {
        cancelAllLibraryCloudSyncWork()
        syncScheduler?.resetRetryBackoff()
        await syncCoordinator?.waitUntilAllSyncFinishes()
        resetLibraryCloudSyncChangeTokens()
        shouldResumeInterruptedCloudSyncBootstrap = false
        updateLibraryCloudSyncStatus { status in
            status.isEnabled = true
            status.bootstrapState = .notStarted
            status.cloudKitAvailability = .unknown
            status.pendingConflictSummary = nil
            status.retryState = .idle
            status.currentPhase = nil
            status.lastResult = nil
            status.lastTrigger = nil
            status.lastAttemptDate = nil
            status.lastSuccessfulSyncDate = nil
            status.lastReconciledCloudSyncedSettingsUpdatedAt = nil
            status.lastFailurePhase = nil
            status.lastFailureReason = nil
            status.lastRetryAfterSeconds = nil
            status.degradedReason = nil
            status.lastCompletedScope = nil
            if recreatingDeletedZone {
                status.cloudLibraryDeletedByUser = false
            }
        }
        return await bootstrapLibraryCloudSyncEnablement(
            isUserRetry: true,
            recreatingDeletedZone: recreatingDeletedZone
        ).succeeded
    }

    /// Resets persisted sync metadata that belonged to a replaced local store.
    ///
    /// Store replacement invalidates any queued local CloudKit mutations and any
    /// previously committed server tokens because both refer to rows that no
    /// longer exist in the fresh store. If sync was enabled, the next sync must
    /// resume through first-enable bootstrap so CloudKit can repopulate the
    /// replacement store from scratch.
    func prepareLibraryCloudSyncAfterPersistentStoreRecovery() {
        cancelAllLibraryCloudSyncWork()
        syncScheduler?.resetRetryBackoff()

        do {
            try syncChangeRecorder.dirtyQueueStore.replaceEntries([])
        } catch {
            libraryStoreLogger.error(
                "Failed to clear persisted iCloud sync dirty work after startup store recovery: \(error.localizedDescription, privacy: .private)"
            )
        }
        resetLibraryCloudSyncChangeTokens()
        rebuildSyncChangeTracking()

        guard libraryCloudSyncStatus.isEnabled else {
            shouldResumeInterruptedCloudSyncBootstrap = false
            return
        }

        updateLibraryCloudSyncStatus { $0.restoration = nil }
        shouldResumeInterruptedCloudSyncBootstrap = true
        updateLibraryCloudSyncStatus { status in
            status.isEnabled = true
            status.bootstrapState = .running
            status.pendingConflictSummary = nil
            status.retryState = .idle
            status.currentPhase = nil
            status.lastResult = nil
            status.lastFailurePhase = nil
            status.lastFailureReason = nil
            status.degradedReason = nil
            status.lastCompletedScope = nil
        }
    }

    private func resetLibraryCloudSyncDisabledState(resetRetryState: Bool) {
        if resetRetryState {
            syncScheduler?.resetRetryBackoff()
        }
        updateLibraryCloudSyncStatus { status in
            status.isEnabled = false
            status.restoration = nil
            status.bootstrapState = .notStarted
            status.pendingConflictSummary = nil
            status.currentPhase = nil
            status.lastResult = .skipped
            status.lastFailurePhase = nil
            status.lastFailureReason = nil
            status.degradedReason = nil
            status.lastCompletedScope = nil
            status.cloudLibraryDeletedByUser = false
            if resetRetryState {
                status.retryState = .idle
            }
        }
    }

    private func cancelOrdinaryLibrarySyncTasks() {
        for syncTask in ordinarySyncTasks.values {
            syncTask.cancel()
        }
        ordinarySyncTasks.removeAll()
    }

    private func cancelAllLibraryCloudSyncWork() {
        cancelOrdinaryLibrarySyncTasks()
        syncCoordinator?.cancelAllSync()
    }

    @discardableResult
    func retryLibraryCloudSync() async -> Bool {
        if libraryCloudSyncStatus.isEnabled,
            libraryCloudSyncStatus.bootstrapState == .failed
                || libraryCloudSyncStatus.bootstrapState == .notStarted
        {
            return await bootstrapLibraryCloudSyncEnablement(isUserRetry: true).succeeded
        }
        return await performLibrarySync(trigger: .manualRetry)
    }

    func libraryCloudSyncPolicyBlockReason() -> LibraryCloudSyncPolicyBlockReason? {
        guard !requiresDuplicateRepair else {
            return .duplicateRepairRequired
        }
        return cloudSyncStateController.policyBlockReason(for: libraryCloudSyncStatus)
    }

    func updateLibraryCloudSyncStatus(_ update: (inout LibraryCloudSyncStatus) -> Void) {
        libraryCloudSyncStatus = cloudSyncStateController.persist(
            libraryCloudSyncStatus,
            updating: update
        )
    }

    func recordLibraryCloudSyncPhase(
        trigger: LibrarySyncCoordinator.Trigger,
        phase: LibraryCloudSyncPhase,
        at date: Date = .now
    ) {
        updateLibraryCloudSyncStatus { status in
            status.currentPhase = phase
            status.lastResult = nil
            status.lastTrigger = trigger.rawValue
            status.lastAttemptDate = date
            status.lastFailurePhase = nil
            status.lastFailureReason = nil
            status.degradedReason = nil
        }
    }

    func recordLibraryCloudSyncSkipped(
        trigger: LibrarySyncCoordinator.Trigger,
        reason: LibraryCloudSyncPolicyBlockReason,
        at date: Date = .now
    ) {
        // A blocked retry is not a new bootstrap attempt. Keep the original
        // failure, operation, and timestamp available for diagnosis.
        guard libraryCloudSyncStatus.bootstrapState != .failed else { return }
        updateLibraryCloudSyncStatus { status in
            status.currentPhase = nil
            status.lastFailurePhase = nil
            status.lastResult = .skipped
            status.lastTrigger = trigger.rawValue
            status.lastAttemptDate = date
            status.lastFailureReason = reason.rawValue
        }
    }

    func recordLibraryCloudSyncCancellation() {
        shouldResumeInterruptedCloudSyncBootstrap = false
        updateLibraryCloudSyncStatus { status in
            if status.bootstrapState == .running {
                status.bootstrapState = .notStarted
            }
            status.currentPhase = nil
        }
    }

    func recordLibraryCloudSyncSuccess(
        trigger: LibrarySyncCoordinator.Trigger,
        completedBootstrap: Bool,
        completedScope: LibraryCloudSyncScope?,
        reconciledCloudSyncedSettingsUpdatedAt: Date?,
        at date: Date = .now
    ) {
        updateLibraryCloudSyncStatus { status in
            if completedBootstrap {
                status.restoration = nil
                status.bootstrapState = .completed
                status.lastCompletedScope = completedScope
            }
            status.currentPhase = nil
            status.lastResult = .success
            status.lastTrigger = trigger.rawValue
            status.lastAttemptDate = date
            status.lastSuccessfulSyncDate = date
            status.lastReconciledCloudSyncedSettingsUpdatedAt =
                reconciledCloudSyncedSettingsUpdatedAt
            status.lastFailurePhase = nil
            status.lastFailureReason = nil
            status.lastRetryAfterSeconds = nil
            status.degradedReason = nil
            status.pendingConflictSummary = nil
            status.cloudLibraryDeletedByUser = false
        }
    }

    func recordLibraryCloudSyncFailure(
        trigger: LibrarySyncCoordinator.Trigger,
        phase: LibraryCloudSyncOperation?,
        result: LibraryCloudSyncResultClass,
        reason: String,
        degradedReason: String? = nil,
        retryAfterSeconds: TimeInterval? = nil,
        at date: Date = .now
    ) {
        updateLibraryCloudSyncStatus { status in
            status.currentPhase = nil
            status.lastResult = result
            status.lastTrigger = trigger.rawValue
            status.lastAttemptDate = date
            status.lastFailurePhase = phase
            status.lastFailureReason = reason
            status.lastRetryAfterSeconds = retryAfterSeconds
            if let degradedReason {
                status.degradedReason = degradedReason
            }
        }
    }

    func recordLibraryCloudSyncConflictNeeded(
        summary: LibraryCloudSyncConflictSummary,
        at date: Date = .now
    ) {
        updateLibraryCloudSyncStatus { status in
            status.bootstrapState = .needsConflictChoice
            status.pendingConflictSummary = summary
            status.currentPhase = nil
            status.lastResult = .conflictChoiceRequired
            status.lastTrigger = LibrarySyncCoordinator.Trigger.firstEnableBootstrap.rawValue
            status.lastAttemptDate = date
            status.lastFailurePhase = nil
            status.lastFailureReason = nil
        }
    }

    func updateLibraryCloudKitAvailability(_ availability: LibraryCloudKitAvailability) {
        updateLibraryCloudSyncStatus { status in
            status.cloudKitAvailability = availability
        }
    }

    func updateLibraryCloudSyncRetryState(_ retryState: LibraryCloudSyncRetryState) {
        updateLibraryCloudSyncStatus { status in
            status.retryState = retryState
        }
    }

    private func resetOrdinaryLibrarySyncRetryBackoff() {
        if let syncScheduler {
            syncScheduler.resetRetryBackoff()
            return
        }
        updateLibraryCloudSyncStatus { status in
            status.retryState = .idle
        }
    }

    func markLibraryCloudSyncDegraded(_ reason: String) {
        updateLibraryCloudSyncStatus { status in
            status.degradedReason = reason
        }
    }

    func configureLibrarySyncCoordinator(
        client: CloudLibrarySyncClient? = nil,
        database: CloudLibrarySyncDatabase? = nil,
        changeTokenStore: CloudLibrarySyncChangeTokenStore = .init(),
        namespaceProvider: (@MainActor () async throws -> CloudLibrarySyncChangeTokenStore.Namespace?)? = nil,
        hydrateMissingEntry: @escaping @MainActor (LibraryEntrySyncSnapshot, LibraryStore) async throws -> AnimeEntry =
            LibrarySyncCoordinator.hydrateMissingEntry,
        dateProvider: @escaping @MainActor @Sendable () -> Date = { .now }
    ) {
        guard allowsCloudSync else { return }
        syncCoordinator = LibrarySyncCoordinator(
            store: self,
            client: client,
            database: database,
            changeTokenStore: changeTokenStore,
            namespaceProvider: namespaceProvider,
            hydrateMissingEntry: hydrateMissingEntry,
            dateProvider: dateProvider
        )
    }

    private func setupLibrarySyncScheduling() {
        guard !dataProvider.inMemory else { return }
        let scheduler = LibrarySyncScheduler(
            hasPendingLocalWork: { [weak self] in
                self?.hasPendingLocalLibrarySyncWork() ?? false
            },
            hasPendingItemRetryWork: { [weak self] in
                self?.hasPendingLibrarySyncItemRetryWork() ?? false
            },
            minimumRetryDelay: { [weak self] in
                self?.libraryCloudSyncStatus.lastRetryAfterSeconds
            },
            syncOutcome: { [weak self] trigger in
                guard let self else { return .init(.permanentFailure) }
                guard let syncCoordinator else { return .init(.permanentFailure) }
                return await syncCoordinator.syncOutcome(trigger: trigger)
            },
            retryStateDidChange: { [weak self] retryState in
                self?.updateLibraryCloudSyncRetryState(retryState)
            },
            degradedStateDidChange: { [weak self] reason in
                self?.markLibraryCloudSyncDegraded(reason)
            }
        )
        syncScheduler = scheduler
        syncChangeRecorder.onDirtyQueueChanged = { [weak scheduler] in
            scheduler?.schedulePendingLocalSync()
        }
    }

    func hasPendingLocalLibrarySyncWork() -> Bool {
        hasPendingLibraryEntrySyncWork() || hasPendingCloudSyncedSettingsSyncWork()
    }

    /// Whether a successful sync left entries that an automatic retry may fix:
    /// uploads CloudKit rejected, or reconstructions that failed for a
    /// retryable reason.
    func hasPendingLibrarySyncItemRetryWork() -> Bool {
        guard libraryCloudSyncStatus.isEnabled else { return false }
        return libraryCloudSyncStatus.rejectedUploadCount > 0
            || libraryCloudSyncStatus.currentPendingReconstructionFailures.contains {
                $0.isPermanent != true && $0.discardDate == nil
            }
    }

    private func hasPendingLibraryEntrySyncWork() -> Bool {
        !syncChangeRecorder.dirtyQueueStore.load().entries.isEmpty
    }

    func hasPendingCloudSyncedSettingsSyncWork() -> Bool {
        guard let updatedAt = preferences.cloudSyncedDefaultsUpdatedAt() else { return false }
        let payload = preferences.loadCloudSyncedSettingsSnapshot(fallbackUpdatedAt: updatedAt).payload
        guard !payload.isEmpty else { return false }
        guard
            let lastReconciledUpdatedAt =
                libraryCloudSyncStatus.lastReconciledCloudSyncedSettingsUpdatedAt
        else {
            return true
        }
        return updatedAt > lastReconciledUpdatedAt
    }

    func setupTMDbAPIConfigurationChangeMonitor() {
        NotificationCenter.default
            .publisher(for: .tmdbAPIConfigurationDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.infoFetcher = .init()
            }
            .store(in: &cancellables)
    }

    private func setupCloudSyncedPreferencesMonitor() {
        NotificationCenter.default
            .publisher(for: UserDefaults.didChangeNotification, object: preferences.notificationObject)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.handleCloudSyncedPreferenceChange()
            }
            .store(in: &cancellables)
    }

    private func handleCloudSyncedPreferenceChange() {
        let currentHash = preferences.cloudSyncedSettingsPayloadHash()
        guard currentHash != lastObservedCloudSyncedPreferencesHash else { return }
        lastObservedCloudSyncedPreferencesHash = currentHash
        if isApplyingRemoteCloudSyncedPreferences {
            libraryStoreLogger.debug(
                "Observed iCloud settings change while applying remote snapshot; refreshed preferences without restamping the local clock."
            )
            reloadPersistedPreferences()
            return
        }

        let updatedAt = Date.now
        preferences.saveCloudSyncedDefaultsUpdatedAt(updatedAt)
        libraryStoreLogger.info(
            "Detected local cloud-synced settings change and updated the local settings clock to \(updatedAt, privacy: .public)."
        )
        reloadPersistedPreferences()
        guard libraryCloudSyncStatus.isEnabled else { return }
        libraryStoreLogger.debug("Scheduled iCloud settings sync for local preference changes.")
        schedulePendingLocalLibrarySync()
    }

    private func schedulePendingLocalLibrarySync() {
        guard let syncScheduler else {
            syncLibrary(trigger: .localChange)
            return
        }
        syncScheduler.schedulePendingLocalSync()
    }

    // MARK: - Shared Helpers

    func applyNewEntryDefaults(to entry: AnimeEntry) {
        let now = Date.now
        entry.updateWatchStatus(defaultNewEntryWatchStatus, at: now)
        entry.markCreatedForLibrary(at: now)
    }
}

#if DEBUG
    extension LibraryStore {
        /// Mock delete, doesn't really touch anything in the persisted data model.
        ///
        /// Restores after 1.5 seconds.
        func mockDeleteEntry(_ entry: AnimeEntry) {
            if let index = library.firstIndex(where: { $0.id == entry.id }) {
                library.remove(at: index)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                    self?.library.insert(entry, at: index)
                }
            }
        }
    }
#endif
