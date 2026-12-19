//
//  LibraryMetadataRefreshWriter+Broadcast.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/18.
//

import DataProvider
import Foundation
import SwiftData

/// Keep the requesting row and parent link across the fetch because a TMDb ID survives deletion and re-addition.
@MainActor
struct BroadcastMetadataTarget {
    let entry: AnimeEntry
    let id: PersistentIdentifier
    let identity: LibraryEntryIdentity
    let parentID: PersistentIdentifier?
    let started = ContinuousClock.now

    init(_ entry: AnimeEntry) {
        self.entry = entry
        id = entry.id
        identity = entry.libraryIdentity
        parentID = entry.parentSeriesEntry?.id
    }

    func matches(_ row: AnimeEntry) -> Bool {
        !row.isDeleted && row.onDisplay && row.id == id && row.libraryIdentity == identity
            && row.parentSeriesEntry?.id == parentID
    }
}

@MainActor
extension LibraryMetadataRefreshWriter {
    /// Commit a Timeline batch or one Details response without saving user drafts.
    func applyBroadcast(
        _ updates: [(BroadcastMetadataTarget, TMDbSeriesBroadcastDetails)],
        language: Language, repository: LibraryRepository
    ) throws {
        let context = ModelContext(modelContainer)
        context.autosaveEnabled = false
        var accepted: [PersistentIdentifier: ContinuousClock.Instant] = [:]
        var changes: [(AnimeEntry, TMDbSeriesBroadcastDetails)] = []

        for (target, details) in updates {
            let started = details.metadata?.requestedAt ?? target.started
            guard details.metadata?.language == nil || details.metadata?.language == language,
                target.entry.modelContext === modelContainer.mainContext, target.matches(target.entry),
                repository.acceptsBroadcast(started, for: target.id),
                let stored = try entry(for: target.id, in: context), target.matches(stored)
            else { continue }

            func apply(_ row: AnimeEntry, displayed: AnimeEntry) {
                guard accepted[row.id] == nil, repository.acceptsBroadcast(started, for: row.id) else { return }
                accepted[row.id] = started
                if row.applyBroadcast(details, language: language) {
                    changes.append((displayed, details))
                }
            }

            if let parent = stored.parentSeriesEntry {
                guard parent.type == .series, parent.tmdbID == target.identity.parentSeriesID,
                    let displayedParent = target.entry.parentSeriesEntry, !displayedParent.isDeleted,
                    displayedParent.libraryIdentity == parent.libraryIdentity
                else { continue }
                apply(parent, displayed: displayedParent)
            }
            apply(stored, displayed: target.entry)
        }

        if !changes.isEmpty { try repository.saveLoadedDetail(in: context) }
        // Even an unchanged response supersedes older, still-running requests.
        for (id, started) in accepted { repository.recordMetadataWrite(id, at: started) }
        guard !changes.isEmpty else { return }
        for (entry, details) in changes {
            // SwiftData may skip merging into an editor with unsaved user changes.
            entry.applyBroadcast(details, language: language)
        }
        repository.broadcastMetadataCommitted.send((Set(changes.map { $0.0.id }), language))
    }
}

extension AnimeEntry {
    @discardableResult
    fileprivate func applyBroadcast(_ response: TMDbSeriesBroadcastDetails, language: Language) -> Bool {
        var changed = false
        func assign<Row: AnyObject, Value: Equatable>(
            _ row: Row, _ key: ReferenceWritableKeyPath<Row, Value>, _ value: Value
        ) {
            if row[keyPath: key] != value {
                row[keyPath: key] = value
                changed = true
            }
        }

        // A series response knows a season's count, never its synopsis or episode list.
        if let season = type.seasonNumber {
            if let detail, let count = response.seasonEpisodeCounts[season], count > 0 {
                assign(detail, \.episodeCount, count)
            }
            return changed
        }
        guard type == .series else { return false }
        if let metadata = response.metadata {
            var info = entryMetadata
            let date = metadata.firstAirDate
            info.applyDetailFields(
                name: metadata.name, overview: metadata.overview, date: date,
                link: metadata.homepage, language: language
            )
            if metadata.name != nil { assign(self, \.name, info.name) }
            if metadata.overview != nil { assign(self, \.overview, info.overview) }
            if let date { assign(self, \.onAirDate, date) }
            if let link = metadata.homepage { assign(self, \.linkToDetails, link) }
            if let detail, detail.language == language.rawValue {
                if metadata.name != nil { assign(detail, \.title, info.name) }
                if metadata.overview != nil { assign(detail, \.overview, info.overview) }
                if let date { assign(detail, \.airDate, date) }
                if let link = metadata.homepage { assign(detail, \.primaryLinkURL, link) }
            }
        }
        if let detail {
            if let count = response.episodeCount, count > 0 { assign(detail, \.episodeCount, count) }
            for season in detail.seasons {
                if let count = response.seasonEpisodeCounts[season.seasonNumber], count > 0 {
                    assign(season, \.episodeCount, count)
                }
            }
        }
        return changed
    }
}
