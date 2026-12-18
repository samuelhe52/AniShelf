//
//  LibraryRepository.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/5/7.
//

import Combine
import DataProvider
import Foundation
import LibrarySync
import SwiftData

@MainActor
final class LibraryRepository {
    private let dataProvider: DataProvider
    private let syncChangeRecorder: LibrarySyncChangeRecorder?
    private let transactionSaver: @MainActor (ModelContext) throws -> Void

    /// Invalidate older requests synchronously, before SwiftData merges the save into the UI.
    let entryRefreshCommitted = PassthroughSubject<PersistentIdentifier, Never>()

    let broadcastMetadataCommitted = PassthroughSubject<
        (changed: Set<PersistentIdentifier>, language: Language), Never
    >()

    // A session can reuse an already completed response. Compare when the network
    // call began, not when a second consumer arrived or the response finished.
    private var latestMetadataWrite: [PersistentIdentifier: ContinuousClock.Instant] = [:]
    private var invalidatedAt: ContinuousClock.Instant?

    func invalidateBroadcastRequests() {
        invalidatedAt = .now
        latestMetadataWrite.removeAll()
    }

    func acceptsBroadcast(_ started: ContinuousClock.Instant, for id: PersistentIdentifier) -> Bool {
        if let invalidatedAt, started <= invalidatedAt { return false }
        return latestMetadataWrite[id].map { started > $0 } ?? true
    }

    func recordMetadataWrite(_ id: PersistentIdentifier, at started: ContinuousClock.Instant = .now) {
        latestMetadataWrite[id] = max(started, latestMetadataWrite[id] ?? started)
    }

    func applyBroadcast(
        _ updates: [(BroadcastMetadataTarget, TMDbSeriesBroadcastDetails)], language: Language
    ) throws {
        let writer = LibraryMetadataRefreshWriter(modelContainer: dataProvider.sharedModelContainer)
        try writer.applyBroadcast(updates, language: language, repository: self)
    }

    init(
        dataProvider: DataProvider,
        syncChangeRecorder: LibrarySyncChangeRecorder? = nil,
        transactionSaver: (@MainActor (ModelContext) throws -> Void)? = nil
    ) {
        self.dataProvider = dataProvider
        self.syncChangeRecorder = syncChangeRecorder
        self.transactionSaver = transactionSaver ?? { try $0.save() }
    }

    func visibleLibraryEntries(in context: ModelContext? = nil) throws -> [AnimeEntry] {
        try Self.visibleLibraryEntries(in: context ?? dataProvider.sharedModelContainer.mainContext)
    }

