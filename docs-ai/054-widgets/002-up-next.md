# 054.002 — Slice 1: foundation and Up Next

## Context

Slice 1 of the [plan](000-plan.md): the App Group snapshot, the iOS widget extension, and
Up Next in small, medium and large. Implemented by a Codex executor, reviewed in three
rounds; the third had no findings that needed a fix.

## Change

As planned, with these choices made during the slice:

| Choice | Reason |
| --- | --- |
| The publisher writes the schedule first, then writes again once new posters are ready | A slow or failed poster download must not hold back fresher episode data. |
| Publishing and the foreground refresh run only while an Up Next widget is installed | Users without the widget pay nothing: no snapshot, no image work, no requests. The check runs on activation and after eligible-library changes. |
| Up Next follows the eligible library while the app is active (debounced) | A watch-status change, or sync adding a tracked show, updates the widget without opening Timeline. |
| An extra timeline entry where the countdown starts (a day before an airtime) | The small size shows "Tonight 20:30" with a relative countdown under a day; it needs an entry to switch on. |
| Date-only rows store a calendar date, not an instant | An instant shifted the day when the time zone changed between publishing and reading. |
| Medium labels a day on its first row, with Today/Tomorrow/weekday; large uses Timeline-style day headers with the date, and fits whole day groups to its height | Consistent naming across sizes; six episodes on six days overflowed the large size. |
| A widget route leaves batch selection and yields to the user's own selection | Otherwise batch actions stayed on hidden entries, or a slow route replaced a card the user opened. |

Key files: `AniShelfWidgets/UpNextWidget.swift`, `AniShelfWidgets/UpNextWidgetView.swift`,
`MyAnimeList/Sources/Widgets/WidgetSnapshot.swift`,
`MyAnimeList/Sources/Widgets/WidgetSnapshotWriter.swift`,
`MyAnimeList/Sources/Widgets/UpNextWidgetPublisher.swift`,
`MyAnimeList/Sources/Widgets/WidgetURLReceiver.swift`, and the `loadingDays` parameter of
`AiringTimelineStore.open`.

## Validation

- Codex, on the booted iPhone 18 Pro simulator: all three sizes in light, dark, tinted and
  clear; episode taps in each size, the missing-episode fallback, the empty-state tap; the
  four empty states; a watch-status change updating the widget; a six-day large layout at
  default and the largest accessibility text size. A publish held 22 rows and 22 images,
  970 KB in all.
- Claude Code: `UpNextWidgetTests` and `AiringTimelineTests` passed on the simulator;
  `make build-mac` passed.
- The signed `make build` fails: the provisioning profiles do not include the App Group
  (see Follow-ups). An unsigned generic iOS build passed.

## Follow-ups

- Samuel: enable `group.com.samuelhe.MyAnimeList` for `com.samuelhe.MyAnimeList` and
  register `com.samuelhe.MyAnimeList.Widgets` with it; until then the signed iOS build and
  Xcode Cloud fail.
- Review finding, deferred: if the app resumes on Timeline scrolled away from today, the
  page can own the TMDb requests when the widget refresh starts; the widget then picks its
  TVMaze targets from older records, and an episode first found in that pass stays
  date-only on the widget until the next activation. Fixing it means waiting on in-flight
  TMDb work inside `AiringTimelineStore`.
- Review finding, deferred: changing an upcoming show's poster does not republish the
  widget until the next schedule change or activation.
- Exact-airtime rollover and multi-window route claims are covered by tests, not checked
  live. CloudKit-driven updates were not exercised.
