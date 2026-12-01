# 048 — Episode bookmarks: Action record

## Timeline

| Date | Change | Ref |
| --- | --- | --- |
| 2026-12-01 | Record the plan after an interactive HTML plan review. | Commit "Add episode bookmarks" |
| 2026-12-01 | Add `EpisodeBookmark`, schema V2.8.6, sync snapshot version 5, and preservation through export, conversion, duplicate repair, and paste. | Commit "Add episode bookmarks" |
| 2026-12-01 | Add the row swipe, Mac context menu, accessibility action, preview star, note-editor favorite, row star, detail-session Discard, and translations. | Commit "Add episode bookmarks" |
| 2026-12-01 | Maintainer rejected the first UI (a switch row in the note sheet, a text Save, no favorite in the inline editor). Replace it with one compact star toggle in the inline editor, note sheet, and preview; add `SheetConfirmLabel` so sheet Save is a checkmark on iOS (the label, reminder sheet, and AGENTS.md rule landed separately in `cdab66f4`); simplify the editor draft and shared favorite setters. An early commit of this work was undone at the maintainer's request. | Commit "Add episode bookmarks" |
| 2026-12-01 | Maintainer renamed the feature from favorites to bookmarks and asked for a balanced row badge. Renamed every identifier, file, storage field (`episodeBookmarksData`), CloudKit field (`episodeBookmarks`), export key (`bookmarked_episodes`), string, and this folder; swapped the star for `bookmark` glyphs; made the row badge `bookmark.circle.fill`, hierarchical like the watched check. Also enabled the leading swipe on macOS and dropped a redundant series-only gate in the sync snapshot (the model setter already enforces it). | Commit "Add episode bookmarks" |
| 2026-12-01 | Maintainer rejected purple; the bookmark tint became orange in the row badge, swipe, and toggle. The gap between the row's bookmark and watched badges went from 6 pt to 3 pt. | Commit "Add episode bookmarks" |

Implementation and runtime verification were delegated to a Codex session (gpt-6.2-sol, high effort); Claude Code reviewed the diff, fixed review findings, made the bookmark rename, and wrote these docs.

## Outcome and current state (as of 2026-12-01)

- `EpisodeBookmark` holds an `EpisodeNoteAnchor`, `isBookmarked`, and a normalized `updatedAt`. `isBookmarked == false` is a retained, clocked removal. `merged(_:_:)` keeps the later clock per anchor; a removal wins an equal clock; invalid anchors are dropped.
- Schema V2.8.6 adds `AnimeEntry.episodeBookmarksData`, written only on series rows; seasons read and write their parent's bookmarks filtered to their season, through `episodeNoteOwner`. V2.8.5 helper files now qualify their versioned model references. A lightweight V2.8.5 → V2.8.6 stage was added.
- `LibraryEntrySyncSnapshot` is version 5 and carries `episodeBookmarks` (populated only from series rows) in merge, normalization, clock accounting, and apply. `CloudLibrarySyncClient` writes an `episodeBookmarks` Bytes field and decodes it only for version ≥ 5, so a field left behind by an older writer is ignored; a corrupt payload throws `corruptEpisodeBookmarksPayload`. The change recorder and bootstrap conflict check include bookmark clocks. The dirty-queue bootstrap now uses `latestSyncClock` instead of a duplicate local helper.
- `UserEntryInfo.episodeBookmarks` travels in copied text and is ignored by paste. Exports add a `bookmarked_episodes` column/JSON key and a "Bookmarked Episodes" plain-text line. Conversion and duplicate repair carry or merge stored bookmarks. `updateUserInfo(from:)` does not touch bookmarks.
- `EpisodeRowView` shows `bookmark.circle.fill` (orange) 3 pt before `checkmark.circle.fill`; both use hierarchical rendering at `.subheadline.weight(.semibold)`, so they match in size and baseline. It reports "Bookmarked" in its accessibility value. Both platforms add a leading orange Bookmark/Remove Bookmark swipe (beside the existing trailing note swipe) and an accessibility action; macOS also adds the item to the row's context menu. `EpisodeBookmarkToggle` (in `EntryNotesSection.swift`) is the one bookmark control: a caption-sized icon-only `bookmark`, accent-tinted outline when off and orange fill when on, styled like the editor's All button. It sits at the leading end of the inline episode editor's bottom row (opposite All, only for an episode scope, writing immediately), at the bottom-leading corner of `EpisodeNoteEditor`'s field (level with the text), and in `EpisodePreviewCard`'s header. In `EpisodeNoteEditor` it edits the draft: Save applies only the fields changed from their opening values (kept in `@State` beside the draft), so a note or bookmark that sync changes while the sheet is open survives; Cancel discards both, and either change enables Save. The row, preview, and inline editor share `AnimeEntry.episodeBookmarkBinding(at:recordingIn:)` / `setEpisodeBookmarked(_:at:recordingIn:)`, next to the note equivalent.
- `SheetConfirmLabel` (`PlatformViewModifiers.swift`) draws a sheet's save button: a checkmark on iOS with the title as its accessibility label, text on macOS. The note editor, Airing Reminder Timing sheet, and detail Done button use it. The note editor's iOS Save moved to `.sheetTrailing`.
- `EntryDetailSession` records bookmark anchors it toggled; Discard restores their original values with new clocks and leaves other anchors alone. A restored parent's bookmarks join the Discard baseline.

Key source files:

