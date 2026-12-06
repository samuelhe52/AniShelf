//
//  LibrarySyncCoordinatorTestsSupport.swift
//  MyAnimeListTests
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/6/12.
//

import CloudKit
import Foundation
import Synchronization
import Testing

@testable import DataProvider
@testable import LibrarySync
@testable import MyAnimeList

enum HydrationFailure: Error {
    case unavailable
}

@MainActor
func waitForSyncTestCondition(
    _ description: String, sourceLocation: SourceLocation = #_sourceLocation, until condition: () -> Bool
) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now + .seconds(5)
    while !condition() {
        try #require(clock.now < deadline, "Timed out waiting for \(description).", sourceLocation: sourceLocation)
        try await clock.sleep(for: .milliseconds(1))
    }
}

/// Publishes the continuation and the waiting state together, including for off-actor CloudKit fakes.
final class SyncTestSuspension<Value: Sendable>: Sendable {
    private struct Waiter {
        let id: UUID
        let continuation: CheckedContinuation<Value, Never>
        let deadline: Task<Void, Never>
    }

    private let waiter = Mutex<Waiter?>(nil)
    private let timeoutValue: Value

    init(onTimeout timeoutValue: Value) {
        self.timeoutValue = timeoutValue
    }

    var isWaiting: Bool { waiter.withLock { $0 != nil } }

    func pause(_ description: String, sourceLocation: SourceLocation = #_sourceLocation) async -> Value {
        await withCheckedContinuation { continuation in
            let id = UUID()
            waiter.withLock { pending in
                precondition(pending == nil)
                let deadline = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(5))
                    guard !Task.isCancelled, let self, let expired = takeWaiter(id: id) else { return }
                    Issue.record("Timed out waiting to resume \(description).", sourceLocation: sourceLocation)
                    expired.continuation.resume(returning: timeoutValue)
                }
                pending = Waiter(id: id, continuation: continuation, deadline: deadline)
            }
        }
    }

    func resume(returning value: Value) {
        guard let resumed = takeWaiter() else { return }
        resumed.deadline.cancel()
        resumed.continuation.resume(returning: value)
    }

    private func takeWaiter(id: UUID? = nil) -> Waiter? {
        waiter.withLock { pending in
            guard let current = pending, id == nil || current.id == id else { return nil }
            pending = nil
            return current
        }
    }
}

extension SyncTestSuspension where Value == Void {
    convenience init() { self.init(onTimeout: ()) }
    func resume() { resume(returning: ()) }
}

@MainActor
func makeSyncReadyStore() -> LibraryStore {
    makeStore(
        enabled: true,
        bootstrapState: .completed,
        hasTMDbAPIKey: true
    )
}

@MainActor
func makeStore(
    enabled: Bool,
    bootstrapState: LibraryCloudSyncBootstrapState,
    hasTMDbAPIKey: Bool
) -> LibraryStore {
    let suiteName = "LibrarySyncCoordinatorTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defaults.removePersistentDomain(forName: suiteName)
    let preferences = LibraryPreferences(defaults: defaults)
    var status = LibraryCloudSyncStatus.defaultValue
    status.isEnabled = enabled
    status.bootstrapState = bootstrapState
    if bootstrapState == .completed {
        status.lastCompletedScope = makeSyncScope()
    }
    preferences.saveCloudSyncStatus(status)
    return LibraryStore(
        dataProvider: DataProvider(inMemory: true),
        preferences: preferences,
        hasTMDbAPIKey: { hasTMDbAPIKey }
    )
}

struct ClocklessTrackingConflictFixture {
    let store: LibraryStore
    let client: CloudLibrarySyncClient
    let database: FakeCloudLibrarySyncDatabase
    let identity: LibraryEntryIdentity
}

@MainActor
func makeClocklessTrackingConflictFixture(
    repeatedRemoteFetches: Int = 1,
    dateProvider: @escaping @MainActor @Sendable () -> Date = {
        referenceDate(year: 2026, month: 6, day: 1)
    }
) throws -> ClocklessTrackingConflictFixture {
    let store = makeStore(
        enabled: false,
        bootstrapState: .notStarted,
        hasTMDbAPIKey: true
    )
    let entry = AnimeEntry(
        name: "Clockless Local",
        type: .series,
        tmdbID: 803,
        dateSaved: referenceDate(year: 2026, month: 5, day: 1)
    )
    entry.notes = "Local notes"
    entry.libraryUpdatedAt = nil
    entry.trackingUpdatedAt = nil
    try store.repository.newEntry(entry)
    try store.syncChangeRecorder.dirtyQueueStore.replaceEntries([])
    store.rebuildSyncChangeTracking()

    let client = CloudLibrarySyncClient()
    var remoteSnapshot = makeSnapshot(
        identity: entry.libraryIdentity,
        tmdbID: entry.tmdbID,
        notes: "Remote notes",
        trackingUpdatedAt: nil
    )
    remoteSnapshot.libraryUpdatedAt = nil
    let batch = try makeChangeBatch(client: client, snapshots: [remoteSnapshot])
    let database = FakeCloudLibrarySyncDatabase(
        changes: Array(repeating: batch, count: repeatedRemoteFetches)
    )
    store.configureLibrarySyncCoordinator(
        client: client,
        database: database,
        namespaceProvider: { makeNamespace() },
        dateProvider: dateProvider
    )
    return .init(
        store: store,
        client: client,
        database: database,
        identity: entry.libraryIdentity
    )
}

