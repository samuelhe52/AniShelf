//
//  LibrarySyncCoordinatorTests+Bootstrap.swift
//  MyAnimeListTests
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/6/12.
//

import CloudKit
import Foundation
import Testing

@testable import DataProvider
@testable import LibrarySync
@testable import MyAnimeList

extension LibrarySyncCoordinatorTests {
    @Test @MainActor func firstEnableBootstrapWithoutRemoteOverlapSeedsAndExportsLocalLibrary() async throws {
        let store = makeStore(
            enabled: false,
            bootstrapState: .notStarted,
            hasTMDbAPIKey: true
        )
        let entry = AnimeEntry(
            name: "Local Only",
            type: .movie,
            tmdbID: 801,
            dateSaved: referenceDate(year: 2026, month: 5, day: 1)
        )
        try store.repository.newEntry(entry)
        try store.syncChangeRecorder.dirtyQueueStore.replaceEntries([])
        store.preferences.saveHideDroppedByDefault(true)
        store.rebuildSyncChangeTracking()

        let client = CloudLibrarySyncClient()
        let exportDate = referenceDate(year: 2026, month: 6, day: 1)
        let database = FakeCloudLibrarySyncDatabase(changes: [makeEmptyChangeBatch()])
        store.configureLibrarySyncCoordinator(
            client: client,
            database: database,
            namespaceProvider: { makeNamespace() },
            dateProvider: { exportDate }
        )

        let succeeded = await store.enableLibraryCloudSync()

        #expect(succeeded)
        #expect(store.libraryCloudSyncStatus.bootstrapState == .completed)
        #expect(store.libraryCloudSyncStatus.lastSuccessfulSyncDate != nil)
        #expect(store.preferences.load().cloudSyncStatus.lastSuccessfulSyncDate != nil)
        #expect(database.savedRecords.count == 2)
        let savedEntryRecord = try #require(
            database.savedRecords.first { $0.recordID == client.recordID(for: entry.libraryIdentity) }
        )
        let savedSnapshot = try savedSnapshot(from: savedEntryRecord, client: client)
        #expect(savedSnapshot.identity == entry.libraryIdentity)
        let savedSettingsRecord = try #require(
            database.savedRecords.first { $0.recordID == client.librarySettingsRecordID }
        )
        let savedSettings = try client.settingsSnapshot(from: savedSettingsRecord)
        #expect(savedSettings.updatedAt == exportDate)
        #expect(savedSettings.payload[.libraryHideDroppedByDefault] == .bool(true))
        #expect(store.preferences.cloudSyncedDefaultsUpdatedAt() == exportDate)
        #expect(store.syncChangeRecorder.dirtyQueueStore.load().entries.isEmpty)
    }

    @Test @MainActor func firstEnableBootstrapClockedOverlapUsesNormalResolutionWithoutPrompting()
        async throws
    {
        let store = makeStore(
            enabled: false,
            bootstrapState: .notStarted,
            hasTMDbAPIKey: true
        )
        let entry = AnimeEntry(
            name: "Clocked Local",
            type: .series,
            tmdbID: 802,
            dateSaved: referenceDate(year: 2026, month: 5, day: 1)
        )
        entry.notes = "Local notes"
        entry.libraryUpdatedAt = referenceDate(year: 2026, month: 5, day: 10)
        entry.trackingUpdatedAt = referenceDate(year: 2026, month: 5, day: 10)
        try store.repository.newEntry(entry)
        try store.syncChangeRecorder.dirtyQueueStore.replaceEntries([])
        store.rebuildSyncChangeTracking()

        let client = CloudLibrarySyncClient()
        let remoteSnapshot = makeSnapshot(
            identity: entry.libraryIdentity,
            tmdbID: entry.tmdbID,
            notes: "Remote notes",
            trackingUpdatedAt: referenceDate(year: 2026, month: 5, day: 2)
        )
        let database = FakeCloudLibrarySyncDatabase(changes: [
            try makeChangeBatch(client: client, snapshots: [remoteSnapshot])
        ])
        store.configureLibrarySyncCoordinator(
            client: client,
            database: database,
            namespaceProvider: { makeNamespace() }
        )

        let succeeded = await store.enableLibraryCloudSync()

        #expect(succeeded)
        #expect(store.libraryCloudSyncStatus.pendingConflictSummary == nil)
        let savedSnapshot = try savedSnapshot(from: try #require(database.savedRecords.first), client: client)
        #expect(savedSnapshot.notes == "Local notes")
        #expect(savedSnapshot.trackingUpdatedAt == referenceDate(year: 2026, month: 5, day: 10))
    }

    @Test @MainActor func firstEnableBootstrapClocklessDifferingOverlapPausesForConflictChoice()
        async throws
    {
        let fixture = try makeClocklessTrackingConflictFixture()

        let succeeded = await fixture.store.enableLibraryCloudSync()

        #expect(!succeeded)
        #expect(fixture.store.libraryCloudSyncStatus.bootstrapState == .needsConflictChoice)
        #expect(fixture.store.libraryCloudSyncStatus.pendingConflictSummary?.entryCount == 1)
        #expect(fixture.store.libraryCloudSyncStatus.pendingConflictSummary?.trackingDomainCount == 1)
        #expect(fixture.database.savedRecords.isEmpty)
        let local = try #require(fixture.store.repository.existingEntry(identity: fixture.identity))
        #expect(local.notes == "Local notes")
    }

    @Test @MainActor func resolvingFirstEnableConflictPreferCloudAppliesRemoteAmbiguousDomain()
        async throws
    {
        let fixture = try makeClocklessTrackingConflictFixture(repeatedRemoteFetches: 2)

        _ = await fixture.store.enableLibraryCloudSync()
        let succeeded = await fixture.store.resolveLibraryCloudSyncConflicts(preference: .preferCloud)

        #expect(succeeded)
        #expect(fixture.store.libraryCloudSyncStatus.bootstrapState == .completed)
        let local = try #require(fixture.store.repository.existingEntry(identity: fixture.identity))
        #expect(local.notes == "Remote notes")
        #expect(local.trackingUpdatedAt == nil)
        #expect(fixture.database.savedRecords.isEmpty)
        #expect(fixture.store.syncChangeRecorder.dirtyQueueStore.load().entries.isEmpty)
    }

    @Test @MainActor func resolvingFirstEnableConflictStillWorksAfterSkippedOrdinarySync()
        async throws
    {
        let fixture = try makeClocklessTrackingConflictFixture(repeatedRemoteFetches: 2)

        _ = await fixture.store.enableLibraryCloudSync()
        let skippedResult = await fixture.store.performLibrarySyncResult(trigger: .foreground)
        let succeeded = await fixture.store.resolveLibraryCloudSyncConflicts(preference: .preferCloud)

        #expect(skippedResult == .skipped(.bootstrapIncomplete))
        #expect(succeeded)
        #expect(fixture.store.libraryCloudSyncStatus.bootstrapState == .completed)
    }

    @Test @MainActor func queuedOrdinarySyncDuringConflictBootstrapWaitsForConflictResolution()
        async throws
    {
        let fixture = try makeClocklessTrackingConflictFixture(repeatedRemoteFetches: 3)
        fixture.database.suspendedFetchCount = 1

        let bootstrapTask = Task { await fixture.store.enableLibraryCloudSync() }
        try await waitForSyncTestCondition("the mock CloudKit fetch to pause") { fixture.database.isFetchSuspended }

        let queuedSyncTask = Task {
            await fixture.store.performLibrarySyncResult(trigger: .foreground)
        }
        try await Task.sleep(nanoseconds: 5_000_000)
        #expect(fixture.store.libraryCloudSyncStatus.bootstrapState == .running)

        fixture.database.resumeSuspendedFetch()
        let bootstrapSucceeded = await bootstrapTask.value
        #expect(!bootstrapSucceeded)
        #expect(fixture.store.libraryCloudSyncStatus.bootstrapState == .needsConflictChoice)

        let resolutionSucceeded = await fixture.store.resolveLibraryCloudSyncConflicts(
            preference: .preferCloud
        )
        let queuedSyncResult = await queuedSyncTask.value

        #expect(resolutionSucceeded)
        #expect(queuedSyncResult == .success)
        #expect(fixture.store.libraryCloudSyncStatus.bootstrapState == .completed)
        #expect(fixture.database.ensureZoneCallCount == 3)
    }

    @Test @MainActor func resolvingFirstEnableConflictPreferLocalStampsAndExportsAmbiguousDomain()
        async throws
    {
        let decisionDate = referenceDate(year: 2026, month: 6, day: 2)
        let fixture = try makeClocklessTrackingConflictFixture(
            repeatedRemoteFetches: 2,
            dateProvider: { decisionDate }
        )

        _ = await fixture.store.enableLibraryCloudSync()
        let succeeded = await fixture.store.resolveLibraryCloudSyncConflicts(preference: .preferLocal)

        #expect(succeeded)
        let local = try #require(fixture.store.repository.existingEntry(identity: fixture.identity))
        #expect(local.notes == "Local notes")
        #expect(local.trackingUpdatedAt == decisionDate)
        #expect(local.libraryUpdatedAt == nil)
        let savedSnapshot = try savedSnapshot(
            from: try #require(fixture.database.savedRecords.first),
            client: fixture.client
        )
        #expect(savedSnapshot.notes == "Local notes")
        #expect(savedSnapshot.trackingUpdatedAt == decisionDate)
    }

    @Test @MainActor func cancelingFirstEnableConflictLeavesSyncDisabledAndAvoidsMutation() async throws {
        let fixture = try makeClocklessTrackingConflictFixture()

        _ = await fixture.store.enableLibraryCloudSync()
        fixture.store.cancelLibraryCloudSyncEnablement()

        #expect(!fixture.store.libraryCloudSyncStatus.isEnabled)
        #expect(fixture.store.libraryCloudSyncStatus.bootstrapState == .notStarted)
        let local = try #require(fixture.store.repository.existingEntry(identity: fixture.identity))
        #expect(local.notes == "Local notes")
        #expect(fixture.database.savedRecords.isEmpty)
    }

    @Test @MainActor func cancelingInFlightFirstEnableBootstrapStopsBeforeExport() async throws {
        let store = makeStore(
            enabled: false,
            bootstrapState: .notStarted,
            hasTMDbAPIKey: true
        )
        let entry = AnimeEntry(
            name: "Cancelable Local",
            type: .movie,
            tmdbID: 804,
            dateSaved: referenceDate(year: 2026, month: 5, day: 1)
        )
        try store.repository.newEntry(entry)
        try store.syncChangeRecorder.dirtyQueueStore.replaceEntries([])
        store.rebuildSyncChangeTracking()

        let database = FakeCloudLibrarySyncDatabase(changes: [makeEmptyChangeBatch()])
        database.suspendNextFetch = true
        store.configureLibrarySyncCoordinator(
            client: CloudLibrarySyncClient(),
            database: database,
            namespaceProvider: { makeNamespace() }
        )

        let bootstrapTask = Task { await store.enableLibraryCloudSync() }
        try await waitForSyncTestCondition("the mock CloudKit fetch to pause") { database.isFetchSuspended }

        store.cancelLibraryCloudSyncEnablement()
        database.resumeSuspendedFetch()
        let succeeded = await bootstrapTask.value

        #expect(!succeeded)
        #expect(!store.libraryCloudSyncStatus.isEnabled)
        // A deliberate cancel must return without recording an outcome, leaving
        // the reset the cancel itself performed intact. If the bootstrap ever
        // stops distinguishing its own cancellation sentinel from an ambient
        // `CancellationError`, this lands on `.failed` with a reason instead.
        #expect(store.libraryCloudSyncStatus.bootstrapState == .notStarted)
        #expect(store.libraryCloudSyncStatus.lastResult == .skipped)
        #expect(store.libraryCloudSyncStatus.lastFailureReason == nil)
        #expect(database.savedRecords.isEmpty)
    }

    @Test @MainActor func backgroundExpirationMakesBootstrapRetryableInSameProcess() async throws {
        let store = makeStore(
            enabled: false,
            bootstrapState: .notStarted,
            hasTMDbAPIKey: true
        )
        let database = FakeCloudLibrarySyncDatabase(
            changes: [makeEmptyChangeBatch(), makeEmptyChangeBatch()]
        )
        database.suspendNextFetch = true
        store.configureLibrarySyncCoordinator(
            client: CloudLibrarySyncClient(),
            database: database,
            namespaceProvider: { makeNamespace() }
        )

        let bootstrapTask = Task {
            await store.bootstrapLibraryCloudSyncEnablement()
        }
        try await waitForSyncTestCondition("the mock CloudKit fetch to pause") { database.isFetchSuspended }

        store.cancelLibrarySyncForBackgroundExpiration()

        #expect(store.libraryCloudSyncStatus.isEnabled)
        #expect(store.libraryCloudSyncStatus.bootstrapState == .notStarted)
        #expect(store.libraryCloudSyncStatus.currentPhase == nil)
        #expect(store.libraryCloudSyncStatus.lastResult == nil)
        #expect(!store.libraryCloudSyncStatus.isSyncInProgress)

        database.resumeSuspendedFetch()
        let cancelledResult = await bootstrapTask.value
        let retryResult = await store.performLibrarySyncResult(trigger: .foreground)

        #expect(cancelledResult == .skipped(.disabled))
        #expect(retryResult == .success)
        #expect(store.libraryCloudSyncStatus.bootstrapState == .completed)
    }

    @Test @MainActor func reenableStartsFreshBootstrapAfterCanceledPassDrains() async throws {
        let store = makeStore(enabled: true, bootstrapState: .notStarted, hasTMDbAPIKey: true)
        let database = FakeCloudLibrarySyncDatabase(changes: [makeEmptyChangeBatch(), makeEmptyChangeBatch()])
        database.suspendNextFetch = true
        store.configureLibrarySyncCoordinator(
            client: CloudLibrarySyncClient(), database: database,
            namespaceProvider: { makeNamespace() }
        )
        let initial = Task { await store.performLibrarySyncResult(trigger: .appLaunch) }
        try await waitForSyncTestCondition("the mock CloudKit fetch to pause") { database.isFetchSuspended }
        store.disableLibraryCloudSync()
        let reenable = Task { await store.enableLibraryCloudSync() }
        try await waitForSyncTestCondition("Cloud Sync to be enabled") { store.libraryCloudSyncStatus.isEnabled }
        #expect(database.ensureZoneCallCount == 1)
        database.resumeSuspendedFetch()
        #expect(await initial.value == .skipped(.disabled))
        #expect(await reenable.value)
        #expect(database.ensureZoneCallCount == 2)
        #expect(database.fetchedChangeTokens.count == 2)
        #expect(database.fetchedChangeTokens.allSatisfy { $0 == nil })
        #expect(store.libraryCloudSyncStatus.bootstrapState == .completed)
    }

    @Test @MainActor func disablingStalledPreparationReleasesBootstrapWithoutCallback() async throws {
        let store = makeStore(enabled: true, bootstrapState: .notStarted, hasTMDbAPIKey: true)
        let database = FakeCloudLibrarySyncDatabase(changes: [])
        let operation = CKFetchRecordZonesOperation(recordZoneIDs: [])
        let pending = CloudLibrarySyncOperation(operation)
        let (started, signal) = AsyncStream<Void>.makeStream()
        database.prepare = {
            try await pending.run {
                signal.yield(())
                signal.finish()
            }
        }
        store.configureLibrarySyncCoordinator(
            client: CloudLibrarySyncClient(), database: database,
            namespaceProvider: { makeNamespace() }
        )
        let initial = Task { await store.performLibrarySyncResult(trigger: .appLaunch) }
        for await _ in started { break }
        store.disableLibraryCloudSync()
        #expect(await initial.value == .skipped(.disabled))
        #expect(operation.isCancelled)
        #expect(!store.libraryCloudSyncStatus.isEnabled)
        #expect(!store.libraryCloudSyncStatus.isSyncInProgress)
        #expect(database.fetchedChangeTokens.isEmpty)
    }

    @Test @MainActor func preparationTimeoutLeavesRetryableSetupFailure() async throws {
        let store = makeStore(enabled: true, bootstrapState: .notStarted, hasTMDbAPIKey: true)
        let database = FakeCloudLibrarySyncDatabase(changes: [])
        database.prepare = {
            let operation = CKFetchRecordZonesOperation(recordZoneIDs: [])
            let pending = CloudLibrarySyncOperation(operation)
            try await pending.run(timeout: 0.01, start: {})
        }
        store.configureLibrarySyncCoordinator(
            client: CloudLibrarySyncClient(), database: database,
            namespaceProvider: { makeNamespace() }
        )
        #expect(await store.performLibrarySyncResult(trigger: .appLaunch) == .retryableFailure)
        #expect(store.libraryCloudSyncStatus.bootstrapState == .failed)
        #expect(store.libraryCloudSyncStatus.lastFailurePhase == .prepareZoneSubscription)
        #expect(!store.libraryCloudSyncStatus.isSyncInProgress)
        database.prepare = nil
        // Reconfigure only the fake remote data; retain the failed store status.
        store.configureLibrarySyncCoordinator(
            client: CloudLibrarySyncClient(),
            database: FakeCloudLibrarySyncDatabase(changes: [makeEmptyChangeBatch()]),
            namespaceProvider: { makeNamespace() }
        )
        #expect(await store.retryLibraryCloudSync())
        #expect(store.libraryCloudSyncStatus.bootstrapState == .completed)
    }

    @Test @MainActor func uploadingAfterCloudDeletionRecreatesZoneAndExportsLibrary() async throws {
        let store = makeSyncReadyStore()
        store.updateLibraryCloudSyncStatus { status in
            status.cloudLibraryDeletedByUser = true
            status.lastResult = .permanentFailure
        }
        let dateSaved = referenceDate(year: 2026, month: 5, day: 1)
        let entries = [
            AnimeEntry(name: "Upload Series", type: .series, tmdbID: 891, dateSaved: dateSaved),
            AnimeEntry(name: "Upload Movie", type: .movie, tmdbID: 892, dateSaved: dateSaved)
        ]
        for entry in entries {
            try store.repository.newEntry(entry)
        }
        try store.syncChangeRecorder.dirtyQueueStore.replaceEntries([])
        store.preferences.saveHideDroppedByDefault(true)
        store.rebuildSyncChangeTracking()
        let client = CloudLibrarySyncClient()
        let database = FakeCloudLibrarySyncDatabase(changes: [makeEmptyChangeBatch(), makeEmptyChangeBatch()])
        store.configureLibrarySyncCoordinator(
            client: client,
            database: database,
            namespaceProvider: { makeNamespace() }
        )

        #expect(await store.rebuildLibraryCloudSync(recreatingDeletedZone: true))

        #expect(database.recreatingUserDeletedZoneRequests == [true])
        #expect(!store.libraryCloudSyncStatus.cloudLibraryDeletedByUser)
        #expect(store.libraryCloudSyncStatus.bootstrapState == .completed)
        #expect(
            Set(database.savedRecords.map(\.recordID))
                == Set(entries.map { client.recordID(for: $0.libraryIdentity) } + [client.librarySettingsRecordID])
        )

        // Rebuild's confirmation does not ask to re-upload deleted data.
        #expect(await store.rebuildLibraryCloudSync())
        #expect(database.recreatingUserDeletedZoneRequests == [true, false])
    }
}
