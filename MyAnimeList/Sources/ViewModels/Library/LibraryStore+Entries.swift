//
//  LibraryStore+Entries.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/5/7.
//

import DataProvider
import Foundation
import SwiftData

struct EntryMetadataRefreshNotice: Equatable {
    let id = UUID()
    let entryID: PersistentIdentifier
    let parentID: PersistentIdentifier?
    let language: Language
    let changed: Bool
}

extension LibraryStore {
    /// Adds an entry from TMDb. `latestInfoFetcher` replaces the TMDb fetches in tests.
    @discardableResult
    func createNewEntry(
        tmdbID id: Int,
        type: AnimeType,
        categoryIDs: Set<LibraryCategory.ID> = [],
        latestInfoFetcher: LibraryEntryLatestInfoFetcher? = nil
    ) async throws -> AnimeEntry? {
        let identity = LibraryEntryIdentity(entryType: type, tmdbID: id)
        let existingEntry = repository.existingEntry(identity: identity)
        if let existingEntry, existingEntry.onDisplay {
            return try revealExistingEntry(existingEntry)
        }
        libraryStoreLogger.debug("Creating new entry with id: \(id), type: \(type)...")
        let latestInfo =
            if let latestInfoFetcher {
                try await latestInfoFetcher(type, id, language)
            } else {
                try await infoFetcher.latestInfo(
                    entryType: type,
                    tmdbID: id,
                    language: language,
                    posterLanguage: posterLanguage
                )
            }
        var generatedParentSeriesEntry: AnimeEntry?
        if existingEntry == nil, let parentSeriesID = type.parentSeriesID,
            repository.existingEntry(identity: .init(entryType: .series, tmdbID: parentSeriesID)) == nil
        {
            if let latestInfoFetcher {
                let parentInfo = try await latestInfoFetcher(.series, parentSeriesID, language).0
                let parentSeriesEntry = AnimeEntry(fromInfo: parentInfo)
                parentSeriesEntry.setDisplayState(false)
                generatedParentSeriesEntry = parentSeriesEntry
            } else {
                generatedParentSeriesEntry =
                    try await AnimeEntry
                    .generateParentSeriesEntryForSeason(
                        parentSeriesID: parentSeriesID,
                        fetcher: infoFetcher,
                        infoLanguage: language,
                        posterLanguage: posterLanguage)
            }
        }

        // Another window, or a second add of the same show, may have inserted the entry or its
        // parent series while this one awaited TMDb. Recheck both before inserting; nothing
        // suspends between here and the insert, so the check holds (docs-ai 028).
        if let existingEntry = repository.existingEntry(identity: identity) {
            guard !existingEntry.onDisplay else { return try revealExistingEntry(existingEntry) }
            try hydrateExistingEntry(
                existingEntry, from: latestInfo.0, detail: latestInfo.1, categoryIDs: categoryIDs
            )
            return existingEntry
        }
        let entry = AnimeEntry(fromInfo: latestInfo.0)
        applyNewEntryDefaults(to: entry)
        entry.replaceDetail(from: latestInfo.1)
        applySearchCategories(categoryIDs, to: entry)
        if let parentSeriesID = entry.parentSeriesID {
            entry.parentSeriesEntry =
                repository.existingEntry(identity: .init(entryType: .series, tmdbID: parentSeriesID))
                ?? generatedParentSeriesEntry
        }
        try repository.newEntry(entry)
        return entry
    }

    func canRefreshMetadata(for entry: AnimeEntry) -> Bool {
        !isRefreshingMetadata && !restoringParentIDs.contains(entry.id) && entry.onDisplay
    }

