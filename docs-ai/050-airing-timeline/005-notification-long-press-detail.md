# 050.005 — Rich airing notification and long-press episode detail

| Field | Value |
| --- | --- |
| Status | Implemented; long-press rich card and notification-tap detail verified in the simulator |
| Date | 2026-12-02 |
| Scope | Airing reminders and the iPhone rich notification content extension |
| Related | [Plan](000-plan.md) · [Detail card and translation](004-detail-card-and-translation.md) |

## Delivered

### Rich expanded notification

- Airing notifications use the category `AniShelf.AiringEpisode` and the custom
  Notification Content Extension **AiringNotificationContent**.
- Long-pressing the notification expands an in-place episode card. It is not a popover
  with a single action.
- The expanded card contains:
  - a landscape episode still from TMDb;
  - episode title;
  - series title;
  - `SxxExx · 本地播出时间` (for example `S01E09 · 晚上10:00`);
  - a readable episode synopsis.
- On iPhone the still is a full-width 16:9 banner. On iPad the card uses a
  side-by-side layout: a 240-point 16:9 still on the leading edge and the episode
  title/metadata/synopsis beside it, avoiding a stretched or left-aligned banner on the
  wide notification surface.
- The category has no action buttons, so long-press reveals only the rich card rather
  than the previous “View Episode Details” menu.
- Tapping the notification opens the app directly on the native episode detail sheet,
  not the library entry.

### Notification copy

- The collapsed notification title is the series.
- The subtitle combines the unambiguous season/episode code and localized broadcast
  time: `S01E09 · 晚上10:00`.
- The body describes the timing relative to the reminder setting:
  - before airtime: **新剧集即将在 N 分钟后播出**
  - at airtime: **新剧集正在播出**
  - after airtime: **新剧集已在 N 分钟前播出**
- The body does **not** include the synopsis by default, avoiding spoilers and
  untranslated text. The switch
  **Settings › Airing & Reminders › Show Episode Synopsis in Notifications** can append
  it to the collapsed body. It is off by default.
- The expanded card always shows the synopsis after an explicit long-press; it is not
  controlled by the spoiler switch because the user intentionally opened it.

### Data and routing

- Reminder scheduling now fetches episode title, overview, still path, and language
  through TMDb and places a truncated synopsis in the notification payload. The full
  synopsis remains in the app.
- The rich card reads those payload fields. It falls back to title/subtitle-only if the
  provider data is unavailable.
- The payload is parsed into `AiringEpisodeNotificationRoute`: entry identity, season,
  episode, air time, and optional card content.
- Tapping the notification hands that route to
  `AiringReminderCoordinator.pendingEpisodeDetailRoute`; `LibraryView` claims it and
  presents the native episode detail sheet, including translation state.
- The Notification Content Extension is embedded only in the iOS app; the Mac target
  continues to avoid embedding it and falls back to the library entry route.

### Simulating a notification

- Debug builds still have **Send Test Notification** in the episode detail toolbar.
- It schedules a local notification with the same category and rich payload. The Debug
  environment variable `ANISHELF_AIRING_NOTIFICATION_DELAY` can override the five-second
  delay for automated checks.
- Long-press the banner/notification to see the rich card; tap it to open the episode
  detail page.

## Files

- `AiringNotificationContent/` — Notification Content Extension target,
  `NotificationViewController.swift`, rich card SwiftUI view, extension Info.plist.
- `MyAnimeList/Sources/App/AiringEpisodeNotification.swift` — category, payload/route
  parsing, test scheduler.
- `MyAnimeList/Sources/Notifications/AiringReminderManager.swift` — rich episode content
  fetch, request payload, coordinator route.
- `MyAnimeList/Sources/App/LibrarySyncNotificationBridge+AiringReminders.swift` —
  notification response handling.
- `MyAnimeList/Sources/App/LibrarySyncNotificationBridge.swift` / `MacLibraryLifecycle.swift`
  — category registration; iOS episode-detail route; Mac fallback.
- `MyAnimeList/Sources/Views/Library/LibraryView.swift` — claims the route, builds the
  episode item, presents the native card.
- Localization catalog — timing, subtitle, and test messages.

## Verification and limits

- Simulator: a real long-press (`t 201 110 2.5`) expands the custom rich card with the
  episode title, series, `S01E09 · 晚上10:00`, and synopsis
  (screenshot `final-rich-notification.png`).
- Tapping the rich notification opened the fixture entry's native episode detail sheet;
  routing from notification response to `LibraryView` works.
- `AiringReminderManagerTests` includes a test asserting the scheduled reminder request
  carries episode title, overview, still path, and language.
- The iPad rich notification was long-pressed and rendered with the wide side-by-side card
  and a real TMDb still (screenshot `final-ipad-rich-notification.png`).
- Real reminders scheduled before this change may need a refresh to receive the rich
  payload and new category.
