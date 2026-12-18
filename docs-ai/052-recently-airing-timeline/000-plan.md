# 052 — Recently Airing timeline: Plan

| Field | Value |
| --- | --- |
| Status | Implemented; amended by 002 and 003; iPad runtime unverified |
| Anchor date | 2026-12-05 |
| Origin | Samuel, after reviewing the timeline part of external PR #33 (`davidch81-tech`, `feat/airing-timeline`); design accepted through an HTML plan review on 2026-12-05 |
| Related | [006-broadcast-and-reminders](../006-broadcast-and-reminders/000-plan.md), [broadcast availability policy](../006-broadcast-and-reminders/broadcast-availability-policy.md), [051-rich-airing-notification](../051-rich-airing-notification/000-plan.md) |

## Background

The library answers "what do I have", not "what airs next". Airtimes live inside each
entry's detail, and reminders are opt-in per entry.

PR #33 added a "Recently Airing" sheet. Samuel accepted its UI direction but not its
data layer:

- it scanned library entries one by one, serially, and capped the scan at the first 16
  non-movie entries (`.prefix(16)`), so larger libraries silently missed shows;
- it had no cache and refetched everything on every open (3–4 requests per entry);
- it bundled AI translation, "Mark as Watched" with confirmation dialogs, an
  entry-detail episode sheet, and a custom iPhone landscape pane.

A data probe on 2026-12-05 (window 11-28 to 12-11, AniList as the reference list of
105 airing Japanese shows) compared the two providers as a global source:

| | TMDb `/discover/tv` | TVMaze `/schedule` |
| --- | --- | --- |
| Coverage of the reference list | 93% | 64% |
| Calls for the window | 6 (Japanese) / 12 (any language, 227 shows) | 2 per day |
| Library key | TMDb series ID | needs a TVDB/IMDb → TMDb mapping |

