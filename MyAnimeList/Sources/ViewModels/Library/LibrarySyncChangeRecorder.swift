//
//  LibrarySyncChangeRecorder.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/5/30.
//

import DataProvider
import Foundation
import LibrarySync
import SwiftData
import os

fileprivate let syncRecorderLogger = Logger(
    subsystem: .bundleIdentifier,
    category: "LibrarySync.Recorder"
)

/// Watches SwiftData saves and persists the local sync dirty queue.
///
/// The recorder converts `ModelContext.didSave` notifications into upsert or
/// delete queue entries, while also exposing explicit helpers for bulk delete
/// rollback and restore flows.
@MainActor
final class LibrarySyncChangeRecorder {
    /// Restores one previously queued delete if a bulk operation is rolled back.
    struct PendingDeleteRestoreToken {
        var identity: LibraryEntryIdentity
        var previousEntry: LibraryEntrySyncDirtyQueueEntry?
    }

    /// Local baseline clock snapshot used to avoid enqueuing redundant saves.
    private struct ClockBaseline: Equatable {
        var libraryUpdatedAt: Date?
        var trackingUpdatedAt: Date?
        var categoriesUpdatedAt: Date?
        var episodeNoteClocks: [EpisodeNoteAnchor: Date]
        var episodeBookmarkClocks: [EpisodeNoteAnchor: Date]

        init(entry: AnimeEntry) {
            libraryUpdatedAt = entry.libraryUpdatedAt
            trackingUpdatedAt = entry.trackingUpdatedAt
            categoriesUpdatedAt = entry.categoriesUpdatedAt
            episodeNoteClocks = Dictionary(
                uniqueKeysWithValues: entry.storedEpisodeNotes.map { ($0.anchor, $0.updatedAt) })
            episodeBookmarkClocks = Dictionary(
                uniqueKeysWithValues: entry.storedEpisodeBookmarks.map { ($0.anchor, $0.updatedAt) })
        }

        var dirtyAt: Date? {
            [
                libraryUpdatedAt, trackingUpdatedAt, categoriesUpdatedAt,
                episodeNoteClocks.values.max(), episodeBookmarkClocks.values.max()
            ].compactMap(\.self).max()
        }

        func hasAdvanced(since previous: ClockBaseline?) -> Bool {
            guard let previous else {
                return dirtyAt != nil
            }
            return Self.isNewer(libraryUpdatedAt, than: previous.libraryUpdatedAt)
                || Self.isNewer(trackingUpdatedAt, than: previous.trackingUpdatedAt)
                || Self.isNewer(categoriesUpdatedAt, than: previous.categoriesUpdatedAt)
                || episodeNoteClocks.contains { anchor, clock in
                    Self.isNewer(clock, than: previous.episodeNoteClocks[anchor])
                }
                || episodeBookmarkClocks.contains { anchor, clock in
                    Self.isNewer(clock, than: previous.episodeBookmarkClocks[anchor])
                }
        }

        private static func isNewer(_ candidate: Date?, than existing: Date?) -> Bool {
            guard let candidate else { return false }
            guard let existing else { return true }
            return candidate > existing
        }
    }

    let dirtyQueueStore: LibraryEntrySyncDirtyQueueStore
    var onDirtyQueueChanged: (() -> Void)?

    private let dataProvider: DataProvider
    private let notificationCenter: NotificationCenter
    private var saveObserver: ModelContextSaveObserver?
    private var lastSeenClocksByIdentifier: [PersistentIdentifier: ClockBaseline]
    private var suppressionDepth = 0

    /// Creates a recorder for one `DataProvider` store.
    ///
    /// - Parameters:
    ///   - dataProvider: SwiftData backing store to observe.
    ///   - dirtyQueueStore: Optional queue store override for tests.
    ///   - notificationCenter: Notification center used to observe
    ///     `ModelContext.didSave`.
    init(
        dataProvider: DataProvider,
        dirtyQueueStore: LibraryEntrySyncDirtyQueueStore? = nil,
        notificationCenter: NotificationCenter = .default
    ) {
        self.dataProvider = dataProvider
        self.notificationCenter = notificationCenter
        self.dirtyQueueStore = dirtyQueueStore ?? Self.makeDefaultDirtyQueueStore(for: dataProvider)
        self.lastSeenClocksByIdentifier = Self.makeBaseline(from: dataProvider)
        observeSaves()
    }

    /// Rebuilds the in-memory clock baseline from the current store contents.
    func rebuildBaseline() {
        lastSeenClocksByIdentifier = Self.makeBaseline(from: dataProvider)
        syncRecorderLogger.debug(
            "Rebuilt iCloud sync change recorder baseline with \(self.lastSeenClocksByIdentifier.count, privacy: .public) entries."
        )
    }

    /// Executes a synchronous operation without recording queue mutations.
    func withSuppressedRecording<T>(_ operation: () throws -> T) rethrows -> T {
        suppressionDepth += 1
        defer { suppressionDepth -= 1 }
        return try operation()
    }

