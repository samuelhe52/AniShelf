# 054.005 — Slice 4: library widget follow-ups, +1 and the Timeline control

## Context

Slice 4 of the [plan](000-plan.md): the slice 3 follow-ups that affect ordinary use, then
the could-haves. Implemented by a Codex executor and reviewed in four rounds, the cap.
Round 4's findings move into slice 5.

## Change

| Choice | Reason |
| --- | --- |
| Shelf pages advance from a persisted per-filter cursor, one page per completed rotation | A page derived from elapsed time alone aliased with intermittent launches (48 matches and a launch every other day showed the same 24 titles forever). |
| A data-only (background) publish keeps the shelf's current page; a rollover waits until the new page's admitted posters are ready, and keeps the old page through transient failures | A rollover without artwork replaced an illustrated page with placeholders. |
| A permanently missing poster (404/410), or failures older than six hours, no longer hold a rollover | One dead image froze rotation. |
| Library and settings changes imported by any sync path (silent push, protected flush) publish, and an older artwork pass can no longer overwrite a newer snapshot; revisions are tracked per kind | Synced edits left widgets stale, and a queued older publish could undo a +1. |
| "+1" on Continue Watching (iOS 27): an `AppIntent` with `allowedExecutionTargets = .main`, written through `updateEpisodeProgress` so sync records it; hidden on iOS 26, with tracking off, or past a known episode limit; stale taps are rejected | The store is not in the App Group; writes must reach the sync recorder. |
| The +1 button's accessibility label names the show and season | VoiceOver users navigate between buttons. |
| Open Timeline in Control Center: an `OpenIntent` routed to the scene the system activates | With several iPad windows, the first window to claim the request was not always the visible one. |

Rejected during review: validating +1 against freshly committed data. It needed every
save notification and every sync export to read through a fresh context, a sync-core
change for a rare case; it was reverted and deferred.

A separate commit fixes a lost wake-up in the sync tests' fake CloudKit database, which
hung the suites intermittently, and gives `make test-app-sim` a 120-second per-test limit.

Key files: `MyAnimeList/Sources/Widgets/WidgetInteractionIntents.swift`,
`MyAnimeList/Sources/Widgets/WidgetPublisher.swift`,
`MyAnimeList/Sources/Widgets/LibraryWidgetPublisher.swift`,
`AniShelfWidgets/LibraryWidgets.swift`, `AniShelfWidgets/LibraryWidgetViews.swift`.

## Validation

- Codex, on the booted iPhone 18 Pro simulator (iOS 27.2): +1 from the Home Screen and
  Lock Screen advanced progress, queued it for sync and survived a relaunch, including a
  tap that launched the app in the background; tracking off hid progress and buttons; the
  control cold-launched into Timeline; From Your Shelf showed a title outside the old
  first 24; the Japanese +1 label named the show and season.
- Claude Code: `UpNextWidgetTests`, `LibraryWidgetTests`, `LibrarySyncCoordinatorTests`
  and `LibrarySyncNotificationBridgeTests` passed together on the simulator.
- Not verified: iOS 26 (code only), iPad multi-window, live CloudKit delivery.

## Follow-ups

Moved into slice 5:

- The protected background sync awaits widget publishing before it commits its change
  token and exports local edits; if the task expires there, both wait for the next sync.
- The Open Timeline control switches the window to Timeline but leaves an open workflow
  sheet (poster picker, sharing) in front of it.
- A shelf rollover whose artwork took past an hour boundary keeps the earlier start hour,
  so rotation starts on the second title.

Deferred:

- A +1 tapped after Refresh All lowered the season's episode total (saved in a background
  context) is validated against the UI's stale total and can save past it.
- A +1 tapped while Continue Watching posters are still downloading can discard them
  until the next foreground publish.