    /// Unlike Refresh All, a season and its parent share one fetch and one save.
    func refreshMetadata(for entry: AnimeEntry, toast: ToastCenter) async {
        guard entry.modelContext === dataProvider.sharedModelContainer.mainContext,
            !entry.isDeleted, canRefreshMetadata(for: entry)
        else { return }

        let id = entry.id
        let identity = entry.libraryIdentity
        let container = dataProvider.sharedModelContainer
        let language = self.language
        let posterLanguage = self.posterLanguage
        refreshingEntryID = id
        defer { refreshingEntryID = nil }

        toast.completionState = nil
        let loading = ToastCenter.LoadingMessage.message("Refreshing Metadata…")
        toast.loadingMessage = loading
        defer {
            if toast.loadingMessage?.id == loading.id { toast.loadingMessage = nil }
        }

        do {
            let fetched = try await infoFetcher.latestInfoIncludingParent(
                entryType: entry.type, tmdbID: entry.tmdbID,
                language: language, posterLanguage: posterLanguage
            )
            try Task.checkCancellation()
            guard container === dataProvider.sharedModelContainer,
                self.language == language, self.posterLanguage == posterLanguage,
                entry.modelContext === container.mainContext, !entry.isDeleted, entry.onDisplay,
                entry.libraryIdentity == identity
            else { throw EntryMetadataRefreshError.targetChanged }

            let writer = LibraryMetadataRefreshWriter(modelContainer: container)
            let result = try await performWithDeferredLibrarySaveRefresh {
                let result = try writer.applyEntryRefresh(
                    entryID: id, identity: identity, fetched: fetched.entry, parent: fetched.parent,
                    save: repository.saveLoadedDetail
                )
                repository.recordMetadataWrite(id)
                if let parentID = result.parentID { repository.recordMetadataWrite(parentID) }
                repository.entryRefreshCommitted.send(id)
                if let parentID = result.parentID { repository.entryRefreshCommitted.send(parentID) }
                return result
            }
            lastEntryRefresh = EntryMetadataRefreshNotice(
                entryID: id, parentID: result.parentID, language: language, changed: result.changed
            )
            toast.completionState =
                result.changed
                ? .completed("Metadata refreshed.") : .completed("Metadata was already up to date.")
        } catch {
            libraryStoreLogger.error("Failed to refresh entry metadata: \(error.localizedDescription)")
            toast.completionState = .failed("Could not refresh metadata.")
        }
    }

    /// Refreshes one season whose parent series link is missing; the refresh relinks or inserts the
    /// series (docs-ai 033).
    ///
    /// Tries once per launch and defers to a running Refresh All, which repairs the link itself.
    func restoreMissingParentSeries(for entry: AnimeEntry) async {
        guard !Task.isCancelled, case .season = entry.type, entry.parentSeriesEntry == nil, !isRefreshingAllMetadata,
            refreshingEntryID != entry.id, parentSeriesRestoreAttemptedIDs.insert(entry.id).inserted
        else { return }
        let entryID = entry.id
        restoringParentIDs.insert(entryID)
        defer {
            restoringParentIDs.remove(entryID)
            if Task.isCancelled { parentSeriesRestoreAttemptedIDs.remove(entryID) }
        }
        libraryStoreLogger.info("Restoring the missing parent series of a season entry.")
        let writer = LibraryMetadataRefreshWriter(modelContainer: dataProvider.sharedModelContainer)
        let refresher = LibraryMetadataRefresher(
            repository: repository,
            applyMetadataRefresh: { updates, parentUpdates in
                try Task.checkCancellation()
                return try await writer.apply(updates: updates, parentUpdates: parentUpdates)
            }
        )
        await performWithDeferredLibrarySaveRefresh {
            await refresher.refreshInfos(
                for: [entry],
                fetcher: infoFetcher,
                language: language,
                posterLanguage: posterLanguage,
                options: .init(reporter: .silent, prefetchImages: false)
            )
        }
    }

    /// Shows an entry that already exists, returning `nil` because nothing new was created.
    private func revealExistingEntry(_ existingEntry: AnimeEntry) throws -> AnimeEntry? {
        existingEntry.updateDisplayState(true)
        try repository.save()
        libraryStoreLogger.warning(
            "Entry with id \(existingEntry.tmdbID) already exists in the store. Setting `onDisplay` to `true` and returning..."
        )
        return nil
    }

    func hydrateExistingEntry(
        _ entry: AnimeEntry,
        from info: EntryMetadata,
        detail: AnimeEntryDetailDTO,
        categoryIDs: Set<LibraryCategory.ID> = []
    ) throws {
        entry.replaceMetadata(from: info, preservingCustomPoster: entry.usingCustomPoster)
        entry.replaceDetail(from: detail)
        if entry.userInfo.isEmpty {
            applyNewEntryDefaults(to: entry)
        }
        applySearchCategories(categoryIDs, to: entry)
        entry.updateDisplayState(true)
        try repository.save()
        libraryStoreLogger.info(
            "Hydrated hidden entry \(entry.tmdbID, privacy: .public) and set `onDisplay` to `true`."
        )
    }

