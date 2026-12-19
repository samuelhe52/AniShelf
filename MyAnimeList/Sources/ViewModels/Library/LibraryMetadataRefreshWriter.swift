//
//  LibraryMetadataRefreshWriter.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/6/11.
//

import DataProvider
import Foundation
import SwiftData

struct LibraryMetadataRefreshUpdate: Sendable {
    var entryID: PersistentIdentifier
    var info: EntryMetadata
    var detail: AnimeEntryDetailDTO
    /// Keeps a user's selected poster intact while replacing TMDb-owned metadata.
    var preservingCustomPoster: Bool
    /// The selected poster path to continue prefetching when `preservingCustomPoster` is true.
    var customPosterPath: String? = nil
}

struct LibraryMetadataRefreshParentUpdate: Sendable {
    var childEntryID: PersistentIdentifier
    var parentSeriesID: Int
    var parentInfo: EntryMetadata?
    var parentDetail: AnimeEntryDetailDTO?
}

struct LibraryMetadataRefreshApplyResult: Sendable {
    var writtenCount: Int
    var skippedCount: Int
}

enum EntryMetadataRefreshError: Error {
    case targetChanged
}

struct LibraryMetadataRefreshWriter: Sendable {
    let modelContainer: ModelContainer

    /// Keep the final identity check and save synchronous with respect to other windows.
    /// A separate context leaves pending user edits out of this transaction.
    @MainActor
    func applyEntryRefresh(
        entryID: PersistentIdentifier, identity: LibraryEntryIdentity,
        fetched: (EntryMetadata, AnimeEntryDetailDTO), parent: (EntryMetadata, AnimeEntryDetailDTO)?,
        save: @MainActor (ModelContext) throws -> Void
    ) throws -> (changed: Bool, parentID: PersistentIdentifier?) {
        let context = ModelContext(modelContainer)
        context.autosaveEnabled = false
        guard let target = try entry(for: entryID, in: context), target.onDisplay,
            target.libraryIdentity == identity,
            LibraryEntryIdentity(entryType: fetched.0.type, tmdbID: fetched.0.tmdbID) == identity
        else { throw EntryMetadataRefreshError.targetChanged }

        if let seriesID = identity.parentSeriesID {
            guard let (info, detail) = parent, info.type == .series, info.tmdbID == seriesID else {
                throw EntryMetadataRefreshError.targetChanged
            }
            let series: AnimeEntry
            if let linked = target.parentSeriesEntry, linked.type == .series, linked.tmdbID == seriesID {
                series = linked
            } else if let existing = try existingEntry(tmdbID: seriesID, in: context) {
                series = existing
                target.parentSeriesEntry = series
            } else {
                series = AnimeEntry(fromInfo: info)
                series.setDisplayState(false)
                context.insert(series)
                target.parentSeriesEntry = series
            }
            series.applyRefresh(info: info, detail: detail, replaceGraphIn: context)
        }
        target.applyRefresh(info: fetched.0, detail: fetched.1, replaceGraphIn: context)
        let changed = context.hasChanges
        if changed {
            try saveReplacingDetails(of: target, in: context, save: save)
            mergeIntoRegisteredEntry(target, info: fetched.0)
            if let series = target.parentSeriesEntry, let parent {
                mergeIntoRegisteredEntry(series, info: parent.0)
            }
        }
        return (changed, target.parentSeriesEntry?.id)
    }

    /// Detail loads do not fetch translation dictionaries or poster choices. Start from
    /// each stored row so those fields survive, including edits made during the request.
    @MainActor
    func applyDetailLoad(
        to displayed: AnimeEntry, response: EntryDetailResponse, language: Language,
        save: @MainActor (ModelContext) throws -> Void
    ) throws -> AnimeEntryDetail {
        let context = ModelContext(modelContainer)
        context.autosaveEnabled = false
        guard displayed.modelContext === modelContainer.mainContext,
            let target = try entry(for: displayed.id, in: context), target.onDisplay,
            target.libraryIdentity == displayed.libraryIdentity,
            target.parentSeriesEntry?.id == displayed.parentSeriesEntry?.id
        else { throw EntryMetadataRefreshError.targetChanged }

        var detail = response.detail
        var info = target.entryMetadata
        let parent = target.parentSeriesEntry
        if let parent {
            guard parent.type == .series, parent.tmdbID == target.type.parentSeriesID else {
                throw EntryMetadataRefreshError.targetChanged
            }
            var series = parent.entryMetadata
            series.applyDetailFields(
                name: detail.title, overview: response.parentOverview, date: response.parentAirDate,
                link: detail.primaryLinkURL, language: language
            )
            detail.title = series.name
            if !parent.matchesRefreshMetadata(series) {
                parent.replaceMetadata(from: series, preservingCustomPoster: true)
            }
            if let existing = parent.detail, existing.language == detail.language {
                if existing.title != series.name { existing.title = series.name }
                if response.parentOverview?.nilIfEmpty != nil, existing.overview != series.overview {
                    existing.overview = series.overview
                }
                if let date = response.parentAirDate, existing.airDate != date { existing.airDate = date }
                if let link = detail.primaryLinkURL, existing.primaryLinkURL != link { existing.primaryLinkURL = link }
            }
        }
        info.applyDetailFields(
            name: target.isSeason ? detail.subtitle : detail.title, overview: detail.overview,
            date: detail.airDate, link: detail.primaryLinkURL, language: language
        )
        if target.isSeason {
            detail.subtitle = info.name
        } else {
            detail.title = info.name
        }
        if detail.overview?.nilIfEmpty != nil { detail.overview = info.overview }
        target.applyRefresh(info: info, detail: detail, replaceGraphIn: context)
        if context.hasChanges { try saveReplacingDetails(of: target, in: context, save: save) }

        // The first detail relationship can still be nil on the main context when
        // save returns. Adopt the saved root before the session reads it for counts.
        mergeSavedEntry(target, info: info, into: displayed)
        if let parent, let displayedParent = displayed.parentSeriesEntry {
            mergeSavedEntry(parent, info: parent.entryMetadata, into: displayedParent)
        }
        guard let saved = displayed.detail else { throw EntryMetadataRefreshError.targetChanged }
        return saved
    }