final class FakeCloudLibrarySyncDatabase: CloudLibrarySyncDatabase, @unchecked Sendable {
    private var changes: [CloudLibrarySyncZoneChangeBatch]
    private let successfulSaveRecordIDs: [CKRecord.ID]?
    private let saveErrorsByCallIndex: [Int: any Error]
    private let fetchSuspension = SyncTestSuspension<Void>()
    private let saveSuspension = SyncTestSuspension<Void>()
    private var saveCallCount = 0
    var fetchedChangeTokens: [CKServerChangeToken?] = []
    var savedRecords: [CKRecord] = []
    var saveBatchSizes: [Int] = []
    var prepare: (@Sendable () async throws -> Void)?
    var ensureZoneCallCount = 0
    var recreatingUserDeletedZoneRequests: [Bool] = []
    /// Errors thrown, in order, by the next zone-change fetches.
    var fetchErrors: [any Error] = []
    var suspendNextFetch = false
    var suspendNextSave = false
    var suspendedFetchCount = 0
    var isFetchSuspended: Bool { fetchSuspension.isWaiting }
    var isSaveSuspended: Bool { saveSuspension.isWaiting }

    init(
        changes: [CloudLibrarySyncZoneChangeBatch],
        successfulSaveRecordIDs: [CKRecord.ID]? = nil,
        saveErrorsByCallIndex: [Int: any Error] = [:]
    ) {
        self.changes = changes
        self.successfulSaveRecordIDs = successfulSaveRecordIDs
        self.saveErrorsByCallIndex = saveErrorsByCallIndex
    }

    func ensureZoneAndSubscription(
        zoneID: CKRecordZone.ID,
        subscriptionID: CKSubscription.ID,
        recreatingUserDeletedZone: Bool
    ) async throws {
        ensureZoneCallCount += 1
        recreatingUserDeletedZoneRequests.append(recreatingUserDeletedZone)
        try await prepare?()
    }

    func fetchRecordZoneChanges(
        in zoneID: CKRecordZone.ID,
        since changeToken: CKServerChangeToken?
    ) async throws -> CloudLibrarySyncZoneChangeBatch {
        fetchedChangeTokens.append(changeToken)
        if !fetchErrors.isEmpty {
            throw fetchErrors.removeFirst()
        }
        if suspendNextFetch || suspendedFetchCount > 0 {
            if suspendNextFetch {
                suspendNextFetch = false
            }
            if suspendedFetchCount > 0 {
                suspendedFetchCount -= 1
            }
            await fetchSuspension.pause("the mock CloudKit fetch")
        }
        return changes.removeFirst()
    }

    func fetchRecords(ids: [CKRecord.ID]) async throws -> [CKRecord.ID: CKRecord] {
        [:]
    }

    func save(records: [CKRecord]) async throws -> [CKRecord.ID] {
        saveCallCount += 1
        saveBatchSizes.append(records.count)
        if let error = saveErrorsByCallIndex[saveCallCount] {
            throw error
        }
        savedRecords.append(contentsOf: records)
        if suspendNextSave {
            suspendNextSave = false
            await saveSuspension.pause("the mock CloudKit save")
        }
        return successfulSaveRecordIDs ?? records.map(\.recordID)
    }

    func resumeSuspendedFetch() {
        fetchSuspension.resume()
    }

    func resumeSuspendedSave() {
        saveSuspension.resume()
    }
}

/// Lets one peer upload after another peer's fetch and before its save.
final class InterleavingCloudLibrarySyncDatabase: CloudLibrarySyncDatabase, @unchecked Sendable {
    var cloudRecord: CKRecord
    var savedRecords: [CKRecord] = []
    var beforeNextSave: (@MainActor () async throws -> Void)?

    init(cloudRecord: CKRecord) {
        self.cloudRecord = cloudRecord
    }

