# 052.007 — iPad inspector motion and the reminder bell

## Context

Samuel reported two iPad timeline issues:

- Opening or closing the inspector did not animate the day strip or the toolbar.
- Turning a show's notifications on or off from the inspector updated the bell on its timeline row without animation.

## Change

**The inspector's resize.** The inspector slides, but the page gets its new width in a
later, unanimated update: logged at about 375 ms after the inspector state changed when
opening (while the card loads) and about 65 ms after when closing. The strip took that
width in one frame, and its re-centring on resize (`2fff36af`) jumped with it, leaving
today off centre when closing.

`AiringTimelinePage` (iOS) sets `.smooth(duration: 0.3)` with a transaction keyed on
`AiringTimelineEpisodePresenter.isInspectorPresented`, as the grid does. The animation is set
in the update where the inspector changes, about 400 ms before the width arrives, yet that
later resize animates; no later transaction carries it. Why SwiftUI carries it over is not
documented; this rests on recordings and logs.

The width animating does not move the strip's scroll offset, so `AiringTimelineDayStrip`
still re-centres the highlighted day itself. It takes `isInspectorPresented` and compares it
with the value at its last width: when they differ, the width change is the inspector's, and
it re-centres one turn later with the same animation. Otherwise, such as during a live window
resize or while days load, it re-centres at once. The change covers only the timeline page;
gallery, list and grid keep their own handling.

**The bell.** Reminders change in an async coordinator call, which carries no animation.
The row animates on `hasReminder`, and the bell uses the system symbol transition (`ad39983d`).

## Alternatives & decisions

| Tried | Result |
| --- | --- |
| `withAnimation` around the inspector binding in `LibraryView` | No visible change; the content column still took its final width at once. |
| Marking a pending resize when the inspector changes, and animating the page's next unanimated transaction (first version of this fix) | Worked, but needed a one-second timeout for hosts that present as a sheet and never resize. Replaced by the keyed transaction. |
| The keyed transaction on the NavigationStack root, after `.toolbar` | The content column took its final width as the inspector appeared, unanimated. It has to sit on the content. |
| The strip marking the resize in `onChange` of the inspector state | Opening snapped again: the content column took its width at once. A state write in that update seems to bring the resize forward. The strip now compares the state when its width changes. |
| Re-centring every resize one turn later with an animation | Left the strip far from today while days loaded. Only the inspector's resize defers. |
| The same keyed transaction on the Gallery, in place of `inspectorShift` | Opening slid; closing jumped to the new centre and clipped the posters until the inspector left. The Gallery keeps `inspectorShift`. |
| `.defaultScrollAnchor(.center, for: .sizeChanges)` on the strip | The strip kept its leading offset; the day did not stay centred. |
| Re-centring in the resize's own update | The strip ended with today off centre. |

## Known issue

When the inspector opens, the top bar's trailing items (Refresh, library settings) jump
to their final place; when it closes, the inspector covers them until it has slid away.
The grid shows the same on this branch, so this isn't specific to the timeline. The
content column takes its final width immediately and the system bar lays out to it. A
transaction animation around the library toolbar did not reach these items. No fix is
known.

## Validation

- iPad Pro 13-inch simulator (iOS 27.2), a 1191 × 830 window, Claude Code: frame-by-frame
  recordings of opening and closing the inspector from the timeline, before and after.
  After the change the strip resizes with the inspector's edge and today ends centred both
  ways, and the bottom bar moves in step. The bell fades in when the card's notification
  menu turns the reminder on, and out when it turns it off.
- Keyed version: three open and close cycles in a row. Every open and close animated the
  strip's width. Today ended centred except after the first open after launch and one close
  in three; the first version misses the same two cases.
- `make build-mac` passes.
- Not run: a live window resize with the inspector open, iPhone, iPhone Duo, and the
  app's unit tests.

## Refs

- `ad39983d` (bell)
- `MyAnimeList/Sources/Views/Library/AiringTimeline/AiringTimelinePage.swift`
- `MyAnimeList/Sources/Views/Library/AiringTimeline/AiringTimelineList.swift`
- `MyAnimeList/Sources/Views/Library/LibraryView.swift`
