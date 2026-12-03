# 046 — Library airing timeline: Plan

| Field | Value |
| --- | --- |
| Status | In progress — iPhone/iPad implemented; Mac pending |
| Anchor date | 2026-12-02 |
| Origin | Maintainer asked for a “recently airing” timeline that aggregates the library's upcoming episodes, reuses the existing opt-in reminder state, and answers how AniShelf's reminder times are sourced. A follow-up moved the Mac entry from the top-right into a dedicated sidebar tab after 资料库, and added optional 3/7-day history above today. |
| Related | [006 — Broadcast and reminders](../006-broadcast-and-reminders/000-plan.md) · [020 — Native macOS](../020-native-macos/000-plan.md) · [031 — iPhone Duo adaptation](../031-iphone-duo-adaptation/000-plan.md) · [iPhone implementation](003-ios-native-sheet-and-settings.md) · [Detail card and translation](004-detail-card-and-translation.md) · [Rich notification and long-press detail](005-notification-long-press-detail.md) · [Watched action and 16:9 stills](006-watch-progress-and-still-ratio.md) · [Prototype](preview/README.md) |

> **Implementation update (2026-12-02).** The iPhone/iPad slice is implemented.
> The original anchored overlay was replaced with a native large sheet, and the history
> preference moved to **Settings › Airing & Reminders**. The sheet header now carries the
> restored **最近播出** title and a horizontally scrolling frosted calendar; the
> date-range text and history chips were removed, and the calendar aligns with the day
> cards. See the implementation record for the current blur and detail-sheet
> presentation. Episode details open in a native medium sheet, including read-only
> history details. Same-day episodes share one continuous rail. See
> [003 — iPhone implementation](003-ios-native-sheet-and-settings.md) for the delivered
> scope, verification, and remaining live-data checks. The sections below preserve the
> original design prototype where they differ.

## Background

The library answers “what do I have?”, not “what is airing next?”. Airing information
lives inside an entry's detail view, and reminders are opt-in per entry. That makes it
hard to see whether anything in the library airs in the next few days, or which entries
already have reminders enabled.

The existing broadcast pipeline already resolves this data. TMDb supplies identity,
eligibility, and date-level airing evidence; TVMaze supplies a concrete `airstamp` when
the series can be mapped. The new surface should expose that prepared information rather
than add another source of truth.

## Goals

- Add a vertically scrolling schedule for the next several days, opened from the
  top-right on iPhone/iPad and from a dedicated sidebar tab on Mac.
- Group episodes by the device's local calendar day; use relative labels for today and
  tomorrow.
- Use TVMaze's exact time when available; show a TMDb date as “expected” when no exact
  time exists; omit entries with neither.
- Show the next upcoming episode in a TMDb-inspired card with still, localized title,
  overview, air date, and season/episode.
- Fall back from the user's anime-info language to the original-language title and
  overview; if no usable episode content exists, show only the air time.
- Mark only entries for which the user has already enabled a reminder. Opening the
  timeline must never subscribe a show or request notification permission.
- On Mac, place **最近播出** immediately after **资料库** in the sidebar; selecting it
  replaces the library main page rather than presenting a popover.
- Offer an opt-in history mode (前 3 天 or 前 7 天) above today, controlled from timeline
  settings; the list still opens at today so history is reached by scrolling up.
- Adapt the presentation across iPhone, iPad, and Mac.

### Non-goals

- Implementing the feature in Swift in this slice. This record and the HTML prototype
  define the intended design; the production code is still to be written.
- Changing reminder resolution, notification scheduling, or subscription sync.
- A full season browser, a global airing catalog, recommendations, widgets, or a web
  version.
- Auto-enabling reminders for everything in the timeline.

## Design / approach

### Entry point and panel

- **iPhone / iPad**: the library toolbar gets a calendar/clock button next to the
  filter control. Its badge counts today's episodes, not reminders. The panel anchors
  below that button:
  - **iPhone**: a custom near-full-width overlay with a scrim. iOS popovers are not a
    general iPhone affordance, so the prototype uses an anchored overlay while keeping
    the status bar legible.
  - **iPad**: a 430 pt anchored popover without a scrim; the library remains visible.
- **Mac**: no top-right control and no popover. The sidebar gets **最近播出**
  immediately after **资料库**. Selecting it swaps the library main page for a
  dedicated timeline page; selecting **资料库** returns. The timeline page uses a
  two-column layout: the scrollable day list on the left and a larger next-episode
  detail card on the right.
- The panel/page header shows the date range, number of works, a history chip when
  history is enabled, a settings gear, and a manage-reminders button with the current
  subscription count.
- A seven-day strip jumps to a day. The list groups by day and scrolls vertically. Today
  and tomorrow use relative labels; the date and episode count remain visible.