    /// Executes an asynchronous operation without recording queue mutations.
    func withSuppressedRecordingAsync<T>(_ operation: () async throws -> T) async rethrows -> T {
        suppressionDepth += 1
        defer { suppressionDepth -= 1 }
        return try await operation()
    }

    /// Queues a tombstone for a single deleted entry.
    ///
    /// - Returns: A restore token that can put the previous queue entry back if
    ///   the delete must be rolled back.
    func recordDeletion(
        for entry: AnimeEntry,
        deletedAt: Date = .now
    ) throws -> PendingDeleteRestoreToken {
        let pendingDelete = LibraryEntrySyncPendingDelete(
            tombstone: LibraryEntrySyncTombstone(entry: entry, deletedAt: deletedAt)
        )
        let previousEntry: LibraryEntrySyncDirtyQueueEntry?
        do {
            previousEntry = try dirtyQueueStore.setPendingDelete(pendingDelete)
        } catch {
            syncRecorderLogger.error(
                "Failed to queue an iCloud sync delete for \(pendingDelete.identity.rawID, privacy: .private): \(error.localizedDescription, privacy: .private)"
            )
            throw error
        }
        syncRecorderLogger.info(
            "Queued iCloud sync delete for \(pendingDelete.identity.rawID, privacy: .private) at \(pendingDelete.tombstone.deletedAt, privacy: .public)."
        )
        onDirtyQueueChanged?()
        return .init(identity: pendingDelete.identity, previousEntry: previousEntry)
    }

    /// Queues tombstones for a bulk delete as one atomic queue rewrite.
    ///
    /// - Returns: Restore tokens in the same order as the input entries.
    func recordDeletions(
        for entries: [AnimeEntry],
        deletedAt: Date = .now
    ) throws -> [PendingDeleteRestoreToken] {
        // Stage the full queue mutation first so bulk delete tombstones are
        // either all persisted together or not written at all.
        let initialQueue = dirtyQueueStore.load()
        var entriesByID = initialQueue.entries.reduce(into: [String: LibraryEntrySyncDirtyQueueEntry]()) {
            partialResult, entry in
            partialResult[entry.identity.rawID] = entry
        }

        let tokens = entries.map { entry -> PendingDeleteRestoreToken in
            let pendingDelete = LibraryEntrySyncPendingDelete(
                tombstone: LibraryEntrySyncTombstone(entry: entry, deletedAt: deletedAt)
            )
            let previousEntry = entriesByID[pendingDelete.identity.rawID]
            if case .delete(let previousDelete) = previousEntry,
                previousDelete.tombstone.deletedAt >= pendingDelete.tombstone.deletedAt
            {
                return .init(identity: pendingDelete.identity, previousEntry: previousEntry)
            }

            entriesByID[pendingDelete.identity.rawID] = .delete(pendingDelete)
            return .init(identity: pendingDelete.identity, previousEntry: previousEntry)
        }

        do {
            try dirtyQueueStore.replaceEntries(Array(entriesByID.values))
        } catch {
            syncRecorderLogger.error(
                "Failed to queue \(tokens.count, privacy: .public) iCloud sync deletes: \(error.localizedDescription, privacy: .private)"
            )
            throw error
        }
        for entry in entries {
            syncRecorderLogger.info(
                "Queued iCloud sync delete for \(entry.libraryIdentity.rawID, privacy: .private) at \(deletedAt, privacy: .public)."
            )
        }
        if !entries.isEmpty {
            onDirtyQueueChanged?()
        }
        return tokens
    }

    /// Restores one delete queue entry captured by `recordDeletion`.
    func restoreDeleteRecord(_ token: PendingDeleteRestoreToken) throws {
        do {
            try dirtyQueueStore.replaceEntry(token.previousEntry, for: token.identity)
        } catch {
            syncRecorderLogger.error(
                "Failed to restore the dirty queue for \(token.identity.rawID, privacy: .private): \(error.localizedDescription, privacy: .private)"
            )
            throw error
        }
        syncRecorderLogger.info(
            "Restored the previous iCloud sync dirty queue state for \(token.identity.rawID, privacy: .private)."
        )
    }

    /// Restores a bulk delete queue mutation as a single queue rewrite.
    func restoreDeleteRecords(_ tokens: [PendingDeleteRestoreToken]) throws {
        // Roll back the bulk delete queue mutation as a single queue rewrite so
        // we do not leave partially restored tombstones on disk.
        var entriesByID = dirtyQueueStore.load().entries.reduce(into: [String: LibraryEntrySyncDirtyQueueEntry]()) {
            partialResult, entry in
            partialResult[entry.identity.rawID] = entry
        }

        for token in tokens.reversed() {
            if let previousEntry = token.previousEntry {
                entriesByID[token.identity.rawID] = previousEntry
            } else {
                entriesByID.removeValue(forKey: token.identity.rawID)
            }
        }

        do {
            try dirtyQueueStore.replaceEntries(Array(entriesByID.values))
        } catch {
            syncRecorderLogger.error(
                "Failed to restore \(tokens.count, privacy: .public) dirty queue entries after a delete rollback: \(error.localizedDescription, privacy: .private)"
            )
            throw error
        }
        syncRecorderLogger.info(
            "Restored the previous iCloud sync dirty queue state for \(tokens.count, privacy: .public) entries."
        )
    }

