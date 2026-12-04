# 015.008 — Search add to multiple categories

## Context

On 2026-12-05 the maintainer asked to add search results to several categories
at once, from a menu that stays open while choosing. This amends the single
destination from [006](006-search-add-destination.md).

## Decisions

- The destination is a set of categories, shared by regular search and batch
  add. The default preference is unchanged: the current category, or none.
- Adding assigns every selected category that still exists when the entry is
  saved. A restored hidden entry keeps its existing memberships; a visible
  duplicate is left alone, as in [007](007-search-add-review-fixes.md).
- After adding, the library opens the first selected category, in library order,
  that contains the added entry, and falls back to All. The order in which
  categories were picked is not kept, so library order decides.
- macOS uses a popover with checkboxes, because native Mac menus close after
  each selection. iOS keeps a menu that stays open.

## Current state

Implemented 2026-12-05. Focused simulator tests covering persistence,
restoration, and post-add navigation passed. The maintainer verified the picker
and add flow on Mac and in the iOS simulator.
