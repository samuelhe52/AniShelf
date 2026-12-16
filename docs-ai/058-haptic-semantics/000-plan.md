# 058 — Haptic feedback semantics: Plan

| | |
| --- | --- |
| **Status** | Implemented ([action](001-action.md)); retrospective |
| **Anchor date** | 2026-12-16 |

## Design

This entry covers episode progress, hearts, scores, grid selection, category tabs, CoverFlow and AI category drafts. Haptics elsewhere in the app are out of scope.

The episode slider used to play success as soon as it reached the last episode. A user could drag back and release without ever finishing the season. Keep a selection tick at every snap, including the last one. Throttling would make some steps feel different from others. Reserve success for a saved change that finishes the season, whether it comes from the slider, the stepper or Recently Airing. Finishing season one deserves success even when season two is still unwatched, so don't tie it to the suggestion to mark the series watched.

For hearts and grid selection, the control the user touched owns the feedback. A second view showing the same entry shouldn't react to the edit with another impact. CoverFlow likewise ticks for swipes and taps, but not when search or restoration moves it.

AI category drafts are a deliberate exception. Watching matches appear is part of the fun, so keep automatic selection ticks as well as manual ones. The first round left their timing alone; [002](002-match-haptics.md) changes it.

## Amendments

- Updated 2026-12-17: Play AI match ticks from the sheet, up to four at a time — see [002-match-haptics.md](002-match-haptics.md)
