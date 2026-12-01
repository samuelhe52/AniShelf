# 049 — Detail sheet Cancel and Done: Plan

| Field | Value |
| --- | --- |
| Status | Implemented |
| Anchor date | 2026-12-01 |
| Origin | Maintainer found the detail sheet's save/discard confirmation confusing and unpredictable, and chose the system edit-sheet pattern after checking Apple's own apps |
| Related | [033-episode-notes](../033-episode-notes/000-plan.md), [008-multi-window-presentation audit backlog](../008-multi-window-presentation/002-audit-backlog.md), [031-iphone-duo-adaptation](../031-iphone-duo-adaptation/000-plan.md) |

## Background

The iOS entry detail had one trailing Done button, and edits applied live to the entry.
Two different rules guarded it:

- `shouldConfirmBeforeSaving` turned Done into a Save / Discard Changes menu only after a
  non-incremental note edit: the overall note no longer started with its original text,
  or an original episode note no longer started with its original text.
- `interactiveDismissDisabled` blocked swipe-to-dismiss whenever any tracked user
  information differed from the session baseline (`userInfoHasChanges`), which also
  covers status, score, dates, favorite, progress, and rewatch fields.

The maintainer recalls the original purpose: stop accidental note changes from being
saved with no way back. In practice, swipe silently did nothing after a tracking edit
while Done closed without asking, and whether Done asked depended on a prefix check
users cannot see.

## Goals

- One predicate decides whether leaving the sheet needs a decision: any unsaved change
  to the session's user information (`userInfoHasChanges`).
- Trailing checkmark saves and closes. A leading X appears only with unsaved changes
  and asks to discard them.
- With changes, swipe-down is blocked and presents the same confirmation as X.
- Without changes, the checkmark and swipe simply close.

### Non-goals

- The macOS inspector, which has no dismiss controls and keeps live edits and Revert Notes.
- Other exits from the iPad inspector host (selecting another entry, host migration);
  edits stay live there as before.
- The stale-baseline issue from the 008 audit backlog.

## Design / approach

In `MyAnimeList/Sources/Views/Library/EntryDetail/EntryDetailView.swift` (iOS only):

- Replace the Done control with a plain glass checkmark at `.sheetTrailing`, and add an
  X at `.cancellationAction` (`SheetCloseLabel`) only while there are unsaved changes.
  Each button is its own `View` struct, so toolbar morphs keep working.
- The X owns a `confirmationDialog` with a short message, Discard Changes (destructive),
  and Keep Editing (cancel). Discard calls `EntryDetailSession.discardUserEdits()` and
  closes.
- The checkmark calls `saveUserEdits()` when there are changes, then closes.
- Remove `shouldConfirmBeforeSaving` and the Done menu.
- Keep `interactiveDismissDisabled(hasUnsavedUserInfoChanges)` and add a swipe-attempt
  hook that presents the X's dialog.

SwiftUI offers no dismiss-attempt callback (checked against the iOS 27.2 SDK
interface), so a proposed new file,
`MyAnimeList/Sources/Utils/SheetDismissAttemptObserver.swift`, adds
`onSheetDismissAttempt(_:)`. It wraps the sheet's presentation-controller delegate in a
forwarding proxy that reports `presentationControllerDidAttemptToDismiss` and forwards
every other call to SwiftUI's delegate. The proxy is attached to the presentation
controller, so it outlives the observing view.

## Alternatives & decisions

| Choice | Reason and alternative |
| --- | --- |
| System edit-sheet pattern (Cancel/Done, swipe blocked and confirming when dirty) | Chosen by the maintainer after checking Apple's apps; one visible rule. |
| Keep the note-only prefix predicate for both swipe and Done | Considered first; rejected as still unpredictable, because users cannot see the prefix rule. |
| Swipe saves while Cancel is visible | Proposed by Claude, rejected: Apple's sheets never commit on swipe while a Cancel button is shown. |
| Single Done with live edits and no Cancel | Rejected: loses whole-session recovery for accidental note rewrites. |
| X hidden without changes | Maintainer review: with nothing to cancel, X duplicated the checkmark. |
| Plain checkmark rather than `Button(role: .confirm)` | Maintainer review: the system confirm role's tinted button was too prominent for the sheet's most common exit. |
| Dialog message | Maintainer review: without one, the iOS 26+ popover draws a lone destructive button nested in a container. |
| UIKit delegate proxy for swipe attempts | No SwiftUI API exists; the proxy forwards to SwiftUI's delegate rather than replacing it. |

## Validation and acceptance criteria

- `make build` and `make build-mac`.
- On the booted iPhone simulator: X and swipe close an unedited sheet; after an edit,
  swipe and X both show the discard dialog; Discard restores the edit; Keep Editing
  stays; checkmark saves.
- Existing `EntryDetailSessionTests` still pass. No new tests: the change is view wiring
  over already-tested session Save and Discard.

## Amendments

None yet.