    nonisolated static func visibleLibraryEntries(in context: ModelContext) throws -> [AnimeEntry] {
        try context.fetch(FetchDescriptor(predicate: #Predicate<AnimeEntry> { $0.onDisplay }))
    }

    func newEntry(_ entry: AnimeEntry) throws {
        try dataProvider.dataHandler.newEntry(entry)
    }

    func deleteEntry(_ entry: AnimeEntry) throws {
        try deleteEntries([entry])
    }

    func deleteEntries(_ entries: [AnimeEntry]) throws {
        guard !entries.isEmpty else { return }
        let selectedIDs = Set(entries.map(\.id))
        // Surviving seasons still use their parent for display metadata, so remove
        // the series from the library view without deleting its backing entry.
        let entriesToHide = entries.filter { entry in
            guard case .series = entry.type else { return false }
            return entry.childSeasonEntries.contains { !selectedIDs.contains($0.id) }
        }
        let hiddenIDs = Set(entriesToHide.map(\.id))
        let entriesToDelete = entries.filter { !hiddenIDs.contains($0.id) }
        for entry in entriesToDelete {
            entry.resolveLibraryDisplayFaultsBeforeDeletion()
        }
        let deleteTokens =
            entriesToDelete.isEmpty
            ? nil : try syncChangeRecorder?.recordDeletions(for: entriesToDelete)
        let context = dataProvider.dataHandler.modelContext
        do {
            for entry in entriesToHide {
                entry.updateDisplayState(false)
            }
            for entry in entriesToDelete {
                context.delete(entry)
            }
            try transactionSaver(context)
        } catch {
            context.rollback()
            if let deleteTokens {
                try? syncChangeRecorder?.restoreDeleteRecords(deleteTokens)
            }
            throw error
        }
    }

    func replaceEntry(_ entry: AnimeEntry, inserting replacements: [AnimeEntry]) throws {
        entry.resolveLibraryDisplayFaultsBeforeDeletion()
        var deleteToken: LibrarySyncChangeRecorder.PendingDeleteRestoreToken?
        do {
            deleteToken = try syncChangeRecorder?.recordDeletion(for: entry)
            for replacement in replacements {
                dataProvider.dataHandler.modelContext.insert(replacement)
            }
            dataProvider.dataHandler.modelContext.delete(entry)
            try transactionSaver(dataProvider.dataHandler.modelContext)
        } catch {
            dataProvider.dataHandler.modelContext.rollback()
            if let deleteToken {
                try? syncChangeRecorder?.restoreDeleteRecord(deleteToken)
            }
            throw error
        }
    }

    func clearLibrary() throws {
        let entries = try dataProvider.getAllModels(ofType: AnimeEntry.self)
        // Persist the delete tombstones before mutating SwiftData so a later
        // sync can still observe the deletion intent if the local delete succeeds.
        let deleteTokens = try syncChangeRecorder?.recordDeletions(for: entries)
        do {
            try dataProvider.dataHandler.deleteEntries(entries)
        } catch {
            if let deleteTokens {
                try? syncChangeRecorder?.restoreDeleteRecords(deleteTokens)
            }
            throw error
        }
    }

    func save() throws {
        try dataProvider.dataHandler.modelContext.save()
    }

    /// The sync recorder reads clocks from the editing context. A metadata-only
    /// transaction must not enqueue a draft that happens to be open there.
    func saveLoadedDetail(in context: ModelContext) throws {
        guard context.container === dataProvider.sharedModelContainer,
            context !== dataProvider.sharedModelContainer.mainContext
        else { throw EntryMetadataRefreshError.targetChanged }
        if let syncChangeRecorder {
            try syncChangeRecorder.withSuppressedRecording { try transactionSaver(context) }
        } else {
            try transactionSaver(context)
        }
    }

    func toggleFavorite(_ entry: AnimeEntry) {
        dataProvider.dataHandler.toggleFavorite(entry: entry)
    }

    func insert(_ entry: AnimeEntry) {
        dataProvider.dataHandler.modelContext.insert(entry)
    }

    func existingEntry(identity: LibraryEntryIdentity) -> AnimeEntry? {
        guard let tmdbID = identity.tmdbID else {
            libraryStoreLogger.warning(
                "Failed to parse TMDb ID from library entry \(identity.rawID, privacy: .public).")
            return nil
        }
        do {
            return AnimeEntryDuplicateResolver.preferredEntry(
                from: try matchingEntries(tmdbID: tmdbID)
                    .filter { $0.libraryIdentity == identity }
            )
        } catch {
            libraryStoreLogger.warning(
                "Failed to fetch library entry \(identity.rawID, privacy: .public): \(error.localizedDescription)")
            return nil
        }
    }

    func existingEntry(identityRawID: String) -> AnimeEntry? {
        guard let suffix = identityRawID.split(separator: ":").last,
            let tmdbID = Int(suffix)
        else {
            libraryStoreLogger.warning(
                "Failed to parse TMDb ID from local entry identity \(identityRawID, privacy: .private).")
            return nil
        }
        do {
            return AnimeEntryDuplicateResolver.preferredEntry(
                from: try matchingEntries(tmdbID: tmdbID)
                    .filter { $0.libraryIdentity.rawID == identityRawID }
            )
        } catch {
            libraryStoreLogger.warning(
                "Failed to fetch local entry identity \(identityRawID, privacy: .private): \(error.localizedDescription)"
            )
            return nil
        }
    }

    private func matchingEntries(tmdbID: Int) throws -> [AnimeEntry] {
        try dataProvider.getModels(
            ofType: AnimeEntry.self,
            predicate: #Predicate { $0.tmdbID == tmdbID }
        )
    }
}
