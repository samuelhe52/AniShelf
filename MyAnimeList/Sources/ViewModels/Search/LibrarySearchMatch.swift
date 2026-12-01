//
//  LibrarySearchMatch.swift
//  AniShelf
//
//  Created by Claude Code on behalf of Samuel He on 2026/12/1.
//

import DataProvider
import Foundation
import SwiftUI

/// The text that placed an entry in library search results, trimmed for a result row.
struct LibrarySearchMatch: Equatable {
    enum Field: Equatable {
        case name
        case nameTranslation(languageKey: String)
        case parentSeries
        case overview
        case overviewTranslation(languageKey: String)
        case notes
        /// `includesSeason` is set for series rows, whose notes span several seasons.
        case episodeNote(EpisodeNoteAnchor, includesSeason: Bool)
    }

    let field: Field
    /// One paragraph that starts close enough to the match for it to show on the first line.
    let snippet: String
    /// The matched characters in `snippet`, as character offsets.
    let highlight: Range<Int>?

    #if os(macOS)
        // The Mac row gives the snippet two lines of a narrow column beside the badges, about
        // two dozen CJK characters after a label.
        /// Matches before this many characters keep the text from its start.
        private static let leadingLimit = 24
        /// How far back a later match looks for a sentence start.
        private static let sentenceLookback = 24
        /// Characters of context kept before a later match without a nearby sentence start.
        private static let leadingContext = 14
    #else
        // Season rows leave a single line for the snippet, and a label can take a third of it,
        // so a match must sit within about a dozen CJK characters of the snippet's start.
        /// Matches before this many characters keep the text from its start.
        private static let leadingLimit = 12
        /// How far back a later match looks for a sentence start.
        private static let sentenceLookback = 12
        /// Characters of context kept before a later match without a nearby sentence start.
        private static let leadingContext = 8
    #endif

    init(field: Field, text: String, query: String) {
        self.field = field
        let flattened = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard let range = flattened.range(of: query, options: .caseInsensitive) else {
            snippet = flattened
            highlight = nil
            return
        }
        let matchOffset = flattened.distance(from: flattened.startIndex, to: range.lowerBound)
        let matchLength = flattened.distance(from: range.lowerBound, to: range.upperBound)
        guard field != .name, matchOffset > Self.leadingLimit else {
            snippet = flattened
            highlight = matchOffset..<(matchOffset + matchLength)
            return
        }

        // Start after a nearby sentence end; otherwise cut at a word boundary when there is one
        // (CJK text has none) and mark the cut with an ellipsis.
        let lookbackStart = flattened.index(range.lowerBound, offsetBy: -min(matchOffset, Self.sentenceLookback))
        let contextStart = flattened.index(range.lowerBound, offsetBy: -Self.leadingContext)
        var start = contextStart
        var prefix = "…"
        if let sentenceEnd = flattened[lookbackStart..<range.lowerBound].lastIndex(where: Self.endsSentence) {
            start = flattened.index(after: sentenceEnd)
            prefix = ""
            // Keep a closing quote with the sentence it ends.
            while start < range.lowerBound, "」』）)\"”".contains(flattened[start]) {
                start = flattened.index(after: start)
            }
        } else if let space = flattened[contextStart..<range.lowerBound].firstIndex(where: \.isWhitespace) {
            start = space
        }
        while start < range.lowerBound, flattened[start].isWhitespace {
            start = flattened.index(after: start)
        }
        snippet = prefix + flattened[start...]
        let snippetOffset = prefix.count + flattened.distance(from: start, to: range.lowerBound)
        highlight = snippetOffset..<(snippetOffset + matchLength)
    }

    private static func endsSentence(_ character: Character) -> Bool {
        "。．.!?！？".contains(character)
    }

    /// The label before the snippet; `nil` for fields the row already makes obvious.
    var label: String? {
        switch field {
        case .name, .overview:
            return nil
        case .nameTranslation(let languageKey):
            return Self.languageName(for: languageKey)
        case .parentSeries:
            return String(localized: "Series")
        case .overviewTranslation(let languageKey):
            return String(localized: "Overview (\(Self.languageName(for: languageKey)))")
        case .notes:
            return String(localized: "Notes")
        case .episodeNote(let anchor, let includesSeason):
            switch (includesSeason, anchor.seasonNumber) {
            case (false, _):
                return String(localized: "Episode \(anchor.episodeNumber) note")
            case (true, 0):
                return String(localized: "Specials, episode \(anchor.episodeNumber) note")
            case (true, let season):
                return String(localized: "Season \(season), episode \(anchor.episodeNumber) note")
            }
        }
    }