Every show TVMaze matched, TMDb matched too. TVMaze gaps were real data gaps (for
example, Detective Conan's TVMaze episodes stop at 11-21). Discover's `air_date`
filter had no false positives in the sample. Among 135 episodes on both providers,
dates agreed for 89%; disagreements were systematic per show, not random. 6 of 39
after-midnight episodes were filed by TMDb under the previous (broadcast) day.
TVMaze and TMDb episode numbers disagreed for 26 of 135 episodes (TMDb uses absolute
numbering in season 1 for long-running shows).

## Goals

- iPhone and iPad: a toolbar button opens a native sheet (a library view style since
  [005](005-ios-view-style.md)) with a week strip and a day-grouped list of upcoming episodes for the user's watching and plan-to-watch
  shows.
- Mac: a "Recently Airing" sidebar scope replaces the library with a timeline page.
- Each row shows TVMaze's exact time under the same rules reminders use today, a
  TMDb date as "expected", or a flagged time.
- A tap on a row opens an episode card that answers "when, which episode, and am I
  behind", with a reminder switch and, for aired episodes, a watched action.
- Optional history: the last 3 or 7 days above today.

### Non-goals

- No change to reminder scheduling or to the rich notification card (051).
- No AI translation, no entry-detail episode sheet (PR #33 record 007), no widget,
  no disk cache.
- No cross-referencing of TVMaze and TMDb episode numbers (Samuel ruled this out in
  051).

## Design / approach

### Data flow

> Superseded by [002](002-entry-driven-data.md): no discover; per-entry requests.

1. **Global list.** `InfoFetcher` (proposed `InfoFetcher+Timeline.swift`) calls TMDb
   discover through the TMDb Swift package: genre 16, any original language,
   `airDateMin`/`airDateMax` = the window. All pages; approximately 12.
2. **Intersection.** Library entries with `watchStatus` watching or planToWatch, not
   movies, keyed by `parentSeriesID ?? tmdbID`. If several season entries share a
   series, the entry that holds the airing season wins, else the newest season.
3. **Per matched show, bounded concurrency (4):**
   - `TMDbBroadcastEligibilityChecker.checkWithDetails` for the next episode and
     external IDs. Extend its decoded `next_episode_to_air` with episode number,
     name, overview, and still path, so the card text comes from the same TMDb
     record as the date. No TVMaze number ever goes to TMDb.
   - `TVMazeResolver.resolve` (saved mapping, then TVDB, then IMDb).
   - `BroadcastAvailability(resolvedShow:tmdbEvidence:)` decides the row kind.
4. **History (only when enabled).** TMDb season episodes for the TMDb season of the
   next/last episode, dates only. PR #33's `airingTimelineEpisodes` is the model for
   this request.

Reuse rule from Samuel: the timeline does whatever reminders do. Where an existing
type cannot be reused as is, change its interface or extract a shared piece; do not
fork the logic.

### Row kinds

| Availability | Row |
| --- | --- |
| `.tvMazeNextAiring`, `.agrees` / `.notComparable` | TVMaze local time, no tag; reminder allowed |
| `.tvMazeNextAiring`, `.disagrees` | TVMaze time with a "time unverified" tag; reminder allowed (same as entry detail) |
| `.tmdbExpected`, or TVMaze unresolved | TMDb date, "expected" tag, dashed dot; no reminder |
| history | "aired" with the TMDb date; no reminder |

Rows without an exact time sort to the end of their day. Days with no episode are not
in the list; the week strip still draws them, dimmed.

### Shared fix: broadcast-day match

`BroadcastAvailability` compares the TVMaze provider-local date to TMDb's date for
exact equality. The policy already says an after-midnight airing is not a
disagreement. Treat `tvMazeDate == tmdbDate + 1 day` with a provider-local hour
before 05:00 as `.agrees`. This changes entry detail too; it gets its own commit and
a test in `EntryDetailBroadcastModelTests`.

### User confirmation

A show without a saved or ID-based TVMaze match shows its TMDb date. The refresh never
prompts. The "expected" card offers "Find exact time", which opens the existing
`EntryDetailBroadcastValidationSheet`; a confirmed match lands in
`TVMazeConfirmedMappingStore`, so reminders, entry detail and the timeline all use it.
Flagged times have no "accept" action, matching entry detail today.

### Cache

> Superseded by [002](002-entry-driven-data.md): a per-show disk cache.

`AiringTimelineStore` (proposed, `@MainActor @Observable`, one shared instance) holds
the result in memory: `refreshIfStale(maxAge: 1 hour)` on open; explicit refresh by
pull-to-refresh (iOS), Cmd-R (Mac), and a history setting change. One refresh at a
time; a second request joins it. A day change (`significantTimeChange`) moves the
window. Existing caches stay in charge of their data: the eligibility checker's
details cache and `TVMazeConfirmedMappingStore`. Nothing is written to disk.

### iOS and iPadOS UI

> The button and the sheet were replaced by the Timeline view style; see
> [005-ios-view-style.md](005-ios-view-style.md).

- Toolbar button `calendar.badge.clock` in `LibraryToolbar`; no badge, so the app never
  scans at launch.
- Native large sheet: title "最近播出" / "Recently Airing", Today and Done actions, the
  week strip, then day sections with one rail per day (PR #33 layout).
- The week strip is an index, not a filter: a tap scrolls the list to that day (or the
  next day that has episodes); scrolling moves the highlight. Gray past days offer
  "Show Previous 3 / 7 Days", which turns history on.
- Episode card, as a native sheet on every size (medium/large detents; the wide card
  on regular width). Content, top to bottom:
  - poster, series title, and a progress line ("watched through 8 · 1 behind") — a tap
    opens entry detail;
  - relative time first ("Tonight 23:00"), then "in 5 hours · Tue, Dec 9";
  - "Episode 10 · <title>" (labels revised in [016](016-episode-labels.md));
  - synopsis clamped to two lines, a tap expands;
  - reminder switch (existing enable path); for aired episodes, the watched action.
- Only problems get extra text: a flagged card adds "time may be wrong · TMDb lists
  Dec 4"; an expected card shows the date and "Find exact time"; a history card shows
  "aired 3 days ago". No source badge, no language chip, no "next episode" kicker.
- Settings → Airing & Reminders → Airing Timeline: Show History (default off) and
  History Range (3 / 7 days); device-local.

### Watched action

The card numbers come from TMDb, and library progress is TMDb-numbered, so no
TVMaze numbering is involved. Rules:

- Shown for aired episodes only (history rows, and today's after airtime).
- Writes through `AnimeEntry.updateEpisodeProgress` and then asks
  `episodeProgressCompletionPrompt`, the same path as the entry-detail progress
  control (`EntryDetailTrackingComponents.swift`). Extract that path into a shared
  helper rather than copying it.
- Progress moves to `max(current, episode)`. If progress already covers the episode,
  the action shows "Watched"; a tap moves progress back to `episode − 1` only when
  progress equals the episode.
- Hidden when the write would be wrong: a season entry whose season differs from the
  episode's TMDb season (`updateEpisodeProgress` writes to the entry's own season and
  would silently record the wrong one), or a known episode limit below the episode
  number (the clamp would record a lower episode).
- Hidden, together with the progress line, when `episodeProgressTrackingEnabled` is
  off. The timeline does not turn that setting on.
- No confirmation dialog; the action is undoable in place.

### Mac

- `MacLibraryScope` gains `airingTimeline`; the sidebar row sits under All Anime in
  the same section.
- `MacLibraryView` swaps `libraryBrowserStack` for `MacAiringTimelinePage` on that
  scope; the library inspector does not show.
- The page: the shared timeline list on the left, a fixed detail column (approximately
  320 pt) on the right with the same card content; the first upcoming row is selected
  by default. Cmd-R refreshes; Today scrolls to today. History settings stay in the
  Settings scene.

### Attribution

Commits that port PR #33's UI carry `Co-authored-by: davidch81-tech
<davidch81-tech@users.noreply.github.com>`. PR #33 stays open; Samuel closes it with a
link to this work.

## Alternatives & decisions

| Choice | Reason and alternative |
| --- | --- |
| Global list from TMDb discover | 93% vs 64% coverage, native TMDb IDs, ~12 calls. TVMaze schedule added no show TMDb lacked. Per-entry scanning (PR #33) scales with library size and needed a cap. |
| Any original language | Samuel's choice; 227 shows in 12 pages is acceptable and keeps donghua and other non-Japanese entries. Japanese-only was 100 shows in 5 pages. |
| Only watching and plan-to-watch | Samuel's choice; watched and dropped shows are not worth a row. |
| Next episode only for upcoming rows | Reuses the reminder's per-show check unchanged. A show with two episodes in a week shows the first. Per-episode pairing was rejected (051: no episode cross-referencing). |
| Card text from TMDb `next_episode_to_air` | Same record as the date, so no TVMaze → TMDb number mapping. PR #33 fetched the season by TVMaze's season number and could show the wrong episode. |
| Show TMDb-only rows as "expected" | Without them about a third of matched shows disappear (TVMaze gaps). |
| Flagged rows keep the TVMaze time | Same as entry detail and reminders today. |
| Broadcast-day match fix in shared code | Policy already says after-midnight is not a disagreement; the code compared dates exactly. |
| In-memory cache, 1 hour | Provider schedules change; a stored schedule looks authoritative when stale (006/PR #33 plan). Existing caches cover per-show details and mappings. |
| No toolbar badge | A badge needs a scan at launch. |
| Native sheet everywhere | PR #33's iPhone landscape pane is custom layout to maintain for little gain. |
| Watched action included, guarded | Samuel wants it; TMDb numbering on both sides makes it safe except for the season-entry and clamp cases, which hide the action. |
| Mac fixed detail column | A peer page with its own selection; the library inspector belongs to library selection. |

## Validation and acceptance criteria

- Unit tests (smallest set): the broadcast-day match in `EntryDetailBroadcastModelTests`;
  intersection by series ID and status filter; row-kind mapping from
  `BroadcastAvailability`; watched-action guards (season mismatch, clamp).
- `make build` and `make build-mac`.
- Simulator, on an already booted simulator only: `make run-sim` with the simulator's
  library and a TMDb key; check the sheet, strip-to-list scroll and highlight, history
  on/off, the four row kinds where data allows, card content, reminder switch, watched
  action and undo, and "Find exact time".
- Mac: build only unless Samuel asks for a launch (`make run-mac-lab`).
- No provider call happens until the sheet or Mac page opens; opening never schedules
  a notification or asks for permission.
- `Localizable.xcstrings` has `ja` and `zh-Hans` for every new string.

## Amendments

- Updated 2026-12-05: the data layer starts from gated library entries, keeps a 90-day disk cache, pairs TVMaze times by broadcast day, and scrolls over the whole known range; the history setting is gone. The Data flow, Cache, history and range text above is superseded — see [002-entry-driven-data.md](002-entry-driven-data.md)
- Updated 2026-12-05: Today moved over the list, the episode card was reorganized, and the Mac page widened — see [003-ui-review.md](003-ui-review.md)
- Updated 2026-12-06: on the Mac, the episode card moved into the library's inspector column, the library stays mounted under the timeline, and the page takes the window title. The Mac section's "fixed detail column" is superseded — see [004-mac-inspector-page.md](004-mac-inspector-page.md)
- Updated 2026-12-06: on iOS the timeline is a library view style named Timeline, not a sheet; the Goals bullet and the iOS section's button and sheet are superseded — see [005-ios-view-style.md](005-ios-view-style.md)
- Updated 2026-12-06: on iOS the episode card is an item of the library's detail host, sharing entry detail's sheet, inspector and migration, and the card's Open pushes entry detail onto the card — see [006-episode-in-detail-host.md](006-episode-in-detail-host.md)
- Updated 2026-12-06: on iPad the timeline page animates the inspector's late resize and the strip re-centres with it, the row's reminder bell animates, and the top bar's snapping trailing items are recorded as a known issue — see [007-ipad-inspector-motion.md](007-ipad-inspector-motion.md)
- Updated 2026-12-06: the iOS library and Timeline titles share one persistent principal item — see [008-ios-title-transitions.md](008-ios-title-transitions.md)
- Updated 2026-12-06: Timeline returns to the leading toolbar position; library titles continue to share a principal container — see [009-leading-timeline-title.md](009-leading-timeline-title.md)
- Updated 2026-12-08 to document the release reload fixes and investigation in [010](010-release-reload.md).
- Updated 2026-12-08 to record the shared TVMaze retry policy in [011](011-tvmaze-gateway-retry.md).
- Updated 2026-12-08 to record the Timeline banner fade and progress handoff in [012](012-reload-feedback.md).
- Updated 2026-12-08 to keep pull-initiated progress in the native control until completion. See [013](013-native-pull-refresh.md).
- Updated 2026-12-08 to record the toolbar refresh animation and the three-flow review. See [014](014-toolbar-refresh-animation.md).
- Updated 2026-12-11: the Broadcast Airtimes setting now turns the timeline and the Up Next widget off — see [015-broadcast-airtimes-switch.md](015-broadcast-airtimes-switch.md)
- Updated 2026-12-18: episode labels now carry the season where it matters, so the "Episode 10, not S02E10" bullet no longer holds — see [016-episode-labels.md](016-episode-labels.md)
