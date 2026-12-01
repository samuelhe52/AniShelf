# 048 — Episode bookmarks: Plan

| Field | Value |
| --- | --- |
| Status | Implemented — production CloudKit sync and macOS runtime interaction unverified |
| Anchor date | 2026-12-01 |
| Origin | Maintainer request: "allow users to mark a specific episode as favorited/bookmarked". Decisions taken from an interactive HTML plan review on 2026-12-01. |
| Related | [033 Episode notes](../033-episode-notes/000-plan.md), [046 Detail sheet Cancel and Done](../046-detail-sheet-dismissal/000-plan.md) |

## Background
Entries can be favorited (heart) and episodes can carry notes, but a user cannot mark a single episode. Episode notes (033) already establish the per-episode anchor, series-row ownership, independent sync clocks, and preservation paths that this feature reuses.

## Goals
- Bookmark or unbookmark an episode from its row: a leading swipe action on iOS and macOS (the trailing swipe keeps Add/Edit Note), a context-menu item on macOS, an accessibility action, a bookmark button in the episode preview card, and a toggle in the episode-note editors.
- Show a bookmark badge on bookmarked episode rows in every episode list, before the watched check. Rows without a bookmark do not change.
- Share bookmarks between a series and its seasons, exactly like episode notes. Movies and parentless seasons offer no bookmark action.
- Sync bookmarks independently per episode; a removal must not be resurrected by a stale device.
- Preserve bookmarks through export, series/season conversion, and duplicate repair.
- Detail Cancel reverts the bookmark toggles that detail session made, and only those.

### Non-goals
Library-wide bookmarked-episode lists, filters, or statistics; a "Bookmarked Episodes" section in the detail; search over bookmarks; renaming `EpisodeNoteAnchor`; paste of user info changing bookmarks (it ignores them, as it ignores episode notes); website edits.

## Design / approach
- **Value type.** `DataProvider/Sources/DataProvider/Models/Other/EpisodeBookmark.swift`:
  `EpisodeBookmark { anchor: EpisodeNoteAnchor, isBookmarked: Bool, updatedAt: Date }`, `Codable, Equatable, Sendable, Identifiable` (id = anchor). `isBookmarked == false` is a clocked removal that is retained. `updatedAt` is normalized with `LibrarySyncTimestamp.normalized`. `static func merged(_:_:)` is deterministic and commutative: the later clock wins; on an equal clock a removal wins; anchors with `seasonNumber < 0` or `episodeNumber <= 0` are dropped.
