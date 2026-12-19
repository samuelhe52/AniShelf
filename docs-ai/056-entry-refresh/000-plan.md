# 056 — Refresh one library entry: Plan

| | |
| --- | --- |
| **Status** | Implemented ([action](001-action.md)) |
| **Anchor date** | 2026-12-14 |
| **Related** | [Issue #46](https://github.com/samuelhe52/AniShelf/issues/46), [Window state](../028-window-state-ownership/000-plan.md), [Detail edits](../049-detail-sheet-dismissal/000-plan.md) |

A translation can arrive after an entry was added. Give Details a manual **Refresh Metadata** command without adding requests on open or preloading the library's images.

The library reads a season's series title from its shared parent, even when that parent is hidden. Updating just the season leaves the library title stale. Preferring each season's own copy instead lets two seasons show different series titles. Refresh the selected season and its parent together, reusing the series data and images already needed for the season. Never fetch sibling entries. Refreshing a series itself stops at its season summaries.

Keep user data and the current poster choice. Show whether the operation changed anything, failed or found the same data. Test late replies, edits during refresh, visible and hidden parents, and an open detail view that must update without losing its Discard baseline.