    /// Assigning a replacement updates the old root's inverse. Unlink it while
    /// it still exists, before the isolated save deletes it. No suspension or
    /// main-context save may occur between unlinking and adopting the new root.
    @MainActor
    private func saveReplacingDetails(
        of target: AnimeEntry, in context: ModelContext, save: @MainActor (ModelContext) throws -> Void
    ) throws {
        let main = modelContainer.mainContext
        var detached: [(AnimeEntry, AnimeEntryDetail)] = []
        for row in [target, target.parentSeriesEntry].compactMap({ $0 }) {
            guard let edited: AnimeEntry = main.registeredModel(for: row.id), !edited.isDeleted,
                let previous = edited.detail, row.detail?.persistentModelID != previous.persistentModelID
            else { continue }
            detached.append((edited, previous))
            edited.detail = nil
        }
        do {
            try save(context)
        } catch {
            for (entry, previous) in detached { entry.detail = previous }
            throw error
        }
    }

    /// SwiftData may not have merged the relationships when the refresh notice is sent.
    /// Reuse the saved objects; replacing the detail here would insert it twice.
    @MainActor
    private func mergeIntoRegisteredEntry(_ saved: AnimeEntry, info: EntryMetadata) {
        let main = modelContainer.mainContext
        guard let edited: AnimeEntry = main.registeredModel(for: saved.id), !edited.isDeleted
        else { return }
        mergeSavedEntry(saved, info: info, into: edited)
    }

    @MainActor
    private func mergeSavedEntry(_ saved: AnimeEntry, info: EntryMetadata, into edited: AnimeEntry) {
        let main = modelContainer.mainContext
        if !edited.matchesRefreshMetadata(info) {
            edited.replaceMetadata(from: info, preservingCustomPoster: true)
        }
        if let detail = saved.detail, edited.detail?.persistentModelID != detail.persistentModelID {
            edited.detail = main.model(for: detail.persistentModelID) as? AnimeEntryDetail
        }
        if edited.parentSeriesEntry?.id != saved.parentSeriesEntry?.id {
            edited.parentSeriesEntry = saved.parentSeriesEntry.flatMap { main.model(for: $0.id) as? AnimeEntry }
        }
    }