- **History (optional)**: timeline settings expose a “显示历史播出” switch and a
  “前 3 天 / 前 7 天” range. When enabled, historical days are inserted above today and
  the list still opens at today; scrolling up reveals them. A header chip shows
  “前 N 天历史” and changes to “回到今天” while in history. History rows show 已播出
  and never offer a reminder.
- The first upcoming episode is expanded by default on iPhone/iPad; on Mac the selected
  row's content is shown in the right-hand detail column.

### Rows and the next-episode card

- A row shows time, live state where applicable, poster, series title, episode number,
  and the bell only when a subscription exists. A chevron appears only when episode
  content is available.
- TMDb-only dates show “待定” with a dashed dot and an “expected” label; they do not
  pretend to have a time.
- Rows with no usable TMDb episode content show only the TVMaze time and a short
  explanation on tap.
- The card follows TMDb's “next episode” presentation: landscape still, episode name,
  air date/time, season/episode, overview, and source chips.
- The card footer carries the reminder toggle and timing. Enabling uses the existing
  reminder flow; a denied notification permission is surfaced there, not silently
  swallowed. Historical rows have no reminder action.
- The bell is a subscription indicator, not an “add to schedule” control. The schedule
  is complete before any bell is turned on.

### Data and precedence

1. **Gate with TMDb.** Reuse `TMDbBroadcastEligibilityChecker` in
   `MyAnimeList/Sources/Network/TMDbBroadcastEligibility.swift`. Movies are ineligible;
   series must be returning/planned/in production and have a future next episode, a
   future series/season premiere, or a recent episode within the 18-day grace period.
   The check also returns `tvdb_id` and `imdb_id`.
2. **Resolve TVMaze.** Reuse `TVMazeResolver` in
   `MyAnimeList/Sources/Network/TVMazeResolver.swift` and `TVMazeClient.show(id:)` in
   `MyAnimeList/Sources/Network/TVMazeClient.swift` (`embed=nextepisode`). Precedence is
   confirmed mapping, TVDB lookup, IMDb lookup, then a title search that only persists
   after explicit confirmation.
3. **Display the precise instant.** `EntryDetailBroadcastModel` already prefers
   TVMaze's concrete `airstamp` and compares its provider-local date with TMDb's date.
   Agreement, non-comparability, and disagreement are distinct states.
4. **Date-only fallback.** When TVMaze has no usable next airing but TMDb has a future
   date, display “expected” with the date and no concrete time. The existing policy
   (`docs-ai/006-broadcast-and-reminders/broadcast-availability-policy.md`) does not
   allow reminders in this state.
5. **Episode content.** TMDb provides the still, title, and overview. The existing
   `TMDbSeriesBroadcastResponse` decodes only the schedule and external IDs, so a
   production version must extend it or request the episode with the chosen language:
   - Request the user's anime-info language first.
   - If title/overview are empty, request the series' original language.
   - If no usable episode record exists, drop the card and keep the air time.
   - Stills are not language-specific; a missing still does not imply the text should
     fall back. Show the fields that exist, and the time-only state only when there is
     no usable content at all.
6. **Aggregation.** The current `EntryDetailBroadcastModel` resolves one entry at a
   time for a detail session/subscription. A schedule needs a new coordinator that
   resolves eligible library entries with bounded concurrency, caches by TMDb series ID,
   and throttles TVMaze (the public limit is at least 20 calls per 10 seconds per IP).
   Do not persist provider schedules; keep confirmed identity mappings only.

### Reminders

- The timeline reads the existing subscription snapshot from
  `MyAnimeList/Sources/Notifications/AiringReminderManager.swift`; the bell is a join
  between a timeline row and a subscription.
- Tapping the bell calls the same enable/disable path as
  `EntryDetailAiringReminderMenu`. Changing the timeline's filter or opening the panel
  has no notification side effect.
- Existing behavior stays: device-local intent, one non-repeating notification for the
  verified next occurrence, user-selected timing, and best-effort refresh.
- If TVMaze has no exact time, the row cannot be opted in; the UI should explain that
  the time is still only a TMDb date.
- History is deliberately limited to 3 or 7 days and is off unless the user enables it.
  It adds read-only rows; it does not backfill reminder history or mark anything watched.

### Platform behavior

| Platform | Presentation | Notes |
| --- | --- | --- |
| iPhone | Top-right overlay, 360 pt, scrim, close button | Keep status bar clear; rows stay single-column; card remains compact. |
| iPad | Anchored popover, 430 pt, no scrim | Library remains usable around it; same content, more breathing room. |
| Mac | Dedicated sidebar tab after 资料库; main page replacement | Two columns: scrolling list + large next-episode detail; no top-right control or popover. Settings/history live in the page header. |

Every row needs an accessibility label that includes series, episode, time, and reminder
state. The bell must not be the only way to know a show is subscribed; the card's
toggle and footer explain it. The panel and card transitions should respect Reduce
Motion.

## Alternatives & decisions