    /// Resolve after fetching: another window may have changed the available categories.
    private func applySearchCategories(_ categoryIDs: Set<LibraryCategory.ID>, to entry: AnimeEntry) {
        guard categoriesEnabled, !categoryIDs.isEmpty else { return }
        let destinations = categories.compactMap { categoryIDs.contains($0.id) ? $0.id : nil }
        guard !destinations.isEmpty else { return }
        let memberships = entry.categoryIDs
        if memberships.isEmpty {
            entry.updateCategoryIDs(destinations)
        } else {
            // A restored entry keeps its existing memberships except for deleted categories.
            let known = knownCategoryIDs
            entry.updateCategoryIDs(
                memberships.filter(known.contains) + destinations.filter { !memberships.contains($0) })
        }
    }

    func newEntry(tmdbID id: Int, type: AnimeType) async -> Bool {
        do {
            if let entry = try await createNewEntry(tmdbID: id, type: type) {
                prefetchImagesForDefaultBehavior([entry])
            }
            return true
        } catch {
            libraryStoreLogger.error("Error creating new entry: \(error)")
            ToastCenter.global.completionState = .failed(message: error.localizedDescription)
            return false
        }
    }

    func newEntryFromSearchResults<Sources: Collection<SearchResult>>(
        _ results: Sources,
        categoryIDs: Set<LibraryCategory.ID> = [],
        latestInfoFetcher: LibraryEntryLatestInfoFetcher? = nil
    ) async -> Bool {
        do {
            var createdEntries: [AnimeEntry] = []
            for result in results {
                if let entry = try await createNewEntry(
                    tmdbID: result.tmdbID, type: result.type, categoryIDs: categoryIDs,
                    latestInfoFetcher: latestInfoFetcher
                ) {
                    createdEntries.append(entry)
                }
            }
            prefetchImagesForDefaultBehavior(createdEntries)
            return true
        } catch {
            libraryStoreLogger.error("Error creating new entries from search results: \(error)")
            ToastCenter.global.completionState = .failed(message: error.localizedDescription)
            return false
        }
    }

    func newEntryFromEntryMetadata(_ info: EntryMetadata) {
        do {
            let entry = AnimeEntry(fromInfo: info)
            applyNewEntryDefaults(to: entry)
            try repository.newEntry(entry)
            prefetchImagesForDefaultBehavior([entry])
        } catch {
            libraryStoreLogger.error("Error creating new entry from EntryMetadata: \(error)")
        }
    }

    @discardableResult
    func deleteEntry(_ entry: AnimeEntry) -> Bool {
        let cachedImageKeys =
            entry.childSeasonEntries.isEmpty
            ? LibraryImageCacheService.relatedCacheKeys(for: entry) : []
        do {
            try repository.deleteEntry(entry)
            LibraryImageCacheService.removeCachedImages(cachedImageKeys)
            return true
        } catch {
            libraryStoreLogger.error("Failed to delete entry: \(error)")
            ToastCenter.global.completionState = .failed(message: error.localizedDescription)
            return false
        }
    }

    @discardableResult
    func deleteEntries(_ entries: [AnimeEntry]) -> Bool {
        let selectedIDs = Set(entries.map(\.id))
        let cachedImageKeys = Set(
            entries.flatMap { entry in
                entry.childSeasonEntries.contains(where: { !selectedIDs.contains($0.id) })
                    ? [] : LibraryImageCacheService.relatedCacheKeys(for: entry)
            })
        do {
            try repository.deleteEntries(entries)
            LibraryImageCacheService.removeCachedImages(cachedImageKeys)
            return true
        } catch {
            libraryStoreLogger.error("Failed to delete entries: \(error)")
            ToastCenter.global.completionState = .failed(message: error.localizedDescription)
            return false
        }
    }

    func prefetchImagesForDefaultBehavior<C: Collection>(_ entries: C)
    where C.Element == AnimeEntry {
        guard autoPrefetchImagesOnAddAndRestore else {
            LibraryImageCacheService.promoteCachedThumbnails(for: entries)
            return
        }
        LibraryImageCacheService.prefetchImages(for: entries)
    }
}
