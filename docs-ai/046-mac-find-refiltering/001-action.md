# 046 — Mac Find refiltering: Action record

## Timeline

| Date | Change | Ref |
| --- | --- | --- |
| 2026-12-01 | Measured the baseline with a temporary in-app harness (not committed). | This record |
| 2026-12-01 | Kept Find result; scene storage and Find field moved into modifiers; measured after each step. | Git history |
| 2026-12-01 | Maintainer runtime pass: restoration and the Find field work; committed with these docs. | Git history |

## Outcome and current state (as of 2026-12-01)

1. `MacLibraryView.visibleDisplayItems` returns `find.visibleItems(in: scope)`.
   `MacLibraryFind` keeps the filtered result by query and
   `LibraryBrowseScope.displayRevision`, and drops it when a property the match read
   changes.
2. `MacLibrarySceneStorage` owns the saved Find text and selection; the restoration
   rules in `MacLibraryView+Actions.swift` take and return values.
   `MacLibrarySelectionObservers` only publishes the command actions.
3. `MacLibraryFindField` applies `.searchable` with the `$find.text` binding.

Key files:

- `MyAnimeList/Sources/Mac/MacLibraryFind.swift`
- `MyAnimeList/Sources/Mac/MacLibraryView.swift`
- `MyAnimeList/Sources/Mac/MacLibraryView+Actions.swift`
- `MyAnimeList/Sources/ViewModels/Library/LibraryBrowseScope.swift`
- `MyAnimeList/Tests/MyAnimeListTests/MacLibrarySelectionTests.swift`

### Measurements

The harness launched the Debug Mac app with `-library-fixture 800` and, with
the inspector shown, ran three phases: refine an active query from "l" to "lantern"
(6 keys, 120 ms apart), select 30 matched entries one at a time (150 ms apart), and
make 10 unsaved notes edits on entries Find did not show (150 ms apart). Each
configuration ran twice; ranges cover both runs. A "read" is one read of the Find
result; the root body reads it twice per update.

| Phase | Before: scans / scan time | After: scans / scan time | Reads, before → after |
| --- | --- | --- | --- |
| Typing, 6 keys | 27 / ~300 ms | 1 / 26–42 ms | 27 → 3 |
| Selection, 30 steps | 71–73 / 1.69–1.73 s | 8–11 / 206–288 ms | 71–73 → 17–23 |
| Notes edits, 10 | 21 / ~600 ms | 10 / ~263 ms | 21 → 21 |

Intermediate steps, each from one or two runs:

- With only the kept result, typing still read 27 times and selection 77, as cache
  hits.
- Disabling the `storedSelection` write cut selection reads to 17; disabling the
  last-inspected `@AppStorage` writes did not change them (77).
- With scene storage moved, typing still read 15 times (7 root updates). With a
  constant `.searchable` binding it read 3; moving the binding into
  `MacLibraryFindField` gave the same 3.
- The selection-phase rescans that remain all came from display rebuilds, not
  from the Find tracking. The note-edit rescans all came from the tracking.

One scan has a median of 23–26 ms and a maximum of 42–68 ms in Debug. Release was
not measured.

## Deviations from plan

The approach discussed before implementation expected only the scene-storage
observers to update the root body on keystrokes. Measurement showed the
`.searchable` binding also did, which added `MacLibraryFindField`.

## Validation

- `make test-app-mac APP_TEST_ONLY='MyAnimeListTests/MacLibrarySelectionTests MyAnimeListTests/LibraryMetadataRefreshTests MyAnimeListTests/LibraryEntryInteractionStateTests'`
  passed, including the new `findResultFollowsEditsToMatchedText`.
- With `self.result = nil` removed from the invalidation, that test failed; restored.
- `make build` (iOS) and `make build-mac` passed.
- Maintainer runtime pass on macOS: Find text and selection restoration after relaunch,
  and the Find field's focus, typing, clearing and ⌘F behavior, work as before.

## Open questions

- Why the `.searchable` binding's reads update the body that created it is
  inferred from the measurement, not confirmed.
- Selecting some entries rebuilds the scope's display list (8 of 30 steps in the
  harness), which also forces a Find rescan. The cause was not traced.
- Each edit that touches a matched-on property costs one full rescan
  (about 25 ms in Debug). A precomputed per-entry search string would reduce it.
- The new test waits 400 ms for the 200 ms query debounce; a heavily loaded test
  host could make it flaky.
