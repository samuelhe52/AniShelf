# 057 — Immersive Gallery

| | |
| --- | --- |
| **Status** | Implemented ([action](001-action.md)) |
| **Anchor date** | 2026-12-14 |
| **Related** | [Issue 47](https://github.com/samuelhe52/AniShelf/issues/47), [Gallery](../050-gallery-cover-carousel/000-plan.md), [Duo](../031-iphone-duo-adaptation/000-plan.md) |

## Design

On standard iPhones in landscape, the bars and two caption lines compete with
CoverFlow for height. Offer an expand button beside Settings and a floating
glass exit button in that corner. Empty-space taps are too easy to trigger.
Allow a two-finger spread to enter and a pinch to exit. Expose the same
action to VoiceOver. Keep title, year and episode information
on one line and hide the controls and watch dates while expanded.

Save the choice locally, initially off. Search, selection, Settings and other
layouts temporarily ignore the choice. Keep the scroll stride stable through
the transition so the current entry stays centered. Let height size the
poster and reflection, fading the fourth and fifth neighbors as the row grows.

## Acceptance

Check the geometry and scroll targets in policy tests. Record both directions
on a landscape iPhone, including an interior card. Check rotation, paging,
accessibility, search and preference restoration.
