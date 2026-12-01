# 049 — Detail sheet Cancel and Done: Action record

## Timeline
| Date | Change | Ref |
| --- | --- | --- |
| 2026-12-01 | Replaced the conditional Done menu with X and checkmark; swipe-down with unsaved edits presents the X's discard dialog. | Commit "Replace detail Done menu with Cancel and Done" |
| 2026-12-01 | Maintainer review: X shown only with unsaved edits, plain checkmark instead of the confirm role, and a message in the discard dialog. | Commit "Replace detail Done menu with Cancel and Done" |

## Outcome and current state (as of 2026-12-01)

On iOS, both detail hosts (sheet and iPad inspector) show a checkmark at `.sheetTrailing`,
plus an X at `.cancellationAction` while there are edits. `hasUnsavedUserInfoChanges`
(`userInfoHasChanges` against the session baseline) is the only predicate:

- X (edits only): asks Discard Changes / Keep Editing, with a message that the changes
  haven't been saved.
- Checkmark: `saveUserEdits()` when there are edits, then closes.
- Swipe: closes; with edits, `interactiveDismissDisabled` blocks it and
  `onSheetDismissAttempt` presents the X's dialog.

`shouldConfirmBeforeSaving` and the Save / Discard Done menu are gone. The checkmark is a
plain `checkmark` symbol button, not the tinted `Button(role: .confirm)`.

- `MyAnimeList/Sources/Views/Library/EntryDetail/EntryDetailView.swift`
- `MyAnimeList/Sources/Utils/SheetDismissAttemptObserver.swift`
- `MyAnimeList/Sources/Views/Library/EntryDetail/EntryDetailSupport.swift`
- `MyAnimeList/Resources/Localizable.xcstrings` (Keep Editing)

## Deviations from plan

The review round changed the X's visibility, the checkmark style, and the dialog
message; the plan was corrected in place.

## Validation

- `make build` and `make build-mac` succeeded.
- `make test-app-sim APP_TEST_ONLY='MyAnimeListTests/EntryDetailSessionTests'` passed.
- iPhone 18 Pro simulator, iOS 27, Japanese locale, sheet host: an unedited sheet
  closed on swipe; after toggling favorite, swipe was blocked and the Discard Changes
  popover appeared from the X; tapping outside kept the sheet; X then Discard closed
  it and reopening showed favorite restored; favorite plus checkmark closed without a
  dialog and reopening showed it saved. The test entry was restored afterwards.
- After the review round, same simulator: an unedited sheet showed only the checkmark;
  favoriting added the X; swipe showed the dialog with its message above Discard
  Changes; Discard restored the favorite. `make build-mac` succeeded again.
- The maintainer checked the build on the iPad Pro 13-inch (M5) simulator and reported
  that it looks fine; the specific cases checked were not recorded.

## Open questions

- The swipe hook depends on SwiftUI's sheet keeping a UIKit presentation-controller
  delegate that the proxy can wrap. It was verified on the iOS 27 simulator only, not
  on iOS 18 or 26.
- Keep Editing in a non-popover action sheet and VoiceOver labels were not exercised.
