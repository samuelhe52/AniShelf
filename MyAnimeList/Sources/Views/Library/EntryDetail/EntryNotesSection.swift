//
//  EntryNotesSection.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/10/26.
//

import DataProvider
import SwiftUI

#if !os(macOS)
    import UIKit
#endif

/// Design A: the editor stays in place while chips inside its box select the note scope.
struct EntryNotesSection: View {
    @Environment(EntryDetailSession.self) private var session: EntryDetailSession?
    let entry: AnimeEntry
    let originalNotes: String?
    let originalEpisodeNotes: [EpisodeNote]

    @State private var selectedScope: EntryNoteScope
    @State private var sheet: NotesSheet?
    @State private var pendingCombine: PendingCombine?
    /// Set by a swipe made while typing, so the next scope's editor takes the keyboard over.
    @State private var editorKeepsKeyboard = false
    @Namespace private var chipSelection

    init(entry: AnimeEntry, originalNotes: String? = nil, originalEpisodeNotes: [EpisodeNote] = []) {
        self.entry = entry
        self.originalNotes = originalNotes
        self.originalEpisodeNotes = originalEpisodeNotes
        _selectedScope = State(initialValue: .defaultScope(for: entry))
    }

    private enum NotesSheet: Identifiable, Hashable {
        case picker(EpisodeNotePicker.Purpose)
        case all
        var id: Self { self }
    }

    private struct PendingCombine {
        let source: EpisodeNoteAnchor
        let target: EpisodeNoteAnchor
    }

    private var selectedAnchor: EpisodeNoteAnchor? {
        if case .episode(let anchor) = selectedScope { return anchor }
        return nil
    }
    private var visibleNotes: [EpisodeNote] { entry.episodeNotes.filter { !$0.isEmpty } }
    private var supportsEpisodes: Bool { entry.supportsEpisodeNotes }
    private var isAll: Bool { selectedScope == .all && supportsEpisodes }
    private var contentHeight: CGFloat = 200

    /// Notes with text plus a selected empty draft, so a new note keeps its chip while typing.
    private var chipAnchors: [EpisodeNoteAnchor] {
        var anchors = Set(visibleNotes.map(\.anchor))
        if let selectedAnchor { anchors.insert(selectedAnchor) }
        return anchors.sorted(by: >)
    }

    private var suggestion: EpisodeNoteAnchor? {
        EntryNoteEpisodes.suggestion(for: entry, after: selectedAnchor, excluding: Set(chipAnchors))
    }

    private var currentText: String {
        if let selectedAnchor, supportsEpisodes { return entry.episodeNote(at: selectedAnchor)?.text ?? "" }
        return entry.notes
    }

    private var originalText: String? {
        if let selectedAnchor {
            return originalEpisodeNotes.first { $0.anchor == selectedAnchor }?.text ?? ""
        }
        return originalNotes
    }

    private var canRenderEntry: Bool {
        guard let session else { return true }
        return session.entry === entry && session.canRenderEntry
    }