    func apply(
        updates: [LibraryMetadataRefreshUpdate],
        parentUpdates: [LibraryMetadataRefreshParentUpdate]
    ) async throws -> LibraryMetadataRefreshApplyResult {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let modelContext = ModelContext(modelContainer)
                do {
                    let result = try apply(
                        updates: updates,
                        parentUpdates: parentUpdates,
                        in: modelContext
                    )
                    continuation.resume(returning: result)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func apply(
        updates: [LibraryMetadataRefreshUpdate],
        parentUpdates: [LibraryMetadataRefreshParentUpdate],
        in modelContext: ModelContext
    ) throws -> LibraryMetadataRefreshApplyResult {
        assert(!Thread.isMainThread, "Metadata refresh should not run on the main thread.")
        do {
            var entriesByID: [PersistentIdentifier: AnimeEntry] = [:]
            var hasChanges = false
            var skippedIDs: Set<PersistentIdentifier> = []
            var writtenIDs: Set<PersistentIdentifier> = []

            for update in updates {
                guard let entry = try entry(for: update.entryID, in: modelContext) else { continue }
                entriesByID[update.entryID] = entry

                guard entry.applyRefresh(info: update.info, detail: update.detail) else {
                    skippedIDs.insert(update.entryID)
                    continue
                }
                hasChanges = true
                writtenIDs.insert(update.entryID)
            }

            for parentUpdate in parentUpdates {
                let fetchedChildEntry: AnimeEntry?
                if let cachedEntry = entriesByID[parentUpdate.childEntryID] {
                    fetchedChildEntry = cachedEntry
                } else {
                    fetchedChildEntry = try entry(for: parentUpdate.childEntryID, in: modelContext)
                }

                guard let childEntry = fetchedChildEntry else { continue }

                guard childEntry.type.parentSeriesID == parentUpdate.parentSeriesID else {
                    continue
                }

                if childEntry.parentSeriesEntry?.libraryIdentity
                    == LibraryEntryIdentity(entryType: .series, tmdbID: parentUpdate.parentSeriesID)
                {
                    continue
                }

                let parentEntry: AnimeEntry?
                if let existingParent = try existingEntry(
                    tmdbID: parentUpdate.parentSeriesID,
                    in: modelContext
                ) {
                    parentEntry = existingParent
                } else if let parentInfo = parentUpdate.parentInfo,
                    let parentDetail = parentUpdate.parentDetail,
                    parentInfo.type == .series,
                    parentInfo.tmdbID == parentUpdate.parentSeriesID
                {
                    let insertedParent = AnimeEntry(fromInfo: parentInfo)
                    insertedParent.setDisplayState(false)
                    insertedParent.replaceDetail(from: parentDetail)
                    modelContext.insert(insertedParent)
                    parentEntry = insertedParent
                } else {
                    parentEntry = nil
                }

                if let parentEntry {
                    childEntry.parentSeriesEntry = parentEntry
                    hasChanges = true
                    skippedIDs.remove(parentUpdate.childEntryID)
                    writtenIDs.insert(parentUpdate.childEntryID)
                }
            }

            if hasChanges {
                try modelContext.save()
            }
            return LibraryMetadataRefreshApplyResult(
                writtenCount: writtenIDs.count,
                skippedCount: skippedIDs.count
            )
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    func entry(
        for id: PersistentIdentifier,
        in modelContext: ModelContext
    ) throws -> AnimeEntry? {
        var descriptor = FetchDescriptor(
            predicate: #Predicate<AnimeEntry> { entry in
                entry.persistentModelID == id
            }
        )
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func existingEntry(
        tmdbID: Int,
        in modelContext: ModelContext
    ) throws -> AnimeEntry? {
        let descriptor = FetchDescriptor(
            predicate: #Predicate<AnimeEntry> { entry in
                entry.tmdbID == tmdbID
            }
        )
        return AnimeEntryDuplicateResolver.preferredEntry(
            from: try modelContext.fetch(descriptor).filter {
                $0.libraryIdentity == LibraryEntryIdentity(entryType: .series, tmdbID: tmdbID)
            }
        )
    }
}

extension AnimeEntry {
    @discardableResult
    fileprivate func applyRefresh(
        info: EntryMetadata, detail: AnimeEntryDetailDTO, replaceGraphIn context: ModelContext? = nil
    ) -> Bool {
        let metadataChanged = !matchesRefreshMetadata(info)
        let detailChanged = !LibraryMetadataRefreshDetailComparator.matches(existing: self.detail, fetched: detail)
        let clearParent = info.type.parentSeriesID == nil && parentSeriesEntry != nil
        if metadataChanged {
            // A poster chosen while TMDb was loading belongs to the user, not the response.
            replaceMetadata(from: info, preservingCustomPoster: true)
        }
        if detailChanged {
            if let context, let previous = self.detail {
                // An open detail can retain faults for children that an in-place rewrite deletes.
                // Swap the root so the UI reads all five collections from the same save.
                let replacement = AnimeEntryDetail(from: detail)
                context.insert(replacement)
                self.detail = replacement
                context.delete(previous)
            } else {
                replaceDetail(from: detail)
            }
        }
        if clearParent { parentSeriesEntry = nil }
        return metadataChanged || detailChanged || clearParent
    }

    fileprivate func matchesRefreshMetadata(_ info: EntryMetadata) -> Bool {
        var persistedMetadata = entryMetadata
        var fetchedMetadata = info
        // Entry-level metadata does not persist logos; refreshed logos are compared through
        // AnimeEntryDetail.logoImagePath instead.
        persistedMetadata.logoPath = nil
        fetchedMetadata.logoPath = nil
        return persistedMetadata == fetchedMetadata
    }
}

extension EntryMetadata {
    mutating func applyDetailFields(
        name: String?, overview: String?, date: Date?, link: URL?, language: Language
    ) {
        // A localized endpoint can return the original text. Only prefer a saved
        // translation when we can identify that fallback, or the response is empty.
        func localized(_ value: String?, translations: [String: String]) -> String? {
            let known = translations[language.rawValueWithRegion]?.nilIfEmpty
            guard let value = value?.nilIfEmpty else { return known }
            if let known, let original = originalLanguageCode.flatMap(Language.init(rawValue:)),
                original != language, translations[original.rawValueWithRegion] == value
            {
                return known
            }
            return value
        }
        if let name = localized(name, translations: nameTranslations) { self.name = name }
        if let overview = localized(overview, translations: overviewTranslations) { self.overview = overview }
        if let date { onAirDate = date }
        if let link { linkToDetails = link }
    }
}
