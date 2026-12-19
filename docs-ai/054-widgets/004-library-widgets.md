# 054.004 — Slice 3: Continue Watching and From Your Shelf

## Context

Slice 3 of the [plan](000-plan.md): the library widgets and library publishing. Implemented
by a Codex executor and reviewed in four rounds, the cap Samuel set. Per his rule, the
findings of the fourth round are recorded as follow-ups; the ones that affect ordinary use
move into slice 4.

## Change

| Choice | Reason |
| --- | --- |
| One publisher foundation for every snapshot kind, sharing the image folder and 5 MB budget | Slice 1's writer was Up Next-only; the kinds now share admission, sweeping and the installed-kind gate. |
| Each kind is gated on installation; an uninstalled kind's snapshot is dropped | Users pay nothing for widgets they don't use, and a removed widget releases its images. |
| Budget rule, computed at each publish: Up Next and Continue Watching first, the rest split equally among installed shelf configurations, each admitting posters in rank order; admission happens before any image is prepared | The first, incremental allocation broke twice in review; a stateless rule replaced it. Rejected posters are no longer decoded on every save. |
| Continue Watching honors Track Episode Progress: off shows titles only | The setting promises to hide progress. |
| The snapshot stores the air days of unwatched episodes; the widget computes "behind" per entry date, with entries at day boundaries | A count frozen at publish time went stale while the app stayed closed. |
| Series-level progress names its season ("Season 3 · EP 4 / 12") | Follows `LibraryEntrySnapshot`; a bare episode count was ambiguous for multi-season series. |
| From Your Shelf: up to 24 picks per installed configuration, a default pool for configurations the app has not seen, a new pick each hour | The widget never needs the whole library. |
| A silent-push sync that saved library changes publishes the library widgets, using posters already on disk, before its callback completes | The plan includes sync saves; no background task was added. |

Key files: `AniShelfWidgets/LibraryWidgets.swift`, `AniShelfWidgets/LibraryWidgetViews.swift`,
`MyAnimeList/Sources/Widgets/WidgetPublisher.swift`,
`MyAnimeList/Sources/Widgets/WidgetSnapshotWriter.swift`,
`MyAnimeList/Sources/Widgets/LibraryWidgetPublisher.swift`,
`MyAnimeList/Sources/Widgets/LibraryWidgetSnapshot.swift`,
`MyAnimeList/Sources/Widgets/FromYourShelfConfiguration.swift`.

## Validation

- Codex, on the booted iPhone 18 Pro simulator: both widgets in every family and in light,
  dark, tinted and clear; category and status filters; hourly rotation (with a shifted
  boundary in a temporary build); empty states; a watch-status edit updating both widgets;
  taps opening the entry; progress tracking on and off; artwork in all three kinds after
  the budget rewrite. Three live snapshots shared 53 images, 3.2 MB.
- Claude Code: `UpNextWidgetTests`, `LibraryWidgetTests` and `AiringTimelineTests` passed
  on the simulator; `make build-mac` passed.
- Not verified: live CloudKit delivery, a nonzero behind count from real library data.

## Follow-ups

Moved into slice 4:

- From Your Shelf ranks matches by a fixed order and keeps the first 24, so a filter with
  more matches cycles through the same 24 titles forever.
- Background sync gaps: an ordinary sync flushed while inactive and a settings-only sync
  (for example, tracking turned off on another device) do not publish; an artwork pass that
  started in the foreground can overwrite a newer snapshot written by a silent push.
- When the budget is tight, the first pass can evict cached shelf posters before their
  replacements download; a failed download then leaves placeholders.

Deferred:

- `InfoFetcher` stores TMDb's date-only episode values as midnight in the fetch-time time
  zone; after a time-zone change the behind count can shift by a day. Fixing it means
  storing the provider's calendar day.
- A newly set shelf filter whose matches are barely in the default pool shows one fixed
  title until the app next opens.
- Design: some Japanese titles truncate early in rows; From Your Shelf large and medium
  leave space unused. Slice 5 reviews the design.
