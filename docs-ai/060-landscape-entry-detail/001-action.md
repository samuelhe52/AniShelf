# 060 — iPhone Landscape Entry Detail: Action Log

## Timeline

| Date | Change | Ref |
| --- | --- | --- |
| 2026-12-18 | Landscape page, panel and rotation shipped after two review rounds | this commit |

## Outcome on 2026-12-18

The three detents, opening height, action placement and leading gradient described here were superseded by [002](002-compact-summary.md). The compact summary now opens first. A drag can reach the full panel and keep scrolling.

On an iPhone in landscape (no vertical Duo toolbar), the entry detail sheet shows `EntryDetailLandscapePage`:
- full-bleed artwork
- a leading column with the title, metadata and quick actions
- `EntryDetailLandscapePanel` on the trailing half, holding the existing detail sections

The layout rule lives in `EnvironmentValues.isLandscapePhone`, shared with `LibraryView`. The panel is one `ScrollView` whose `PanelSnapBehavior` rests it at three detents: handle only, half and full. Landscape opens at half. Past full, the content scrolls freely within the same drag.

## Deviations from plan

| Change | Reason |
| --- | --- |
| Rotation fades the portrait page in over 0.16 s instead of morphing the artwork with `matchedGeometryEffect`. | The morph needed the portrait hero image outside the scroll view, following the hero on every portrait scroll frame. That cost every iPhone a per-frame matched-geometry follower, dropped `verticalBarBackgroundExtension()` on iPhone Duo, and clipped mid-rotation. The fade, taken from PR #50, was judged enough. Portrait still lands at the top, and landscape opens at half. |
| Three detents instead of two (collapsed and expanded). | The collapsed position now hides everything except the handle, so the artwork can be seen clear. Half remains the opening state. |
| Pull-to-close starts only from the handle-only detent, through a `DragGesture` that watches for the drag to end, running alongside the scroll. | A compact-height sheet with dismissal disabled for unsaved edits reports no dismissal attempt, and the remaining pull distance is too short for the sheet's own pan. A second pull from handle-only asks before discarding edits. |
| The system toolbar stays. The panel's scroll view sits below the navigation bar, and only its glass extends behind the bar. | A first build hid the navigation bar and drew its own X and Done, because the sheet's navigation-bar pan took downward drags on a grabber under the bar. That duplicated `toolbarContent` and was rejected. |
| The info column uses the full height, and slides down to clear the X only while the X shows. | A fixed gap reserved for a button that appears only with unsaved edits wasted the top of the column. |
| Long press to peek was added (it was a non-goal). | Hold 0.4 s on the artwork, and the panel, column and toolbar fade out until release. It hides the logo too. |
| The backdrop dims toward the trailing edge, scaled by panel height: none at handle-only, full at full. A fixed leading gradient stays. | This is PR #50's dim. It darkens behind the panel and keeps the leading artwork bright. Without the leading gradient, white metadata was unreadable on bright artwork. |
| On iPhone the entry detail sheet's `presentationBackground` is black. | The sheet and its navigation stack resize in different phases of rotation. The exposed strip was white before the portrait page faded in. Both pages draw their own backgrounds, so the black shows only during that gap. |

## Evidence

Runtime checks were run on the iPhone 18 Pro simulator, with recordings of:
- rotation both ways (frame sequences)
- the three detents and pull-to-close
- the peek
- the X and the column movement
- the toolbar buttons at full expansion
- portrait hero scrolling
- edit, Jump to Episodes and the notes caret

The focused simulator tests and `make build-mac` passed. `EntryDetailSessionTests.undatedSeriesUpdatesHiddenParentAndCountsWithAirtimesOff` fails ("The parent already exists"). It fails the same way on a clean `a841ec05`, so this change didn't cause it.

## Open issues

- At this stage the iPhone Duo, spoken VoiceOver and the Mac cinematic header had no runtime checks. [062](../062-duo-entry-detail/001-action.md) covers later Duo validation.
- A dark strip still shows briefly at the sheet edge during rotation.
- [061](../061-ipad-expanded-detail/001-action.md) and [062](../062-duo-entry-detail/001-action.md) subsequently implemented the iPad expansion and Duo adaptations. PR #50's branded background artwork is deferred.