- `DataProvider/Sources/DataProvider/Models/Other/EpisodeBookmark.swift`
- `DataProvider/Sources/DataProvider/Models/V2/SchemaV2_8_6.swift`
- `DataProvider/Sources/DataProvider/Models/V2/AnimeEntryV2_8_6.swift`
- `DataProvider/Sources/DataProvider/MigrationPlan.swift`
- `DataProvider/Sources/LibrarySync/LibraryEntrySyncSnapshot.swift`
- `DataProvider/Sources/LibrarySync/CloudLibrarySyncClient.swift`
- `MyAnimeList/Sources/Models/Library/EntryDetailSession.swift`
- `MyAnimeList/Sources/Views/Library/EntryDetail/EntryDetailCardComponents.swift`
- `MyAnimeList/Sources/Views/Library/EntryDetail/EntryDetailEpisodeSections.swift`
- `MyAnimeList/Sources/Views/Library/EntryDetail/EpisodeNoteEditor.swift`

## Deviations from plan

- The feature was planned and first built as episode favorites with a yellow star; the maintainer renamed it to bookmarks before release.
- The plan did not put the control in the inline Notes editor; the maintainer expected it there, and it was added. The plan limited the leading swipe to iOS; it now applies on macOS too, like the row's trailing note swipe. The first note-sheet control was a labeled switch row, rejected as out of balance with the app and replaced by the shared star toggle.
- Sheet Save buttons were unified on a checkmark (`SheetConfirmLabel`), outside the original plan.
- The row's swipe actions use the existing non-List swipe container, which needs iOS 27 or macOS 27. On iOS 26 and macOS 26 the preview toggle, note editors, macOS context menu, and accessibility action remain the entry points (as reported by the implementer).
- The existing `Unfavorite` Japanese string (used by the entry heart) was corrected from 「お気に入り解除済み」 (a state) to 「お気に入りから削除」 (an action). After the rename this feature no longer uses that key; the correction stays as a standalone fix.

## Validation

Results below were reported by the Codex implementer, except where noted.

| Check | Result |
| --- | --- |
| `make test-dataprovider` filtered to favorite, note, migration, and sync tests | Passed: 85 tests, including V2.8.5 → V2.8.6 migration and reopen, merge rules, and version-5 CloudKit decoding. |
| Focused app tests on the iPhone 18 Pro simulator (six suites, via a temporary `.xctestrun` with an empty in-memory fixture host) | Passed: 88 tests, zero failures or skips. |
| `make build-mac` | Passed (implementer); passed again after review (Claude Code, full working tree). |
| `make run-sim DEVICE_PROCESS_LAUNCH_ARGS='-library-fixture 800'` on the booted iPhone 18 Pro, iOS 27.2 | Leading swipe added and removed favorites; the star appeared before the watched check; trailing swipe still opened Add Note; preview star toggled both ways; editor Save applied a favorite-only draft and Cancel discarded a typed note and favorite change; detail Done kept a favorite, and a later Cancel restored both an unfavorited and a newly favorited episode; the Japanese Unfavorite label worked. Screenshots were inspected by the implementer and are not retained in Git. |
| `swift format lint` on touched Swift files, `git diff --check` | Clean (Claude Code / implementer). |
| UI rework, implementer | `make build`, `make build-mac`, 115 focused simulator app tests, and 85 DataProvider tests passed; inline, sheet, preview, and Airing Reminder Timing checkmark were exercised on the simulator in light and dark. |
| UI rework, Claude Code follow-up (toggle alignment and tint, accessibility, label cleanup; before the bookmark rename) | `make build-mac` passed; `make test-app-sim APP_TEST_ONLY='MyAnimeListTests/EntryDetailSessionTests'` passed. With `make run-sim DEVICE_PROCESS_LAUNCH_ARGS='-library-fixture 24'` (Japanese locale), `sim-use` confirmed: the inline star aligns with All's inset and toggles outline/fill; the sheet star aligns with the text in light and dark; a favorite-only sheet Save enabled the checkmark and starred the row; both rows reported "Favorited"; detail Cancel → Discard reverted both favorites after reopening. |
| Bookmark rename, Claude Code | `make build-mac` passed; `make test-dataprovider` passed (two Swift Testing runs of 73 tests each); `swift format lint` clean on touched files except a pre-existing warning in `EntryDetailView.swift`; `git diff --check` clean. On the booted iPhone 18 Pro (`-library-fixture 24`, Japanese locale) the leading swipe showed 「ブックマーク」 and adding it put the badge (then purple) on the row. The fixture's episodes all air in 2027, so the badge was not seen beside a watched check. App test suites were not rerun after the rename. |
| Orange tint and 3 pt badge gap, Claude Code | `make build-mac` passed after each change. Not checked at runtime. |

## Open questions

- Promote the `LibraryEntry.episodeBookmarks` Bytes field in the CloudKit production schema before release. Version-4 clients quarantine version-5 records.
- Two-device CloudKit convergence, the macOS swipe and context menu at runtime, VoiceOver action invocation, and iOS 26 were not exercised.
- If the CloudKit development schema already gained an `episodeFavorites` field from pre-rename runs, it is unused; do not promote it.
- Simulator stores opened by the pre-rename build carry an `episodeFavoritesData` column under the same V2.8.6 stamp; reinstall the simulator app if it fails to open.
- Update `../anishelf-site` feature copy if episode bookmarks are announced. That repository was not edited.
