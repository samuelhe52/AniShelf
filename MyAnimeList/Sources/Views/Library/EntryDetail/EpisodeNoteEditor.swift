//
//  EpisodeNoteEditor.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/10/26.
//

import DataProvider
import SwiftUI

/// The episode-list shortcut edits a draft of the note and bookmark.
struct EpisodeNoteEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(EntryDetailSession.self) private var session: EntryDetailSession?
    let entry: AnimeEntry
    let anchor: EpisodeNoteAnchor
    @State private var text: String
    @State private var isBookmarked: Bool
    /// Values when the editor opened, so Save writes only the fields the user changed
    /// and leaves values that sync or another window changed meanwhile alone.
    /// State, like the draft, so a parent re-render cannot move the baseline under it.
    @State private var openingText: String
    @State private var openingIsBookmarked: Bool

    init(entry: AnimeEntry, anchor: EpisodeNoteAnchor) {
        self.entry = entry
        self.anchor = anchor
        let text = entry.episodeNote(at: anchor)?.text ?? ""
        let isBookmarked = entry.isEpisodeBookmarked(at: anchor)
        _text = State(initialValue: text)
        _isBookmarked = State(initialValue: isBookmarked)
        _openingText = State(initialValue: text)
        _openingIsBookmarked = State(initialValue: isBookmarked)
    }

    private var savedText: String { entry.episodeNote(at: anchor)?.text ?? "" }
    private var title: (primary: String, secondary: String?) { EntryNoteLabels.title(anchor, entry: entry) }
    private var isTextEdited: Bool { text != openingText }
    private var isBookmarkEdited: Bool { isBookmarked != openingIsBookmarked }
    private var hasDraftChanges: Bool { isTextEdited || isBookmarkEdited }

    var body: some View {
        #if os(macOS)
            macBody
        #else
            iOSBody
        #endif
    }

    private var field: some View {
        VStack(alignment: .leading, spacing: 0) {
            PlaceholderTextEditor(text: $text, placeholder: "Write an episode note…", autofocus: true)
                .accessibilityLabel(Text(verbatim: title.primary))
                .accessibilityIdentifier("episodeNote.editor")
                .padding(.top, 6)
            // Inset like the inline editor's bottom row, level with the text.
            EpisodeBookmarkToggle(isOn: $isBookmarked)
                .padding(.horizontal, 4)
                .padding(.bottom, 10)
        }
        .padding(.horizontal, 10)
    }

    private func save() {
        if isTextEdited { entry.updateEpisodeNote(at: anchor, text: text, recordingIn: session) }
        if isBookmarkEdited { entry.setEpisodeBookmarked(isBookmarked, at: anchor, recordingIn: session) }
        // Keep the draft if the season lost its parent series mid-edit.
        if entry.supportsEpisodeNotes { dismiss() }
    }

    private func delete() {
        entry.updateEpisodeNote(at: anchor, text: "", recordingIn: session)
        dismiss()
    }

    #if os(macOS)
        /// Laid out like the app's other Mac sheets: heading, field, then one action row.
        private var macBody: some View {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: title.primary)
                        .font(.title2.weight(.semibold))
                    if let secondary = title.secondary {
                        Text(verbatim: secondary)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }

                field
                    .frame(minHeight: 180)
                    .background(.background, in: RoundedRectangle(cornerRadius: 10))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(.quaternary, lineWidth: 0.5)
                    }

                HStack(spacing: 8) {
                    if !savedText.isEmpty {
                        Button("Delete Note", role: .destructive, action: delete)
                    }
                    Spacer()
                    Button("Cancel") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    // Return types a newline in the field, so Save takes Command-Return.
                    Button("Save", action: save)
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(!hasDraftChanges)
                }
                .buttonStyle(.bordered)
            }
            .padding(24)
            .frame(width: 460)
        }
    #else
        private var iOSBody: some View {
            NavigationStack {
                VStack(spacing: 16) {
                    field
                        .background(Self.fieldBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    if !savedText.isEmpty {
                        Button("Delete Note", role: .destructive, action: delete)
                            .font(.body.weight(.semibold))
                    }
                }
                .padding([.horizontal, .bottom])
                .padding(.top, 4)
                .background(Self.sheetBackground)
                .preferredNavigationBarScrollEdgeEffect()
                .navigationTitle(Text(verbatim: title.primary))
                .navigationSubtitle(Text(verbatim: title.secondary ?? ""))
                .inlineNavigationTitle()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(action: dismiss.callAsFunction) {
                            SheetCloseLabel(title: "Cancel")
                        }
                        .accessibilityLabel(Text("Cancel"))
                    }
                    ToolbarItem(placement: .sheetTrailing) {
                        Button(action: save) { SheetConfirmLabel() }
                            .disabled(!hasDraftChanges)
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .interactiveDismissDisabled(hasDraftChanges)
        }
    #endif

    #if os(iOS)
        private static let fieldBackground = Color(uiColor: .secondarySystemGroupedBackground)
        private static let sheetBackground = Color(uiColor: .systemGroupedBackground)
    #endif
}
