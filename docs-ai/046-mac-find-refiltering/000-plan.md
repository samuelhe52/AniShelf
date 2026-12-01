# 046 — Mac Find refiltering: Plan

| Field | Value |
| --- | --- |
| Status | Implemented |
| Anchor date | 2026-12-01 |
| Origin | Found while adding episode notes to library search: Mac toolbar Find re-ran its full-library match on every window update. The maintainer asked to measure with the 800-entry fixture, then fix. The approach was agreed in conversation before implementation; this plan was written afterwards, together with the action record. |
| Related | [021-mac-selection-model](../021-mac-selection-model/000-plan.md), [023-library-display-cache](../023-library-display-cache/000-plan.md), [040-per-entry-display-updates](../040-per-entry-display-updates/000-plan.md), [041-mac-inspector-selection-latency](../041-mac-inspector-selection-latency/000-plan.md) |

## Background

`MacLibraryView.visibleDisplayItems` filtered `scope.displayItems` with
`LibrarySearchService.matcher(for:)` each time it was read. The root body read it
twice per update (the browser stack and the inspector's `displayItems`). A
non-matching entry runs every match predicate, each lowercasing fresh strings, so
one scan costs roughly 23–26 ms (median) in a Debug build of the 800-entry
fixture. Without Find text the property returned the cached display list, so the
cost appeared only while Find was active.

The root body re-ran far more often than the query changed:

- **Keystrokes.** `MacLibraryFind` debounces `query` by 200 ms, but each keystroke
  still updated the root view, so the debounce saved no scans.
- **Selection changes.** `persistSelection` wrote `@SceneStorage("librarySelection")`
  on the root view on every change, which bypassed the selection isolation from
  021/041.
- **Entry edits.** The scan ran inside the body, so Observation registered every
  entry property the matcher read; any edit updated the root view.

## Goals

- A window update with an unchanged query and display list does not rescan the library.
- Keystrokes and selection changes do not update `MacLibraryView`'s body.
- Find still reflects saved and unsaved edits that change what matches.

### Non-goals

- Making one scan cheaper, for example with a precomputed lowercased search string
  per entry. That is the next step if edits or real query changes still feel slow.
- The search page's library mode, which scans once per submitted query.

## Design / approach

1. **Kept Find result.** `MacLibraryFind.visibleItems(in:)` returns the scope's
   display items when the query is empty. Otherwise it keeps the filtered result
   keyed by query and `LibraryBrowseScope.displayRevision` (new; the display
   generation, read after the display is current). The filter runs inside
   `withObservationTracking`; a change to any property it read clears the result and
   bumps an observed `resultRevision`, the same pattern `LibraryBrowseScope` uses for
   its records. A token discards callbacks from superseded computations.
2. **Scene storage out of the root body.** `MacLibrarySceneStorage` (a view
   modifier) owns `@SceneStorage("libraryFind")` and `@SceneStorage("librarySelection")`
   and the observers that read or write them. `MacLibraryView` keeps the restoration
   rules; `restoreWindowState`, `restoreFindText`, `restoreSelection(fromStored:)` and
   `persistSelection` now take and return plain values.
3. **Find field binding out of the root body.** `MacLibraryFindField` (a view
   modifier) creates the `$find.text` binding and applies `.searchable`.

## Alternatives & decisions

| Choice | Reason and alternative |
| --- | --- |
| Track the matcher's reads instead of keying on the display revision alone | Unsaved edits that change a match (notes, names) do not always rebuild the display list; the measurement showed notes edits invalidating through tracking, not a display rebuild. Keying only on the display revision would show stale results. |
| Key on `displayRevision`, not on display IDs | Rebuilt display items carry new row snapshots under the same IDs; an ID key would keep serving stale snapshots. |
| Move `.searchable` into its own modifier | Measured: with a constant binding the root body ran once while typing instead of seven times. A plausible reading is that SwiftUI attributes the field's reads of the binding to the body that created it; the mechanism itself was not confirmed. |
| Move the scene storage, not just the `onChange` observers | Measured: disabling the `storedSelection` write alone cut selection-phase reads from 77 to 17. The write invalidates the view that owns the storage, so ownership has to move. The `@AppStorage` last-inspected write had no measurable effect and stays on the root. |

## Validation and acceptance criteria

- Temporary in-app harness, 800-entry fixture, Debug build: count scans, result
  reads, and scan time while refining a query, stepping the selection, and editing
  notes; compare before and after.
- A focused test that a kept result follows an edit that changes what matches,
  shown to fail with the invalidation removed.
- `make build-mac`, `make build`, and the Mac selection and search test suites.
- Maintainer pass: Find text and selection restore after relaunch; the Find field
  focuses, types, clears and responds to ⌘F as before.

## Amendments

None yet.
