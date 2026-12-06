# 054.003 — Slice 2: Lock Screen, StandBy and relevance

## Context

Slice 2 of the [plan](000-plan.md): Up Next beyond the Home Screen. Implemented by a
Codex executor, reviewed in three rounds; the third had no findings that needed a fix.

## Change

| Choice | Reason |
| --- | --- |
| Rectangular: series title (two lines), then "Episode 10 · time" | The episode is the subject; no header, as Lock Screen widgets go. |
| Inline puts the time first ("20:30 · title") | iOS truncates the inline slot; the time must survive a long title. |
| Circular counts today's remaining episodes; "—" when the schedule is unavailable or exhausted, "0" for a known zero | A count fits the circle; a dash avoids a false zero. |
| Lock Screen times: time alone today, weekday and time within the week, month, day and time from seven days out | An airing eight days away read like one tomorrow. |
| Lock Screen and title-bearing layouts are `privacySensitive()` | iOS hides them when the user hides sensitive data while locked. |
| StandBy's small layout drops the poster and enlarges the title and time | Read from across a room. |
| Relevance: a higher score in the hour before the first shown row's airtime | Smart Stack can surface Up Next near an airing; it follows the row the widget shows, not any timed row. |

Key files: `AniShelfWidgets/UpNextWidget.swift`, `AniShelfWidgets/UpNextWidgetView.swift`,
`MyAnimeList/Sources/Widgets/WidgetSnapshot.swift`.

## Validation

- Codex, on the booted iPhone 18 Pro simulator: the three Lock Screen widgets populated,
  in the four empty states, with a date-only airing, and at same-day, six-day and
  seven-day distances; their taps; the small widget in StandBy and its tap.
- Claude Code: `UpNextWidgetTests` passed on the simulator; `make build-mac` passed.
- Not verified: redaction under the privacy setting (the simulator's Passcode pane was
  blank), StandBy night mode, and whether iOS promotes the widget in a Smart Stack.

## Follow-ups

- Review finding, deferred: the circular count reads only the rows kept by the 40-row
  cap, so an old snapshot with more than 40 rows across its first days can undercount.
- Review finding, deferred: the circular count shows "—" when the last row airs, but
  "0" after a republish with no rows, and that "0" has no expiry. The empty states need
  an explicit coverage date in the snapshot.
