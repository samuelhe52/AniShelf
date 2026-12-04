# 015.007 — Search add review corrections

## Context

On 2026-11-13 the maintainer approved corrections from a review of
[006](006-search-add-destination.md).

## Decisions

- Restoring a hidden entry goes through the same fetch-and-recheck path as a new
  entry, so it joins the destination before it is saved.
- Navigation after an add is its own request. It survives the search sheet's
  dismissal, checks the destination again when it runs, and clears browse
  filters that would hide the result. If the destination is gone, or a duplicate
  added concurrently from another window is not in it, the library shows All.
  Ordinary library-search jumps are unchanged.
- The destination is validated only when the entry is written, after all awaits.
  A check before submitting would miss changes made during the fetch.

## Current state

Implemented 2026-11-13. Focused simulator tests, `make build-mac`, and simulator
UI checks passed; the Mac app and multi-window use were not exercised then.
[008](008-search-add-multiple-categories.md) changed the navigation rule for
several destinations.