    var body: some View {
        if canRenderEntry {
            notes
        }
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 10) {
            header

            VStack(alignment: .leading, spacing: 8) {
                if supportsEpisodes { scopeChips }
                content
                    .frame(height: contentHeight)
            }
            .modifier(EntryNotesBoxStyle())
        }
        .animation(.snappy, value: selectedScope)
        .animation(.snappy, value: chipAnchors)
        .onChange(of: entry.libraryIdentity) { _, _ in
            editorKeepsKeyboard = false
            selectedScope = .defaultScope(for: entry)
        }
        .onChange(of: visibleNotes.isEmpty) { _, isEmpty in
            if isEmpty && selectedScope == .all {
                select(.overall)
            }
        }
        .sheet(item: $sheet) { destination in
            Group {
                switch destination {
                case .picker(let purpose):
                    EpisodeNotePicker(entry: entry, purpose: purpose, suggestion: suggestion) { anchor in
                        choose(anchor, for: purpose)
                    }
                case .all:
                    EntryNotesReader(entry: entry, onSelect: { select($0) }, onMove: { sheet = .picker(.move($0)) })
                }
            }
            .modifier(EntryNotesPresentationLifecycle())
        }
        .confirmationDialog(
            combineTitle,
            isPresented: Binding(get: { pendingCombine != nil }, set: { if !$0 { pendingCombine = nil } }),
            titleVisibility: .visible
        ) {
            Button("Combine Notes") {
                if let pendingCombine { move(pendingCombine.source, to: pendingCombine.target, combining: true) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The moved note is added after the existing text.")
        }
    }

    private var header: some View {
        HStack {
            Text(EntryDetailL10n.notes)
                #if !os(macOS)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                #endif
            Spacer(minLength: 8)
            #if os(macOS)
                // iOS covers this with Done › Discard Changes and text undo.
                let canRevert = !isAll && originalText.map { currentText != $0 } == true
                Button("Revert Notes") {
                    if let originalText { setText(originalText) }
                }
                .font(.caption)
                .controlSize(.small)
                // Keep the header height stable when the revert action becomes available.
                .opacity(canRevert ? 1 : 0)
                .disabled(!canRevert)
                .accessibilityHidden(!canRevert)
            #endif
        }
    }

    // MARK: Chips

    private var scopeChips: some View {
        HStack(spacing: 6) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    // The retained chip scroller can lay out independently of the detail page.
                    if canRenderEntry {
                        LazyHStack(spacing: 6) {
                            chip(
                                .overall, title: String(localized: "Overall"),
                                hasText: !entry.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                    && !visibleNotes.isEmpty
                            )
                            // The reader must be able to target a chip before the lazy stack creates it.
                            ForEach(chipAnchors, id: \.chipScope) { anchor in
                                if canRenderEntry {
                                    let hasText = entry.episodeNote(at: anchor)?.isEmpty == false
                                    chip(
                                        anchor.chipScope, title: EntryNoteLabels.short(anchor, entry: entry),
                                        hasText: hasText
                                    )
                                    .contextMenu { episodeMenu(for: anchor, hasText: hasText) }
                                    .transition(.scale(scale: 0.8).combined(with: .opacity))
                                }
                            }
                        }
                        .padding(.vertical, 1)
                    }
                }
                // `.hidden` still shows a scroller on macOS when a mouse is connected.
                .scrollIndicators(.never)
                .contentMargins(.leading, EntryNotesBoxStyle.inset, for: .scrollContent)
                // Leave room for the last chip to clear the trailing fade.
                .contentMargins(.trailing, 16, for: .scrollContent)
                .mask {
                    HStack(spacing: 0) {
                        Rectangle()
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 16)
                    }
                }
                .padding(.leading, -EntryNotesBoxStyle.inset)
                .onAppear { proxy.scrollTo(selectedScope == .all ? .overall : selectedScope, anchor: .center) }
                .onChange(of: selectedScope) { _, scope in
                    guard scope != .all else { return }
                    withAnimation(.snappy) { proxy.scrollTo(scope, anchor: .center) }
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity)
            noteCreationControls
        }
    }

    private var noteCreationControls: some View {
        HStack(spacing: 6) {
            if let suggestion {
                suggestedChip(suggestion)
                    .transition(.opacity)
            }
            Button {
                sheet = .picker(.open)
            } label: {
                Text("Other…")
                    .chipText()
                    .foregroundStyle(.tint)
                    .padding(.horizontal, 6)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("entryNotes.other")
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func chip(_ scope: EntryNoteScope, title: String, hasText: Bool) -> some View {
        let isSelected = selectedScope == scope
        let accessibilityTitle =
            if case .episode(let anchor) = scope {
                EntryNoteLabels.title(anchor, entry: entry).primary
            } else {
                title
            }
        return Button {
            select(isSelected ? .all : scope)
        } label: {
            HStack(spacing: 4) {
                Text(verbatim: title)
                if hasText {
                    Circle()
                        .frame(width: 4, height: 4)
                        .opacity(0.6)
                        .accessibilityHidden(true)
                }
            }
            .chipText()
            .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background {
                Capsule()
                    .fill(.fill.tertiary)
                    #if os(macOS)
                        // Avoid broken vibrant blending inside the fade mask on macOS.
                        .environment(\.backgroundMaterial, nil)
                    #endif
                if isSelected {
                    Capsule()
                        .fill(.tint)
                        .matchedGeometryEffect(id: "selection", in: chipSelection)
                }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: accessibilityTitle))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .id(scope)
    }

    private func suggestedChip(_ anchor: EpisodeNoteAnchor) -> some View {
        Button {
            select(.episode(anchor))
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "plus")
                    .font(.caption2.weight(.bold))
                Text(verbatim: EntryNoteLabels.short(anchor, entry: entry))
            }
            .chipText()
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .overlay {
                Capsule().strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("New Note for \(EntryNoteLabels.title(anchor, entry: entry).primary)"))
        .accessibilityIdentifier("entryNotes.suggested")
    }

    @ViewBuilder
    private func episodeMenu(for anchor: EpisodeNoteAnchor, hasText: Bool) -> some View {
        if hasText {
            Button("Move to Episode…", systemImage: "arrow.right") { sheet = .picker(.move(anchor)) }
            Button("Delete Note", systemImage: "trash", role: .destructive) { delete(anchor) }
        }
    }

    // MARK: Content

    private var content: some View {
        ZStack(alignment: .topLeading) {
            if isAll {
                EntryNotesOverview(
                    entry: entry,
                    onSelect: { select($0) },
                    onExpand: { sheet = .all },
                    menu: { anchor in episodeMenu(for: anchor, hasText: true) }
                )
                #if !os(macOS)
                    // Swipes cancel row taps; only vertical scrolling may recognize alongside them.
                    .gesture(EntryNotesOverviewSwipe(direction: .left) { select(.overall) })
                    // All is the first scope. Consume a right swipe without opening its touched row.
                    .gesture(EntryNotesOverviewSwipe(direction: .right) {})
                #endif
                .transition(.blurReplace)
            } else {
                editor
                    .id(selectedScope)
                    .transition(.blurReplace)
            }
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 0) {
            if supportsEpisodes, scopeTitle.secondary != nil || isStranded { scopeLabel }
            #if os(macOS)
                textEditor(onCaretChange: nil)
            #else
                EntryNotesCaretRevealingEditor { textEditor(onCaretChange: $0) }
            #endif

            if supportsEpisodes {
                HStack {
                    if let selectedAnchor {
                        EpisodeBookmarkToggle(
                            isOn: entry.episodeBookmarkBinding(at: selectedAnchor, recordingIn: session))
                    }
                    Spacer(minLength: 4)
                    Button("All", systemImage: "arrow.uturn.backward") { select(.all) }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("entryNotes.showAll")
                }
                .padding(.horizontal, 4)
                .padding(.top, 6)
            }
        }
    }

    private func textEditor(onCaretChange: ((CGRect?) -> Void)?) -> some View {
        PlaceholderTextEditor(
            text: Binding(get: { currentText }, set: setText),
            placeholder: selectedAnchor == nil ? EntryDetailL10n.writeSomeThoughts : "Write an episode note…",
            autofocus: editorKeepsKeyboard,
            onHorizontalSwipe: { swipeScope($0, wasEditing: $1) },
            onCaretChange: onCaretChange
        )
        .accessibilityLabel(Text(verbatim: scopeTitle.primary))
        .accessibilityIdentifier("entryNotes.editor")
    }

    private var scopeTitle: (primary: String, secondary: String?) {
        selectedAnchor.map { EntryNoteLabels.title($0, entry: entry) } ?? (String(localized: "Overall"), nil)
    }

    private var isStranded: Bool {
        guard let selectedAnchor else { return false }
        return EntryNoteEpisodes.isStranded(selectedAnchor, in: entry)
            && entry.episodeNote(at: selectedAnchor)?.isEmpty == false
    }

    /// The selected chip already names the episode, so this line only adds its title or the
    /// stranded hint.
    private var scopeLabel: some View {
        HStack(spacing: 4) {
            if let secondary = scopeTitle.secondary {
                Text(verbatim: secondary)
                    .foregroundStyle(EntryNotesStyle.secondaryText)
            }
            Spacer(minLength: 4)
            if isStranded, let selectedAnchor {
                Button {
                    sheet = .picker(.move(selectedAnchor))
                } label: {
                    Text("Not in Episode List · Move…")
                }
                .buttonStyle(.plain)
                .foregroundStyle(EntryNotesStyle.secondaryText)
            }
        }
        .font(.caption.weight(.semibold))
        .lineLimit(1)
        .padding(.horizontal, 4)
    }

    // MARK: Actions

    /// Swapping scopes replaces the editor, so the keyboard either moves to the new editor or
    /// is dismissed up front instead of waiting for the old editor's removal transition.
    private func select(_ scope: EntryNoteScope, keepsKeyboard: Bool = false) {
        editorKeepsKeyboard = keepsKeyboard
        #if !os(macOS)
            if !keepsKeyboard { PlaceholderTextEditor.dismissKeyboard() }
        #endif
        withAnimation(.snappy) { selectedScope = scope }
    }

    private func swipeScope(_ direction: HorizontalEdge, wasEditing: Bool) {
        guard supportsEpisodes else { return }
        // Start at the unselected overview, then follow the chips. Stop at either end.
        let scopes: [EntryNoteScope] = [.all, .overall] + chipAnchors.map(\.chipScope)
        guard let index = scopes.firstIndex(of: selectedScope) else { return }
        let nextIndex = index + (direction == .leading ? 1 : -1)
        guard scopes.indices.contains(nextIndex) else { return }
        select(scopes[nextIndex], keepsKeyboard: wasEditing && scopes[nextIndex] != .all)
    }

    private func setText(_ text: String) {
        if let selectedAnchor, supportsEpisodes {
            entry.updateEpisodeNote(at: selectedAnchor, text: text, recordingIn: session)
        } else {
            entry.updateNotes(text)
        }
    }

    private func choose(_ anchor: EpisodeNoteAnchor, for purpose: EpisodeNotePicker.Purpose) {
        switch purpose {
        case .open:
            select(.episode(anchor))
        case .move(let source):
            if entry.episodeNote(at: anchor)?.isEmpty == false {
                pendingCombine = .init(source: source, target: anchor)
            } else {
                move(source, to: anchor, combining: false)
            }
        }
    }

    private var combineTitle: Text {
        guard let pendingCombine else { return Text(verbatim: "") }
        return Text("\(EntryNoteLabels.title(pendingCombine.target, entry: entry).primary) already has a note")
    }

    /// A move leaves a deletion marker on the old anchor so other devices drop it too.
    private func move(_ source: EpisodeNoteAnchor, to target: EpisodeNoteAnchor, combining: Bool) {
        guard let text = entry.episodeNote(at: source)?.text, source != target else { return }
        let existing = entry.episodeNote(at: target)?.text ?? ""
        withAnimation(.snappy) {
            entry.updateEpisodeNote(
                at: target,
                text: combining && !existing.isEmpty ? existing + "\n\n" + text : text,
                recordingIn: session
            )
            entry.updateEpisodeNote(at: source, text: "", recordingIn: session)
            selectedScope = .episode(target)
        }
        pendingCombine = nil
    }

    private func delete(_ anchor: EpisodeNoteAnchor) {
        withAnimation(.snappy) {
            entry.updateEpisodeNote(at: anchor, text: "", recordingIn: session)
            if selectedAnchor == anchor {
                selectedScope = .defaultScope(for: entry)
            }
        }
    }
}

// MARK: - Scope

extension EpisodeNoteAnchor {
    fileprivate var chipScope: EntryNoteScope { .episode(self) }
}

enum EntryNoteScope: Hashable {
    case all
    case overall
    case episode(EpisodeNoteAnchor)

    static func defaultScope(for entry: AnimeEntry) -> Self {
        entry.supportsEpisodeNotes && entry.episodeNotes.contains { !$0.isEmpty } ? .all : .overall
    }
}

#if !os(macOS)
    /// Keeps the insertion point above the keyboard by scrolling the detail page.
    ///
    /// The bridged text view is outside SwiftUI focus, so the page does not reveal it on its own.
    /// An invisible marker follows the caret, and the page scrolls the least amount that shows
    /// it. Only caret and keyboard reports trigger this, so manual scrolling is left alone. Each
    /// scope's editor owns its marker, so a keyboard handoff cannot mix up their reports.
    fileprivate struct EntryNotesCaretRevealingEditor<Editor: View>: View {
        @Environment(\.entryDetailReveal) private var reveal
        @State private var caret: CGRect?
        @ViewBuilder let editor: (_ onCaretChange: @escaping (CGRect?) -> Void) -> Editor

        /// Space kept between the caret and the keyboard.
        private let margin: CGFloat = 12

        var body: some View {
            editor { rect in
                caret = rect
                guard rect != nil, let reveal else { return }
                // The marker moves in the next layout pass.
                DispatchQueue.main.async { reveal(.notesCaret) }
            }
            .overlay(alignment: .topLeading) {
                if let caret {
                    Color.clear
                        .frame(width: max(caret.width, 1), height: caret.height + margin * 2)
                        // The target is the marker alone, not the placement padding above it.
                        .id(EntryDetailScrollTarget.notesCaret)
                        .padding(.leading, caret.minX)
                        .padding(.top, caret.minY - margin)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    /// A discrete swipe that competes with overview row taps, but leaves scrolling available.
    fileprivate struct EntryNotesOverviewSwipe: UIGestureRecognizerRepresentable {
        let direction: UISwipeGestureRecognizer.Direction
        let action: () -> Void

        func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
            Coordinator()
        }

        func makeUIGestureRecognizer(context: Context) -> UISwipeGestureRecognizer {
            let recognizer = UISwipeGestureRecognizer()
            recognizer.direction = direction
            recognizer.cancelsTouchesInView = true
            recognizer.delaysTouchesEnded = true
            recognizer.delegate = context.coordinator
            return recognizer
        }

        func handleUIGestureRecognizerAction(_ recognizer: UISwipeGestureRecognizer, context: Context) {
            guard recognizer.state == .ended else { return }
            action()
        }

        final class Coordinator: NSObject, UIGestureRecognizerDelegate {
            func gestureRecognizer(
                _ gestureRecognizer: UIGestureRecognizer,
                shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
            ) -> Bool {
                guard let scrollView = otherGestureRecognizer.view as? UIScrollView else { return false }
                return otherGestureRecognizer === scrollView.panGestureRecognizer
            }
        }
    }
#endif

// MARK: - Labels and metadata

enum EntryNoteLabels {
    static func short(_ anchor: EpisodeNoteAnchor, entry: AnimeEntry) -> String {
        if !showsSeason(anchor, entry: entry) { return String(localized: "E\(anchor.episodeNumber)") }
        return String(localized: "S\(anchor.seasonNumber)E\(anchor.episodeNumber)")
    }

    /// Season entries and single-season series need no season in their labels.
    private static func showsSeason(_ anchor: EpisodeNoteAnchor, entry: AnimeEntry) -> Bool {
        guard entry.type.seasonNumber == nil else { return false }
        let regularSeasons = (entry.detail?.seasons ?? []).filter { $0.seasonNumber > 0 }
        return regularSeasons.count != 1 || regularSeasons[0].seasonNumber != anchor.seasonNumber
    }

    /// The episode reference, and its title when metadata has one.
    static func title(_ anchor: EpisodeNoteAnchor, entry: AnimeEntry) -> (primary: String, secondary: String?) {
        let primary =
            !showsSeason(anchor, entry: entry)
            ? String(localized: "Episode \(anchor.episodeNumber)")
            : String(localized: "Season \(anchor.seasonNumber) · Episode \(anchor.episodeNumber)")
        return (primary, EntryNoteEpisodes.title(of: anchor, in: entry))
    }
}

enum EntryNoteEpisodes {
    /// Known episode count for a season, or nil when metadata has not loaded.
    static func count(in entry: AnimeEntry, season: Int) -> Int? {
        if entry.type.seasonNumber == season, let episodes = entry.detail?.episodes, !episodes.isEmpty {
            return episodes.map(\.episodeNumber).max()
        }
        guard let count = entry.detail?.seasons.first(where: { $0.seasonNumber == season })?.episodeCount, count > 0
        else { return nil }
        return count
    }

    static func title(of anchor: EpisodeNoteAnchor, in entry: AnimeEntry) -> String? {
        guard entry.type.seasonNumber == anchor.seasonNumber,
            let title = entry.detail?.episodes.first(where: { $0.episodeNumber == anchor.episodeNumber })?.title,
            !title.isEmpty
        else { return nil }
        return title
    }

    /// True only when metadata is loaded and lacks the episode, e.g. after TMDb renumbering.
    static func isStranded(_ anchor: EpisodeNoteAnchor, in entry: AnimeEntry) -> Bool {
        guard let count = count(in: entry, season: anchor.seasonNumber) else {
            let seasons = entry.detail?.seasons ?? []
            return entry.type.seasonNumber == nil && !seasons.isEmpty
                && !seasons.contains { $0.seasonNumber == anchor.seasonNumber }
        }
        return anchor.episodeNumber > count
    }

    static func watched(_ anchor: EpisodeNoteAnchor, in entry: AnimeEntry) -> Bool {
        (entry.episodeProgress(forSeason: anchor.seasonNumber)?.watchedThroughEpisode ?? 0) >= anchor.episodeNumber
    }

    static func defaultSeason(for entry: AnimeEntry) -> Int {
        entry.type.seasonNumber
            ?? entry.orderedEpisodeProgresses.last?.seasonNumber
            ?? entry.detail?.seasons.map(\.seasonNumber).filter { $0 > 0 }.min()
            ?? 1
    }

    /// The first unwritten episode from the last watched one, or after the selected episode.
    ///
    /// From a selected episode it only moves forward, so repeated taps walk through the season and the chip
    /// disappears at its end. Once everything after progress has a note, it wraps to the start of the season
    /// to suggest missed episodes, still moving forward from a selected one.
    static func suggestion(
        for entry: AnimeEntry,
        after selected: EpisodeNoteAnchor?,
        excluding taken: Set<EpisodeNoteAnchor>
    ) -> EpisodeNoteAnchor? {
        guard entry.supportsEpisodeNotes else { return nil }
        let season = defaultSeason(for: entry)
        let watched = entry.episodeProgress(forSeason: season)?.watchedThroughEpisode ?? 0
        let selected = selected.flatMap { $0.seasonNumber == season ? $0.episodeNumber : nil }
        let count = count(in: entry, season: season)
        let isFree = { (episode: Int) in
            !taken.contains(.init(seasonNumber: season, episodeNumber: episode))
        }
        guard let count else {
            var episode = max(1, watched, (selected ?? 0) + 1)
            while !isFree(episode) { episode += 1 }
            return .init(seasonNumber: season, episodeNumber: episode)
        }
        let episode: Int?
        if let selected, selected > watched {
            episode = selected < count ? (selected + 1...count).first(where: isFree) : nil
        } else {
            let start = min(max(1, watched), count)
            let wrapStart = selected.map { $0 < start ? $0 + 1 : 1 } ?? 1
            episode = (start...count).first(where: isFree) ?? (wrapStart..<max(wrapStart, start)).first(where: isFree)
        }
        return episode.map { .init(seasonNumber: season, episodeNumber: $0) }
    }
}

// MARK: - Overview

/// The read-only All view inside the notes box; selecting a section edits that note.
fileprivate struct EntryNotesOverview<Menu: View>: View {
    let entry: AnimeEntry
    let onSelect: (EntryNoteScope) -> Void
    let onExpand: () -> Void
    @ViewBuilder let menu: (EpisodeNoteAnchor) -> Menu

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    let notes = entry.episodeNotes.filter { !$0.isEmpty }.sorted { $0.anchor > $1.anchor }
                    let overallIsEmpty = entry.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    if !overallIsEmpty || notes.isEmpty {
                        section(
                            title: String(localized: "Overall"),
                            text: overallIsEmpty ? String(localized: EntryDetailL10n.writeSomeThoughts) : entry.notes
                        ) { onSelect(.overall) }
                    }
                    ForEach(notes) { note in
                        let title = EntryNoteLabels.title(note.anchor, entry: entry)
                        section(
                            title: [title.primary, title.secondary].compactMap(\.self).joined(separator: " · "),
                            text: note.text
                        ) { onSelect(.episode(note.anchor)) }
                        .contextMenu { menu(note.anchor) }
                    }
                }
            }
            .scrollIndicators(.hidden)

            HStack {
                Text("Select a note to edit")
                    .font(.caption2)
                    .foregroundStyle(EntryNotesStyle.tertiaryText)
                Spacer(minLength: 4)
                Button("Expand", systemImage: "arrow.up.left.and.arrow.down.right", action: onExpand)
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.borderless)
            }
            .padding(.horizontal, 4)
        }
    }

    private func section(title: String, text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(EntryNotesStyle.secondaryText)
                    .lineLimit(1)
                Text(verbatim: text)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(EntryNoteSectionButtonStyle())
    }
}

