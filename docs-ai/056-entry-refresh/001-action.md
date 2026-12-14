# 056 — Refresh one library entry

[Plan](000-plan.md) · [Issue #46](https://github.com/samuelhe52/AniShelf/issues/46)

**Details → More → Refresh Metadata** updates the selected entry. A season also updates its parent series in the same save, even when the library hides the parent. The library uses the series name for every season, so a season-only write could leave the old title on screen. Other seasons follow that name without a fetch or a rewrite of their own details.

The season request already needs the series and its images. Only the parent translations and aggregate credits are extra. If either entry fails, neither changes. Refreshing a series stops at its season summaries.

A separate save keeps draft notes out of the refresh. SwiftData can skip a new detail relationship on a row with an unsaved note. The editor adopts the saved relationship, so Discard restores the note without undoing the refresh.

A changed detail replaces the entire detail record. An in-place rewrite deleted the old production companies while the open screen still held references to them. The screen crashed when it read their display order. Replacing the record gives the screen all five collections from the same save.

This command does not change when AniShelf contacts TMDb on its own.
