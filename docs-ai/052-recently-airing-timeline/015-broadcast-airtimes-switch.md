# 052.015 — Broadcast Airtimes turns the timeline off

## Context

The "Broadcast Airtimes" setting (`broadcastScheduleEnabled`, on by default) dates from
2026-08-15, when entry detail was the only feature that looked up broadcast times. Only
`EntryDetailView` read it. The timeline, and later the Up Next widget, were built without
it. With the setting off, entry detail sent no TVMaze requests and offered no reminders.
The timeline still looked up every gated show, and its episode card could still turn
reminders on. The site's privacy policy describes the setting as the switch for TVMaze.

Samuel chose to make the setting cover broadcast times everywhere. The alternative was to
reword the setting and the policy as covering entry detail only.

## Change

| Choice | Reason and alternative |
| --- | --- |
| `AiringTimelineStore.isEnabled` follows the setting through `UserDefaults.didChangeNotification`. Every entry point returns at once while it is off, and nothing is published to the widget | One gate for the page, the widget publisher and widget routes. The setting syncs through iCloud, so it can change while a page is open. Gating each caller was rejected because callers keep being added |
| While the setting is off, the iOS and Mac pages show "Broadcast Airtimes Are Off" with a Turn On button. Refresh, Today and the show count hide, and the open episode card closes | Turning the setting on from the page is one step, without a detour through Settings. The page's open task is keyed on the setting, so turning it back on reopens the timeline |
| Cached records stay in memory and on disk | Turning the setting back on shows the last rows at once. Only requests stop |
| The Up Next widget gets an off state (`UpNextWidgetSnapshot.airtimesOff`): "Airtimes off", "Turn on Broadcast Airtimes in AniShelf." | Without it, the widget would keep showing airings that can no longer update |
| Reminders already turned on keep refreshing | Each was turned on for a show. With the setting off, no surface offers new ones |

## Refs

Committed with this record.

## Validation

- `make build-mac` passed.
- `AiringTimelineTests`, `UpNextWidgetTests` and `LibraryWidgetTests` passed on the iPhone
  18 Pro simulator: 73 tests in 3 suites.
- iPhone simulator, Timeline style: turning the setting off in Settings showed the off state,
  with no refresh button, no Today and no empty toolbar item. Turn On brought the schedule
  back with the same rows.

## Open questions

- The Mac page and the widget's off state were build-checked only, not run.
- A snapshot file written before `airtimesOff` existed no longer decodes, and the widget
  shows "Schedule unavailable" until the app republishes it. The widgets have not shipped.