- **Storage.** New schema `SchemaV2_8_6` adds `AnimeEntry.episodeBookmarksData: Data? = nil`, encoded `[EpisodeBookmark]`, stored only on the series row. V2.8.5 shipped in v1.105.0, so it must not be edited in place. Add a lightweight `V2_8_5 → V2_8_6` stage, advance `CurrentSchema`, and qualify versioned references in V2.8.5 files as AGENTS.md describes.
- **AnimeEntry API**, mirroring `EpisodeNote.swift`: `storedEpisodeBookmarks` (raw, includes removals; used by sync, conversion, duplicate repair), `episodeBookmarks` (via `episodeNoteOwner`, season-filtered), `isEpisodeBookmarked(at:)`, and `setEpisodeBookmarked(_:at:date:)` returning `Bool` (false when unchanged or unsupported), with the new clock from `LibrarySyncTimestamp.next`. Decode through a byte-keyed cache like `DecodedEpisodeNotes` so row rendering does not decode the payload per lookup.
- **Detail session.** `EntryDetailSession` records edited bookmark anchors (like `editedEpisodeNoteAnchors`); `discardUserEdits()` restores the original value for those anchors only, with a new clock; `saveUserEdits()` clears them.
- **UI.** `EpisodeRowView` (`MyAnimeList/Sources/Views/Library/EntryDetail/EntryDetailCardComponents.swift`): leading swipe "Bookmark"/"Remove Bookmark" with `bookmark`/`bookmark.slash`, orange tint; macOS context menu and accessibility action; `bookmark.circle.fill` in `statusAccessory` before `checkmark.circle.fill`, both hierarchical at the same font, 3 pt apart, so they match in size and baseline and read as one group. One compact bookmark toggle (`EpisodeBookmarkToggle`, styled like the inline editor's All button) appears in `EpisodePreviewCard` (`EntryDetailEpisodeSections.swift`), the inline episode editor in `EntryNotesSection.swift` (opposite All), and `EpisodeNoteEditor`. In the sheet editor it is part of the draft — Save applies text and bookmark, Cancel discards both; saving with only a bookmark change saves the bookmark. Sheet Save uses a checkmark on iOS (`SheetConfirmLabel`).
- **Sync.** `LibraryEntrySyncSnapshot.currentSchemaVersion` becomes 5 with an `episodeBookmarks` array merged by `EpisodeBookmark.merged`, included in clock accounting and remote apply. `CloudLibrarySyncClient` writes a new `episodeBookmarks` Bytes field and decodes it for schema version ≥ 5. `LibrarySyncChangeRecorder` and the bootstrap conflict check include bookmark clocks.
- **Preservation.** `UserEntryInfo.episodeBookmarks` (copy carries it, paste ignores it); `LibraryExportManager` adds a `bookmarked_episodes` JSON column, a JSON key, and a plain-text label (bookmarks only, no removals); `LibraryEntryConverter` and `LibraryDuplicateRepair` carry or merge bookmarks as they do notes.
- **Localization.** New strings get `ja` and `zh-Hans` translations in `MyAnimeList/Resources/Localizable.xcstrings`.

## Alternatives & decisions
| Choice | Reason and alternative |
| --- | --- |
| "Bookmark" with a bookmark glyph, orange | The heart stays for entry favorites, and "favorite" for an episode read as the same concept. The first build used "Favorite" with a yellow star; the maintainer switched to bookmark before release. Orange is the traditional bookmark color and contrasts with the blue watched check. Airing reminders also use orange but never appear on episode rows. Purple was tried and rejected by the maintainer; teal sits too close to blue, green and mint read as watched, pink as the heart, and yellow as score stars. |
| Own field in V2.8.6 | A flag inside `EpisodeNote` avoids the SwiftData bump, but a bookmark without text would look like a deleted note to every `isEmpty` check, and the flag would need its own clock anyway. |
| Bool with clock, not a set of anchors | A set cannot represent a removal, so a stale device would resurrect it. |
| Separate clocks from notes | Bookmarking on one device and editing the note on another must not overwrite each other. |
| Cancel reverts toggles | Matches episode notes and the entry favorite inside the detail session. |
| Badge on rows only | Smallest surface; a detail section or episode filter can follow. |
| Editor toggle follows the draft | The editor's rule is that Cancel never touches saved data. |

## Validation and acceptance criteria
- DataProvider tests: `EpisodeBookmark.merged` (later clock wins, removal wins ties, commutative), V2.8.5 → V2.8.6 migration and reopen, sync snapshot round-trip and version-5 decode. Extend existing test files where they fit.
- App tests: detail Discard reverts only session-toggled bookmarks; conversion/duplicate repair/export keep bookmarks.
- `make build-mac` passes.
- Runtime on the booted iOS simulator (`make run-sim`): swipe to bookmark, badge on row, preview toggle, editor toggle with Save and Cancel, detail Cancel revert.

## Amendments
- Updated 2026-12-01: after the maintainer rejected the first UI, the control became one compact toggle in the inline editor, note sheet, and preview, and sheet Save became a checkmark — recorded in [001-action.md](001-action.md).
- Updated 2026-12-01: the leading swipe also applies on macOS, matching the row's existing trailing note swipe; the plan had limited it to iOS without a reason.
- Updated 2026-12-01: renamed from episode favorites (yellow star) to episode bookmarks (orange bookmark, after purple was tried and rejected) across UI, code, storage, sync, export, and this folder, before anything shipped; the row badge became a hierarchical circle to balance the watched check. This text was rewritten in place to the new names — recorded in [001-action.md](001-action.md).
