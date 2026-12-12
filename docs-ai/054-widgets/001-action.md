# 054 — Widgets: Action Log

## Timeline

| Date | Change | Ref |
| --- | --- | --- |
| 2026-12-07 | Slice 1: App Group snapshot, widget extension, Up Next small/medium/large, widget-gated foreground refresh, tap route ([002](002-up-next.md)) | PR #36, `8094231d` |
| 2026-12-07 | Slice 2: Up Next on the Lock Screen, StandBy, Smart Stack relevance ([003](003-lock-screen.md)) | PR #37, `951feec0` |
| 2026-12-07 | Slice 3: Continue Watching and From Your Shelf, library publishing ([004](004-library-widgets.md)) | PR #38, `6e345879` |
| 2026-12-07 | Slice 4: shelf rotation and sync publishing follow-ups, iOS 27 "+1", Open Timeline control ([005](005-interactions.md)) | PR #39, `08a2724b` |
| 2026-12-07 | Slice 5: design review and refinement, slice 4's carry-overs ([006](006-design.md)) | PR #40 |
| 2026-12-07 | "+1" removed; cancelled-sync failure record fixed ([007](007-remove-plus-one.md)) | — |

Each slice was implemented by a Codex executor and reviewed by fresh Codex reviewers
(three rounds for slice 1, four, the cap, for the others), in one overnight run that
Claude Code orchestrated.

## Outcome & current state (as of 2026-12-07)

- iOS widget extension `AniShelfWidgets/` (`com.samuelhe.MyAnimeList.Widgets`): Up Next
  (`UpNextWidget.swift`, `UpNextWidgetView.swift`), Continue Watching and From Your Shelf
  (`LibraryWidgets.swift`, `LibraryWidgetViews.swift`), shared layout pieces and gallery
  samples (`WidgetComponents.swift`, `WidgetSamples.swift`), its own string catalog.
- App side, `MyAnimeList/Sources/Widgets/`: snapshot model and files
  (`WidgetSnapshot.swift`, `LibraryWidgetSnapshot.swift`), image budget and sweep
  (`WidgetSnapshotWriter.swift`), publishers (`WidgetPublisher.swift`,
  `UpNextWidgetPublisher.swift`, `LibraryWidgetPublisher.swift`), shelf configuration
  (`FromYourShelfConfiguration.swift`), routing (`WidgetURLReceiver.swift`), and the
  Open Timeline control's intent (`WidgetInteractionIntents.swift`).
- Data reaches the widgets only through versioned JSON and downsampled images in the App
  Group `group.com.samuelhe.MyAnimeList`; the SwiftData store stays in the app container.

## Deviations from plan

- Slice 4 also took slice 3's follow-ups that affect ordinary use; slice 5 (design review)
  was added by Samuel during the run.
- Up Next large originally fit whole day groups. [009](009-week-and-picks.md) moves
  the dates into the rows so the last visible day can be partial.
- [010](010-full-shelf.md) replaces the original daily shelf pages with full exports.
  Three Picks now has a separate gallery entry and shares the shelf snapshot.
- [011](011-artwork-framing.md) adds group bounds and attention to exported artwork.
  Each widget chooses its crop after measuring the frame.
- [012](012-attention-windows.md) keeps group protection and scores the visible
  attention in each candidate crop, with a preference for space above captions.
- [013](013-counts-and-cache.md) resolves both circular count follow-ups from
  [003](003-lock-screen.md) and keeps shelf export from filling the app's memory cache.
- [014](014-first-install.md) retains metadata for first installation and moves library
  reads to a separate actor. Widget-driven requests and artwork remain installation-gated.

## Device validation

On 2026-12-12 Samuel confirmed that the whole-card dissolve in `3acb549a` works
when the shelf rotates on a physical iPhone. The iOS 27.2 simulator showed the
new entry without animating the transition.

## Open questions

- The signed `make build` and Xcode Cloud fail until the provisioning profiles include
  the App Group for `com.samuelhe.MyAnimeList` and `com.samuelhe.MyAnimeList.Widgets`.
- Remaining coverage includes iPad layouts and multi-window routing, live CloudKit
  delivery, StandBy night mode, Smart Stack promotion and privacy redaction.
  The Mac app was built only. iOS 26 was reviewed in code only.
- `accentedDesaturated` images still need Samuel's on-device judgment ([006](006-design.md)).
- Deferred review findings are listed in each slice record's Follow-ups.
