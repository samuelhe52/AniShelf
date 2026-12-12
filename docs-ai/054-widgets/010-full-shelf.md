# 054.010 — Full shelf rotation

## Context

The original 24 picks covered one day at one title per hour. After [configurable rotation](008-single-entry-polish.md) and [Three Picks](009-week-and-picks.md), a fast widget repeats before a page advances and a slow one skips most titles. Rotating the page on app launch makes the result depend on how often someone opens AniShelf.

## Decisions

- Export all matching artwork, as the screen saver does, rather than replacing 24 with another limit. Reuse cached library images, prepare one widget image per title and keep the extension offline. Disk use scales with the selected library. Keep the other widgets' existing budget.
- Let each widget shuffle through its selection without replacement. Add five and fifteen minutes; keep hourly as the default. Category, watch status, entry type and favorites can be combined.
- Give Three Picks its own large gallery entry. Lead with From Your Shelf, then Three Picks, Week Ahead, Up Next and Continue Watching. Use blue for emphasis.
- Allow an occasional watch anniversary in From Your Shelf for favorites and five-star titles. Respect the widget's selection and allow opting out.
- Use Vision when preparing artwork, not when displaying it. Keep the centered crop when the subject is uncertain.
