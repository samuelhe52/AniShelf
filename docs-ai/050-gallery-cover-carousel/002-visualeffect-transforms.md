# 050.002 — Render-only card transforms

## Context

The first implementation moved each card's pose into a `GeometryReader`, because
cards transformed with `visualEffect` intercepted taps meant for the visible posters
(see [001-action.md](001-action.md#deviations-from-plan)). The maintainer was
concerned about the scroll cost and asked whether the reader could go.

## Change

**Cause.** `Layout.pose(at:)` gave cards beyond the visible neighbors offset 0 and
opacity 0. Layout slots are narrow (0.46 of a card's width), so an unmoved hidden
card sits under the visible neighbors. A later sibling is hit-tested first, and an
opacity set inside `visualEffect` does not stop hit testing the way `.opacity(0)`
or `.allowsHitTesting(false)` does. Neither can be set from inside a `visualEffect`
closure. Hit testing does follow the `visualEffect` transforms themselves: taps on
rotated, offset posters reached the right card.

**Fix.**
- `pose(at:)` now parks hidden cards at `Layout.hiddenCardOffset` (10,000 pt) on
  their side, so they never cover a visible poster.
- `AnimeEntryCard` applies rotation, scale, offset and opacity in `visualEffect`,
  and fades the badges in a second `visualEffect`.
- The `GeometryReader` is gone. The card sets its own slot frame from a new
  `slotHeight` input.

**Measurement.** Card body runs during three programmatic swipes on the iPhone 18 Pro
simulator, counted with `Self._logChanges()`:

| Version | Card body runs | Kind |
| --- | --- | --- |
| `GeometryReader` (`d1c16e9d`) | 591 | Almost all "unchanged": geometry-driven reruns on every scroll frame |
| `visualEffect` | 59 | Input changes when the centered entry changes, new cards entering the lazy stack, and poster loads; none per frame |

**Accessibility.** Hidden cards are no longer `accessibilityHidden`. Only cards that
the lazy stack has created are affected, a few beyond the visible ones. Normal
`ScrollView` content behaves the same way.

## Refs

- `MyAnimeList/Sources/Views/Library/AnimeEntryCard.swift`
- `MyAnimeList/Sources/Models/Library/LibraryGalleryLayoutPolicy.swift`
- `MyAnimeList/Sources/Views/Library/LibraryGalleryView.swift`
- Validation (Claude Code, 2026-12-04):
  - `make build` succeeded.
  - `LibraryGalleryLayoutPolicyTests` passed.
  - On the simulator, tapping each portrait neighbor centered it, a double-tap on the
    centered card opened details, and tapping the fourth card to the right in
    landscape centered it.
  - Screenshots showed equal gaps and no overlap in both orientations.
  - No device run.
