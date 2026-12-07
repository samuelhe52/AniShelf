//
//  MacLibraryFind.swift
//  AniShelf
//
//  Created by Claude Code on behalf of Samuel He on 2026/10/17.
//

#if os(macOS)
    import DataProvider
    import Foundation
    import Observation
    import SwiftUI

    /// A library window's toolbar Find.
    ///
    /// The field edits `text`; the library filters by `query`,
    /// which follows `text` once typing pauses so each keystroke doesn't re-filter the library.
    @Observable @MainActor
    final class MacLibraryFind {
        /// The trimmed text the library is filtered by.
        ///
        /// Empty shows the whole scope.
        private(set) var query = ""

        private var storedText = ""
        @ObservationIgnored private var pendingQuery: Task<Void, Never>?

        /// The search field's text.
        var text: String {
            get { storedText }
            set {
                storedText = newValue
                scheduleQuery()
            }
        }

        /// Empties the field and shows the whole scope at once.
        func clear() {
            text = ""
        }

        struct VisibleResult {
            let items: [LibraryEntryDisplayItem]
            let matches: [LibraryEntryIdentity: LibrarySearchMatch]
        }

        /// The scope's display items that match `query` and the snippets for those items.
        ///
        /// The window body reads this on every update, including selection changes, so the
        /// result is kept until the query, the display list, or a searched entry property
        /// changes. Reading a kept result observes none of the entries.
        func visibleResult(in scope: LibraryBrowseScope) -> VisibleResult {
            let items = scope.displayItems
            guard !query.isEmpty else { return VisibleResult(items: items, matches: [:]) }
            _ = resultRevision
            let displayRevision = scope.displayRevision
            if let result, result.query == query, result.displayRevision == displayRevision {
                return result.value
            }
            observeSearchedFields(of: items)
            let lowercasedQuery = query.lowercased()
            let firstMatch = LibrarySearchService.firstMatch(lowercasedQuery: lowercasedQuery)
            var visibleItems: [LibraryEntryDisplayItem] = []
            var matches: [LibraryEntryIdentity: LibrarySearchMatch] = [:]
            for item in items {
                guard let kind = firstMatch(item.entry) else { continue }
                visibleItems.append(item)
                matches[item.id] = LibrarySearchMatch.describe(
                    item.entry, kind: kind, lowercasedQuery: lowercasedQuery)
            }
            let filtered = VisibleResult(items: visibleItems, matches: matches)
            result = (query, displayRevision, filtered)
            return filtered
        }

        @ObservationIgnored private var result: (query: String, displayRevision: Int, value: VisibleResult)?
        /// Bumped when a kept result goes stale, so the window reads a fresh one.
        private var resultRevision = 0

        private struct ObservedEntry {
            weak var entry: AnimeEntry?
            let token: UInt64
        }

        /// Entries with a live registration on their searched fields.
        ///
        /// Registrations can't be cancelled, so each entry keeps one across queries and
        /// display changes; it registers again only after that one fires.
        @ObservationIgnored private var observedEntries: [ObjectIdentifier: ObservedEntry] = [:]
        @ObservationIgnored private var observationToken: UInt64 = 0

        private func observeSearchedFields(of items: [LibraryEntryDisplayItem]) {
            for item in items {
                let entry = item.entry
                let id = ObjectIdentifier(entry)
                // A deallocated entry's identifier can be reused by a new one.
                if observedEntries[id]?.entry === entry { continue }
                observationToken &+= 1
                let token = observationToken
                observedEntries[id] = ObservedEntry(entry: entry, token: token)
                withObservationTracking {
                    LibrarySearchService.readSearchedFields(of: entry)
                } onChange: { [weak self] in
                    // Runs in the changed property's `willSet`, usually on the main thread.
                    let invalidate: @MainActor () -> Void = {
                        guard let self, self.observedEntries[id]?.token == token else { return }
                        self.observedEntries[id] = nil
                        guard self.result != nil else { return }
                        self.result = nil
                        self.resultRevision &+= 1
                    }
                    if Thread.isMainThread {
                        MainActor.assumeIsolated(invalidate)
                    } else {
                        Task { @MainActor in invalidate() }
                    }
                }
            }
        }

        private func scheduleQuery() {
            pendingQuery?.cancel()
            let next = storedText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard next != query else { return }
            // Clearing applies at once: restoring the full library shouldn't lag.
            guard !next.isEmpty else {
                query = ""
                return
            }
            pendingQuery = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled else { return }
                self?.query = next
            }
        }
    }

    /// The toolbar Find field.
    ///
    /// The field reads its text through the body that creates the binding, so a binding
    /// created in `MacLibraryView` would update the whole window on every keystroke.
    struct MacLibraryFindField: ViewModifier {
        @Bindable var find: MacLibraryFind
        @Binding var isFocused: Bool

        func body(content: Content) -> some View {
            content.searchable(
                text: $find.text,
                isPresented: $isFocused,
                placement: .toolbar,
                prompt: Text("Find in Library")
            )
        }
    }
#endif