/// Plain opacities instead of `.secondary`: the semantic styles render vibrantly on the
/// material box and are not drawn until a blur transition finishes.
enum EntryNotesStyle {
    static let secondaryText = Color.primary.opacity(0.5)
    static let tertiaryText = Color.primary.opacity(0.35)
}

struct EntryNoteSectionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                .fill.tertiary.opacity(configuration.isPressed ? 1 : 0),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

fileprivate struct EntryNotesBoxStyle: ViewModifier {
    #if os(macOS)
        static let inset: CGFloat = 8
    #else
        static let inset: CGFloat = 10
    #endif

    func body(content: Content) -> some View {
        content
            #if os(macOS)
                .padding(Self.inset)
                .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.separator, lineWidth: 0.5)
                }
            #else
                .padding(Self.inset)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.white.opacity(0.1), lineWidth: 0.5)
                }
            #endif
    }
}

extension View {
    fileprivate func chipText() -> some View {
        font(.footnote.weight(.semibold))
            .lineLimit(1)
            .fixedSize()
    }
}

/// The episode bookmark, styled like the editor's All button.
struct EpisodeBookmarkToggle: View {
    @Binding var isOn: Bool

    var body: some View {
        Button(isOn ? "Remove Bookmark" : "Bookmark", systemImage: isOn ? "bookmark.fill" : "bookmark") {
            isOn.toggle()
        }
        .labelStyle(.iconOnly)
        .font(.caption.weight(.semibold))
        .buttonStyle(.borderless)
        .tint(isOn ? .orange : .accentColor)
    }
}