    /// Converts one `didSave` notification into queue mutations.
    func processSaveNotification(_ notification: Notification) {
        processSaveNotificationChanges(.init(from: notification))
    }

    /// Converts one `didSave` notification payload into queue mutations.
    private func processSaveNotificationChanges(_ changes: ModelContextSaveChanges) {
        let insertedIdentifiers = changes.insertedIdentifiers
        let updatedIdentifiers = changes.updatedIdentifiers
        let deletedIdentifiers = changes.deletedIdentifiers
        guard suppressionDepth == 0 else { return }

        for identifier in deletedIdentifiers {
            lastSeenClocksByIdentifier.removeValue(forKey: identifier)
        }

        let observedIdentifiers = insertedIdentifiers.union(updatedIdentifiers)
        var pendingUpserts: [LibraryEntrySyncPendingUpsert] = []
        var pendingBaselines: [PersistentIdentifier: ClockBaseline] = [:]

        for identifier in observedIdentifiers {
            guard let entry = dataProvider.dataHandler[identifier, as: AnimeEntry.self] else {
                lastSeenClocksByIdentifier.removeValue(forKey: identifier)
                continue
            }

            let currentBaseline = ClockBaseline(entry: entry)
            let previousBaseline = lastSeenClocksByIdentifier[identifier]

            guard entry.id == identifier else {
                syncRecorderLogger.debug(
                    "Skipped iCloud sync change recording for save id \(String(describing: identifier), privacy: .public) because it resolved to entry id \(String(describing: entry.id), privacy: .public)."
                )
                lastSeenClocksByIdentifier.removeValue(forKey: identifier)
                continue
            }

            guard currentBaseline.hasAdvanced(since: previousBaseline) else {
                lastSeenClocksByIdentifier[identifier] = currentBaseline
                continue
            }
            guard let dirtyAt = currentBaseline.dirtyAt else {
                lastSeenClocksByIdentifier[identifier] = currentBaseline
                continue
            }

            pendingUpserts.append(.init(identity: entry.libraryIdentity, dirtyAt: dirtyAt))
            pendingBaselines[identifier] = currentBaseline
        }

        guard !pendingUpserts.isEmpty else { return }
        // Field clocks can stay flat when an episode value carries a future clock, so
        // each detected edit must outrank the queued upsert an in-flight export
        // would otherwise remove.
        let queue = dirtyQueueStore.load()
        pendingUpserts = pendingUpserts.map { upsert in
            guard case .upsert(let queued) = queue.entry(for: upsert.identity) else { return upsert }
            return .init(
                identity: upsert.identity,
                dirtyAt: LibrarySyncTimestamp.next(upsert.dirtyAt, after: queued.dirtyAt)
            )
        }
        do {
            try dirtyQueueStore.setPendingUpserts(pendingUpserts)
            lastSeenClocksByIdentifier.merge(pendingBaselines) { _, current in current }
            syncRecorderLogger.info(
                "Queued \(pendingUpserts.count, privacy: .public) iCloud sync upserts from one save."
            )
            onDirtyQueueChanged?()
        } catch {
            // Keep every previous baseline so the whole batch remains retryable.
            syncRecorderLogger.error(
                "Failed to queue \(pendingUpserts.count, privacy: .public) iCloud sync upserts: \(error.localizedDescription, privacy: .private)"
            )
        }
    }

    /// Subscribes to SwiftData save notifications and routes them to recording.
    private func observeSaves() {
        saveObserver = ModelContextSaveObserver(notificationCenter: notificationCenter) { [weak self] changes in
            self?.processSaveNotificationChanges(changes)
        }
    }

    /// Builds the initial clock baseline from the current library contents.
    private static func makeBaseline(from dataProvider: DataProvider) -> [PersistentIdentifier: ClockBaseline] {
        guard let entries = try? dataProvider.getAllModels(ofType: AnimeEntry.self) else {
            return [:]
        }

        return entries.reduce(into: [PersistentIdentifier: ClockBaseline]()) { partialResult, entry in
            partialResult[entry.id] = ClockBaseline(entry: entry)
        }
    }

    /// Picks an on-disk or temporary dirty-queue store for the current backing mode.
    private static func makeDefaultDirtyQueueStore(for dataProvider: DataProvider) -> LibraryEntrySyncDirtyQueueStore {
        guard !dataProvider.isAppLibrary else {
            return .init()
        }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AniShelf.LibrarySync.\(UUID().uuidString).json")
        return .init(url: tempURL)
    }
}