| Choice | Reason and alternative |
| --- | --- |
| Top-right anchored panel on iPhone/iPad | Keeps library context and makes the entry discoverable. A bottom sheet (the earlier 046 experiment) hid the library and felt like a separate screen. |
| Mac sidebar tab instead of a popover | The maintainer explicitly wanted the timeline to replace the library main page on Mac, with the tab after 资料库. A popover would cover the library and feel like a secondary overlay rather than a peer destination. |
| Opt-in 3/7-day history above today | The maintainer asked for a way to review recent airings; off by default avoids permanent clutter and extra provider work. A fixed history would make the “upcoming” page start in the past. |
| History rows are read-only | Reminders target the verified next airing, not past occurrences. Showing a bell on a past row would imply a notification that cannot exist. |
| New aggregate coordinator | Reusing the per-entry broadcast model would resolve only the open/subscribed entry. A schedule needs a bounded batch pass and a cache. |
| TMDb for content, TVMaze for time | TMDb has the library identity and localized episode content; TVMaze has the concrete instant. Using TMDb dates as notification times would lose the exact time and contradict the current availability policy. |
| Per-show opt-in, not schedule-wide | The maintainer explicitly wants the timeline to catalog, not auto-subscribe. Permission prompts and surprise notifications are both avoided. |
| One next episode per show for a 7-day window | Weekly anime appears at most once in the window; fetching every episode would multiply provider calls for little user value. Full history belongs in the detail view. |
| No persisted schedule snapshots | Provider facts change and a stored schedule would look authoritative when stale. Cache in memory for the session; persist only confirmed mappings. |
| TMDB-only rows marked “expected” | It is useful to see that something is about to air, but the UI must not invent a time. They are visibly different from TVMaze-confirmed rows and cannot be reminded yet. |
| Original-language fallback | TMDb's v3 API does not guarantee field-level fallback for every missing translation; an explicit second request makes the behavior predictable. |

## Validation and acceptance criteria

### Prototype checks (2026-12-02)

- Opened `preview/airing-timeline.html` in headless Chrome at iPhone, iPad, and Mac
  sizes, in light and dark appearances.
- In-page checks exercised panel open/close, card accordion behavior, bell on/off with
  the row badge and counts, switching to the Japanese fallback card, and week-strip
  selection.
- Follow-up checks exercised Mac sidebar tab switching (library ↔ timeline), row
  selection updating the detail column, opening timeline settings, enabling history,
  switching between 3 and 7 days, and returning to the library tab. The resulting
  states are captured in the preview screenshots.
- Captured the screenshots listed in `preview/README.md`. These are design artifacts,
  not production validation.

### Production acceptance (when implemented)

- iPhone, iPad, and Mac: entry visibility, panel anchoring/dismissal, and Mac tab
  switching with the timeline replacing the library page.
- Light/dark and Dynamic Type; VoiceOver labels for rows, card, bell, and source states.
- Day boundaries in the device time zone, including DST and after-midnight TVMaze
  broadcasts.
- History off/3/7: initial position remains today; scrolling up reveals exactly the
  selected range; the history chip returns to today; no reminder action appears on past
  rows.
- TVMaze 429/failure: the timeline degrades without blocking the library; cached rows
  remain readable; no duplicate requests.
- TMDb localized content, original-language fallback, and time-only state.
- TVMaze-confirmed time, TMDb-expected date, and complete absence of airing evidence.
- Bell state matches subscriptions before and after enabling/disabling; opening or
  scrolling the timeline schedules no notifications and requests no permission.
- Large-library performance: bounded concurrency, cancellation when the panel closes,
  and no unbounded provider fan-out.

## Open questions

- Is seven days the right upcoming horizon, and how often should the schedule refresh
  while the page/panel is open?
- Resolve every library entry, or only “watching”/currently airing categories? This
  affects TVMaze quota and first-open latency.
- Should TMDb-expected rows with no time be included by default, or only after an
  explicit “show expected dates” option?
- Should the row bell be directly tappable, or stay card-only to avoid accidental
  permission prompts? The prototype uses card-only.
- On iPhone, is a custom top-right overlay acceptable, or should the production version
  use a native presentation that cannot literally sit at the top-right?
- Should the history setting stay in the in-context timeline settings popover, or also
  appear in the main AniShelf Settings scene? The prototype puts it next to the
  timeline so the effect is immediately visible.
- Should history default to off (prototype/current plan) or remember the last range per
  device? Is 7 days the maximum, or should it become configurable?
- TMDb stills are language-neutral, so “localized still” is not a real field. Confirm
  that title/overview localization plus the still is the intended fallback unit.

## Amendments

- Updated 2026-12-02: Mac presentation moved from a top-right popover to a dedicated
  sidebar tab after 资料库, with a main-page replacement; optional 3/7-day history added
  above today — see [002-mac-sidebar-tab-and-history.md](002-mac-sidebar-tab-and-history.md).