extension AnimeEntry {
    /// Edits an episode note and records the edit with the open detail session, so its
    /// Discard reverts this note but leaves notes changed elsewhere alone.
    @MainActor @discardableResult
    func updateEpisodeNote(at anchor: EpisodeNoteAnchor, text: String, recordingIn session: EntryDetailSession?) -> Bool
    {
        guard updateEpisodeNote(at: anchor, text: text) else { return false }
        session?.recordEpisodeNoteEdit(at: anchor)
        return true
    }

    @MainActor
    func setEpisodeBookmarked(
        _ isBookmarked: Bool, at anchor: EpisodeNoteAnchor, recordingIn session: EntryDetailSession?
    ) {
        guard setEpisodeBookmarked(isBookmarked, at: anchor) else { return }
        session?.recordEpisodeBookmarkEdit(at: anchor)
    }

    @MainActor
    func episodeBookmarkBinding(at anchor: EpisodeNoteAnchor, recordingIn session: EntryDetailSession?) -> Binding<Bool>
    {
        Binding(
            get: { self.isEpisodeBookmarked(at: anchor) },
            set: { self.setEpisodeBookmarked($0, at: anchor, recordingIn: session) }
        )
    }
}

/// Keep the detail host stable while a notes sheet owns a picker or unsaved draft.
struct EntryNotesPresentationLifecycle: ViewModifier {
    @Environment(EntryDetailSession.self) private var session: EntryDetailSession?

    func body(content: Content) -> some View {
        content
            .onAppear { session?.isPresentingNotes = true }
            .onDisappear { session?.isPresentingNotes = false }
    }
}