    private static func languageName(for languageKey: String) -> String {
        let code = Locale.Language(identifier: languageKey).languageCode?.identifier ?? languageKey
        return Locale.current.localizedString(forLanguageCode: code) ?? languageKey
    }

    /// The snippet with its label and the highlighted match styled for a result row.
    func attributedText(font: Font, highlightColor: Color) -> AttributedString {
        var text = AttributedString(snippet)
        if let highlight, highlight.upperBound <= text.characters.count {
            let lower = text.characters.index(text.startIndex, offsetBy: highlight.lowerBound)
            let upper = text.characters.index(lower, offsetBy: highlight.count)
            text[lower..<upper].foregroundColor = highlightColor
            text[lower..<upper].font = font.weight(.semibold)
        }
        guard let label else { return text }
        var labelText = AttributedString(String(localized: "\(label): "))
        labelText.font = font.weight(.semibold)
        return labelText + text
    }
}

extension LibrarySearchMatch {
    /// Locates the text that `kind` matched in `entry`.
    ///
    /// Returns `nil` for air-date matches, whose search format differs from the row's date.
    @MainActor
    static func describe(
        _ entry: AnimeEntry,
        kind: LibrarySearchService.MatchKind,
        lowercasedQuery query: String
    ) -> LibrarySearchMatch? {
        let contains: (String?) -> Bool = { $0?.lowercased().contains(query) ?? false }
        let firstTranslation: ([String: String]) -> (key: String, value: String)? = { translations in
            // Many languages share one romanized title; name the most familiar language.
            let preferredLanguage = Locale.current.language.languageCode?.identifier ?? "en"
            func rank(_ key: String) -> Int {
                let code = Locale.Language(identifier: key).languageCode?.identifier
                return code == preferredLanguage ? 0 : code == "en" ? 1 : 2
            }
            return translations.filter { contains($0.value) }.min { (rank($0.key), $0.key) < (rank($1.key), $1.key) }
        }

        switch kind {
        case .name:
            return LibrarySearchMatch(field: .name, text: entry.displayName, query: query)
        case .nameTranslation:
            guard let match = firstTranslation(entry.nameTranslations) else { return nil }
            return LibrarySearchMatch(field: .nameTranslation(languageKey: match.key), text: match.value, query: query)
        case .parentSeries:
            guard let parent = entry.parentSeriesEntry else { return nil }
            // A season without its own overview already shows the series overview unlabeled.
            if entry.overview?.isEmpty ?? true, let overview = parent.overview, contains(overview) {
                return LibrarySearchMatch(field: .overview, text: overview, query: query)
            }
            // A season shows its series' name, so the series' translated names are its own.
            if case .season = entry.type, let match = firstTranslation(parent.nameTranslations) {
                return LibrarySearchMatch(
                    field: .nameTranslation(languageKey: match.key), text: match.value, query: query)
            }
            let text =
                [parent.displayName, parent.overview].compactMap(\.self).first(where: contains)
                ?? firstTranslation(parent.nameTranslations)?.value
                ?? firstTranslation(parent.overviewTranslations)?.value
            return text.map { LibrarySearchMatch(field: .parentSeries, text: $0, query: query) }
        case .overview:
            return entry.overview.map { LibrarySearchMatch(field: .overview, text: $0, query: query) }
        case .overviewTranslation:
            guard let match = firstTranslation(entry.overviewTranslations) else { return nil }
            return LibrarySearchMatch(
                field: .overviewTranslation(languageKey: match.key), text: match.value, query: query)
        case .notes:
            return LibrarySearchMatch(field: .notes, text: entry.notes, query: query)
        case .episodeNote:
            let seasonNumber = entry.type.seasonNumber
            guard
                let note = entry.episodeNoteOwner?.storedEpisodeNotes.first(where: {
                    !$0.isEmpty && (seasonNumber == nil || $0.anchor.seasonNumber == seasonNumber)
                        && contains($0.text)
                })
            else { return nil }
            return LibrarySearchMatch(
                field: .episodeNote(note.anchor, includesSeason: seasonNumber == nil),
                text: note.text,
                query: query
            )
        case .airDate:
            return nil
        }
    }
}