    func ensureZoneAndSubscription(
        zoneID: CKRecordZone.ID,
        subscriptionID: CKSubscription.ID,
        recreatingUserDeletedZone: Bool
    ) async throws {}

    func fetchRecordZoneChanges(
        in zoneID: CKRecordZone.ID,
        since changeToken: CKServerChangeToken?
    ) async throws -> CloudLibrarySyncZoneChangeBatch {
        .init(
            modifiedRecordsByID: [cloudRecord.recordID: cloudRecord],
            deletedRecordIDs: [],
            changeToken: makeToken(),
            moreComing: false
        )
    }

    func fetchRecords(ids: [CKRecord.ID]) async throws -> [CKRecord.ID: CKRecord] {
        ids.contains(cloudRecord.recordID) ? [cloudRecord.recordID: cloudRecord] : [:]
    }

    func save(records: [CKRecord]) async throws -> [CKRecord.ID] {
        let interleavedSave = beforeNextSave
        beforeNextSave = nil
        try await interleavedSave?()
        for record in records {
            cloudRecord = record
            savedRecords.append(record)
        }
        return records.map(\.recordID)
    }
}

func makeNamespace() -> CloudLibrarySyncChangeTokenStore.Namespace {
    .init(
        containerIdentifier: CloudLibrarySyncClient.defaultContainerIdentifier,
        accountIdentifier: "test-account"
    )
}

func makeSyncScope(
    namespace: CloudLibrarySyncChangeTokenStore.Namespace = makeNamespace()
) -> LibraryCloudSyncScope {
    LibraryCloudSyncScope(namespace: namespace)
}

func makeToken() -> CKServerChangeToken {
    class_createInstance(CKServerChangeToken.self, 0) as! CKServerChangeToken
}

func makeEmptyChangeBatch() -> CloudLibrarySyncZoneChangeBatch {
    .init(
        modifiedRecordsByID: [:],
        deletedRecordIDs: [],
        changeToken: makeToken(),
        moreComing: false
    )
}

struct RawDirtyQueue: Encodable {
    var schemaVersion: Int
    var entries: [LibraryEntrySyncDirtyQueueEntry]
}

@MainActor
func writeRawDirtyQueueEntries(
    _ entries: [LibraryEntrySyncDirtyQueueEntry],
    in store: LibraryStore
) throws {
    let queue = RawDirtyQueue(
        schemaVersion: LibraryEntrySyncDirtyQueue.currentSchemaVersion,
        entries: entries
    )
    let data = try JSONEncoder().encode(queue)
    try data.write(to: store.syncChangeRecorder.dirtyQueueStore.url)
}

func makeChangeBatch(
    client: CloudLibrarySyncClient,
    snapshots: [LibraryEntrySyncSnapshot]
) throws -> CloudLibrarySyncZoneChangeBatch {
    .init(
        modifiedRecordsByID: Dictionary(
            uniqueKeysWithValues: try snapshots.map { snapshot in
                (client.recordID(for: snapshot.identity), try client.record(from: snapshot))
            }
        ),
        deletedRecordIDs: [],
        changeToken: makeToken(),
        moreComing: false
    )
}

func savedSnapshot(
    from record: CKRecord,
    client: CloudLibrarySyncClient
) throws -> LibraryEntrySyncSnapshot {
    guard case .snapshot(let snapshot) = try client.remoteChange(from: record) else {
        throw SavedRecordError.expectedSnapshot
    }
    return snapshot
}

func makeSnapshot(
    identity: LibraryEntryIdentity,
    tmdbID: Int,
    entryType: AnimeType = .series,
    notes: String = "",
    trackingUpdatedAt: Date? = referenceDate(year: 2026, month: 5, day: 1)
) -> LibraryEntrySyncSnapshot {
    LibraryEntrySyncSnapshot(
        identity: identity,
        tmdbID: tmdbID,
        parentSeriesID: entryType.parentSeriesID,
        seasonNumber: entryType.seasonNumber,
        entryType: entryType,
        onDisplay: true,
        dateSaved: referenceDate(year: 2026, month: 5, day: 1),
        watchStatus: .planToWatch,
        dateStarted: nil,
        dateFinished: nil,
        isDateTrackingEnabled: true,
        score: nil,
        favorite: false,
        notes: notes,
        usingCustomPoster: false,
        customPosterPath: nil,
        episodeProgresses: [],
        libraryUpdatedAt: referenceDate(year: 2026, month: 5, day: 1),
        trackingUpdatedAt: trackingUpdatedAt
    )
}

enum SavedRecordError: Error {
    case expectedSnapshot
}
