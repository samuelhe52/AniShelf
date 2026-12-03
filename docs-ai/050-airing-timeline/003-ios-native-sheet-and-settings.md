# 050.003 — iPhone airing timeline implementation

| Field | Value |
| --- | --- |
| Status | iPhone/iPad implemented; live-data verification and Mac remain |
| Date | 2026-12-02 |
| Scope | Native SwiftUI timeline surfaced from the library toolbar |
| Related | [Plan](000-plan.md) · [Mac amendment](002-mac-sidebar-tab-and-history.md) · [Detail card and translation](004-detail-card-and-translation.md) |

## Delivered

### Entry and presentation

- The library toolbar has a calendar/clock button (`calendar.badge.clock`) that opens
  **最近播出** as a native large sheet.
- The timeline is no longer a floating top-right overlay. It uses the same modal
  semantics as an entry detail and can be dismissed by dragging the sheet grabber.
- The sheet uses a custom **最近播出** header instead of a navigation bar, so there is
  no white navigation strip above the calendar; the header sits on the gradient blur.
- The sheet uses one vertical `ScrollView` + `LazyVStack` for the schedule. The
  **最近播出** title and the existing horizontal week calendar live together in
  `safeAreaBar(edge: .top, spacing: 0)`, so the bar computes its height and insets the
  list automatically.
- `scrollEdgeEffectStyle(.soft, for: .top)` is the only top transition;
  `scrollEdgeEffectHidden(true, for: .bottom)` turns off the bottom effect. There is no
  custom blur view, material bar, gradient mask, fixed header, separator, or shadow.
  Content scrolls under the bar and the system soft effect blurs/fades it; the title,
  calendar, and their controls stay above the effect and remain crisp.
- The bar and the schedule use the same 16 pt side insets. The calendar style is
  unchanged from the previous iteration. Initial position still lands on today.
- The previous date-range line, work count, `前 N 天历史` / `回到今天` chips, settings
  gear, footer legend, bottom blur, custom gaussian blur band, and custom fixed header
  were removed. The title lives in the system `safeAreaBar`/scroll-edge transition.

### Schedule and detail

- The sheet header has a trailing **Done** button in the same glass capsule style as the
  detail sheet's toolbar button; it dismisses the timeline.
- On iPad the week strip is constrained to a compact centered width instead of stretching
  the day cells across the full page sheet. iPhone keeps its existing full-width strip.
- The strip always includes at least three days before today, so it stays filled even when
  history is off. Those past days are grayed out; tapping one presents a confirmation with
  **Show Previous 3 Days**, **Show Previous 7 Days**, and **Cancel**. Choosing a range turns
  history on and opens the tapped day.
- On iPhone landscape the episode detail slides in from the trailing side as a full-height
  right-half pane, leaving the timeline visible; portrait still uses the native sheet.
- The list is grouped by local day with a prominent weekday, date, and episode count.
  Relative headings (今天/明天/后天) carry the weekday in the date line; weekday
  headings (星期五/星期日/...) show only month/day, so the weekday never repeats.
- Episodes on the same day share one continuous vertical rail with a dot per episode.
- Day groups and the episode-detail card use the app's liquid-glass panel treatment
  (`.popupGlassPanel`), matching the detail-page cards.
- Tapping any row — including a history row — presents the episode detail as a native
  medium/large sheet. There is no inline expansion, so the rail stays intact and the
  card no longer visibly passes through rows.
- History rows are read-only: they show **已播出**, open the same detail sheet, and never
  offer a reminder action.
- The next-episode card keeps the still (poster fallback in fixture mode), title,
  overview, date/time, season/episode, source chip, and reminder toggle. History cards
  use **已播出剧集** instead of **下一集**.

### Settings

- The timeline's history preference now lives at
  **Settings › Airing & Reminders › Airing Timeline** (播出与提醒 › 播出时间表).
- **Show History** turns history on/off; when on, **History Range** offers 3 or 7 days.
- The timeline still opens at today and history stays above today. The setting is
  device-local (`AiringTimelineHistoryDays`) and is not cloud-synced.
- The in-sheet gear and its settings sheet were removed.

### Data and implementation

- Added `InfoFetcher+Timeline.swift` to fetch a TMDb season's episodes with the user's
  anime-info language.
- `AiringTimelineModel` resolves eligible library entries in the fixture or live path,
  merges TVMaze exact airings and TMDb expected dates, fetches localized episode content
  with an original-language fallback, and collects opt-in history.
- `TMDbNextEpisodeSchedule` now carries `episodeNumber` so the detail card can resolve
  the correct episode.
- `AiringTimelineModels.swift` provides the item/day grouping and the fixture demo
  timeline.
- Added localization keys for the timeline, history settings, and native detail sheet
  in English, Japanese, and Simplified Chinese.

### Verification

- iPhone 18 Pro simulator (iOS 27.3, UDID `C587364A-9187-4560-8AB8-15B682351308`):
  builds, installs, and launches with `-library-fixture 40`.
- Manually checked: toolbar entry, native sheet, `safeAreaBar` title/calendar, system
  soft top scroll-edge effect over scrolling content, no visible band/seam, initial
  today position, selected day, continuous same-day rail, glass day cards, native
  episode detail sheet, and history detail sheet.
- `xcodebuild test` for `InfoFetcherMetadataMappingTests` and
  `EntryDetailBroadcastModelTests`: 24 tests passed.
- macOS target compiles with `CODE_SIGNING_ALLOWED=NO`; signing remains a local
  environment issue, not a code failure.
- The Airing Timeline settings section renders in the Xcode preview (zh-Hans).

## Remaining / not verified

- **Live TMDb + TVMaze path is implemented but not exercised in the simulator** because
  no TMDb API key is configured there. Fixture mode is demo data.
- **Bell and notification behavior** cannot be exercised in fixture mode: the fixture
  notification center is deliberately denied. It needs a real library, a real TMDb key,
  and notification permission.
- Live history currently uses TMDb's date-level episode records; TVMaze historical
  exact times are not backfilled.
- The Mac sidebar tab and main-page replacement from
  [002](002-mac-sidebar-tab-and-history.md) are not implemented yet.
- The calendar currently exposes only the timeline's history window and next days; the
  list itself still loads in one batch. Live performance needs a real-library check.
