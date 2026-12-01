//
//  LibrarySearchService.swift
//  MyAnimeList
//
//  Created by Samuel He on 2025/10/5.
//

import DataProvider
import Foundation
import SwiftUI

@Observable @MainActor
class LibrarySearchService {
    @ObservationIgnored var entriesProvider: @MainActor () -> [AnimeEntry] = { [] }
    var jumpToEntryInLibrary: (LibraryEntryIdentity) -> Void

    private(set) var results: [AnimeEntry] = []
    /// What placed each result in `results`; air-date matches have none.
    private(set) var matches: [LibraryEntryIdentity: LibrarySearchMatch] = [:]
    private(set) var status: Status = .loaded

    init(
        entriesProvider: @escaping @MainActor () -> [AnimeEntry] = { [] },
        jumpToEntryInLibrary: @escaping (LibraryEntryIdentity) -> Void = { _ in }
    ) {
        self.entriesProvider = entriesProvider
        self.jumpToEntryInLibrary = jumpToEntryInLibrary
    }

    enum Status: Equatable {
        case loading
        case loaded
        case error(Error)

        static func == (lhs: Status, rhs: Status) -> Bool {
            switch (lhs, rhs) {
            case (.loading, .loading), (.loaded, .loaded):
                return true
            case (.error(let e1), .error(let e2)):
                return (e1 as NSError).domain == (e2 as NSError).domain
                    && (e1 as NSError).code == (e2 as NSError).code
            default:
                return false
            }
        }
    }

    func updateResults(query: String) {
        status = .loading
        if query.isEmpty {
            results = []
            matches = [:]
            status = .loaded
        } else {
            let search = searchInLibrary(query: query.lowercased(), entries: entriesProvider())
            withAnimation {
                results = search.results
                matches = search.matches
            }
            status = .loaded
        }
    }

    private func searchInLibrary(
        query: String,
        entries: [AnimeEntry]
    ) -> (results: [AnimeEntry], matches: [LibraryEntryIdentity: LibrarySearchMatch]) {
        let lowercasedQuery = query.lowercased()

        var results: [AnimeEntry] = []
        var matches: [LibraryEntryIdentity: LibrarySearchMatch] = [:]
        var processedIdentities = Set<LibraryEntryIdentity>()

        // Earlier predicates rank higher, in `MatchKind` order.
        for (kind, predicate) in Self.matchPredicates(lowercasedQuery: lowercasedQuery) {
            for entry in entries where !processedIdentities.contains(entry.libraryIdentity) {
                guard entry.onDisplay else { continue }
                if predicate(entry) {
                    results.append(entry)
                    processedIdentities.insert(entry.libraryIdentity)
                    // Only results pay for locating the matched text.
                    matches[entry.libraryIdentity] = LibrarySearchMatch.describe(
                        entry, kind: kind, lowercasedQuery: lowercasedQuery)
                }
            }
        }

        return (results, matches)
    }

    /// The fields search matches, in ranking order.
    enum MatchKind: CaseIterable {
        case name, nameTranslation, parentSeries, overview, overviewTranslation, notes, episodeNote, airDate
    }

    /// Matches entries by the same rules as the search page, without its ranking.
    static func matcher(for query: String) -> (AnimeEntry) -> Bool {
        let firstMatch = firstMatch(lowercasedQuery: query.lowercased())
        return { firstMatch($0) != nil }
    }

    /// Finds the first matching field for each entry, keeping the caller's display order.
    static func firstMatch(lowercasedQuery: String) -> (AnimeEntry) -> MatchKind? {
        let predicates = matchPredicates(lowercasedQuery: lowercasedQuery)
        return { entry in predicates.first { $0.predicate(entry) }?.kind }
    }

    /// Reads every entry property `firstMatch` and `LibrarySearchMatch.describe` can read,
    /// whatever the query, so observing this sees any change that could alter a result.
    ///
    /// Keep it in step with `matchPredicates`.
    static func readSearchedFields(of entry: AnimeEntry) {
        _ = entry.type
        _ = entry.displayName
        _ = entry.nameTranslations
        _ = entry.overview
        _ = entry.overviewTranslations
        _ = entry.notes
        _ = entry.onAirDate
        _ = entry.episodeNoteOwner?.episodeNotesData
        if let parentSeries = entry.parentSeriesEntry {
            _ = parentSeries.displayName
            _ = parentSeries.nameTranslations
            _ = parentSeries.overview
            _ = parentSeries.overviewTranslations
        }
    }

    private static func matchPredicates(
        lowercasedQuery: String
    ) -> [(kind: MatchKind, predicate: (AnimeEntry) -> Bool)] {
        // A new field read here also belongs in `readSearchedFields(of:)`.
        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .medium
        let predicates: [(AnimeEntry) -> Bool] = [
            // Priority 1: Name matches (displayName)
            { $0.displayName.lowercased().contains(lowercasedQuery) },
            // Priority 2: Name translations
            { $0.nameTranslations.contains(where: { $0.value.lowercased().contains(lowercasedQuery) }) },
            // Priority 3: Parent series matches
            { entry in
                guard let parentSeries = entry.parentSeriesEntry else { return false }
                return parentSeries.overview?.lowercased().contains(lowercasedQuery) ?? false
                    || parentSeries.displayName.lowercased().contains(lowercasedQuery)
                    || parentSeries.nameTranslations.contains(where: {
                        $0.value.lowercased().contains(lowercasedQuery)
                    })
                    || parentSeries.overviewTranslations.contains(where: {
                        $0.value.lowercased().contains(lowercasedQuery)
                    })
            },
            // Priority 4: Overview matches
            { $0.overview?.lowercased().contains(lowercasedQuery) ?? false },
            // Priority 5: Overview translations
            {
                $0.overviewTranslations.contains(where: {
                    $0.value.lowercased().contains(lowercasedQuery)
                })
            },
            // Priority 6: Notes matches
            { $0.notes.lowercased().contains(lowercasedQuery) },
            // Priority 7: Episode notes, scoped to the entry's own season
            { entry in
                guard let owner = entry.episodeNoteOwner else { return false }
                let textsBySeason = EpisodeNoteSearchText.textsBySeason(of: owner)
                let matches: ([String]) -> Bool = { $0.contains { $0.contains(lowercasedQuery) } }
                guard let seasonNumber = entry.type.seasonNumber else {
                    return textsBySeason.values.contains(where: matches)
                }
                return textsBySeason[seasonNumber].map(matches) ?? false
            },
            // Priority 8: Date matches
            { entry in
                guard let onAirDate = entry.onAirDate else { return false }
                return dateFormatter.string(from: onAirDate).lowercased().contains(lowercasedQuery)
            }
        ]
        assert(predicates.count == MatchKind.allCases.count)
        return Array(zip(MatchKind.allCases, predicates))
    }
}

/// Lowercased episode-note text per note owner, kept across searches.
///
/// `AnimeEntry` caches only the last decoded notes, so decoding on every Find pass would repeat
/// work for every series with notes. An entry is rebuilt when its stored notes change.
@MainActor
fileprivate enum EpisodeNoteSearchText {
    private struct Cached {
        let data: Data
        let textsBySeason: [Int: [String]]
    }

    private static var cache: [ObjectIdentifier: Cached] = [:]
    /// Rows for deleted entries are never evicted individually; this bounds them.
    private static let capacity = 4096

    static func textsBySeason(of owner: AnimeEntry) -> [Int: [String]] {
        guard let data = owner.episodeNotesData else { return [:] }
        let key = ObjectIdentifier(owner)
        // A reused identifier with different data simply rebuilds.
        if let cached = cache[key], cached.data == data { return cached.textsBySeason }
        let textsBySeason = Dictionary(
            grouping: owner.storedEpisodeNotes.filter { !$0.isEmpty },
            by: \.anchor.seasonNumber
        ).mapValues { $0.map { $0.text.lowercased() } }
        if cache.count >= capacity { cache.removeAll(keepingCapacity: true) }
        cache[key] = Cached(data: data, textsBySeason: textsBySeason)
        return textsBySeason
    }
}
