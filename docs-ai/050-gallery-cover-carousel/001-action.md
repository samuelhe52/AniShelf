# 050 — Gallery cover carousel: Action record

## Timeline

| Date | Change | Ref |
| --- | --- | --- |
| 2026-12-03 | Plan written by Claude Code. Implementation delegated to a Codex session (gpt-6.2-sol, high effort), which verified and iterated on the booted iPhone 18 Pro simulator. | Committed with this record |
| 2026-12-04 | Codex finished. Claude Code reviewed the diff and screenshots and reran the layout-policy tests. | Committed with this record |
| 2026-12-04 | Maintainer visual pass: keep the system background and the centered card's overlays; ease the side posters' tilt a little (delegated to the same Codex session). | Committed with this record |
| 2026-12-04 | Codex lowered the maximum side-poster turn by 5°: portrait 55° → 50°, landscape 52° → 47°. Re-verified on the simulator: gaps about 2 pt with no overlap, all eleven landscape posters fit, and tapping a neighbor still centers it. | Committed with this record |
| 2026-12-04 | At the maintainer's request, Claude Code set the maximum turn to 45° portrait and 42° landscape. Layout-policy tests pass, and a portrait simulator screenshot was checked. | Committed with this record |
| 2026-12-04 | Claude Code hid the poster badges when the card is narrower than 180 pt (`Layout.showsPosterBadges`; the landscape shelf card is about 107 pt) and tightened the badge insets for the small corner radius: one 10 pt inset for the dot and score, and the favorite's 34 pt tap frame sits in the corner so the heart lines up with the dot. | Committed with this record |
| 2026-12-04 | Maintainer accepted the result and asked for the commit. | Committed with this record |
| 2026-12-04 | Follow-ups [002](002-visualeffect-transforms.md) (render-only transforms), [003](003-watch-dates-header.md) (watch dates header) and [004](004-gallery-style-choice.md) (classic or carousel). The Japanese `%lld episodes` became `%lld話`, matching the caption and the rest of the app. | `83264eeb`, `683770a6`, `1a99fa91`, this commit |
| 2026-12-04 | Follow-up [005](005-ipad-layout.md): iPad fixes for poster placement, the arrangement flip when the inspector opens, and the dates pill width. Implemented by Codex (gpt-6.2-sol, high effort) and verified on the iPad simulator. After the maintainer's first pass, Claude Code made the carousel slide with the inspector and raised the pill on roomy layouts. Maintainer accepted the second pass and asked for the commit. | `5865fe01` |
| 2026-12-04 | The caption shows "`watched` / `count` episodes" only for Watching entries with progress; Plan to Watch, Watched and Dropped entries, and Watching ones at episode 0, show the episode count instead. | This commit |

## Outcome and current state (as of 2026-12-04)

The iOS Gallery is a perspective carousel. The centered poster faces forward. Neighbors
turn up to 45° (portrait) or 42° (landscape) toward the center, shrink, and
pack outwards with one shared narrow gap, without overlapping. Each card has a faded
reflection below it. Portrait shows one neighbor on each side and landscape shows
five. Swiping moves one card at a time
(`.viewAligned(limitBehavior: .alwaysByOne)`). One caption below the carousel shows
the centered entry's title and "year · episode progress". The progress text uses the
episode-tracking preference: "`watched` / `count` episodes" when tracking is on and
the entry is Watching with at least one episode watched, otherwise the episode count.
Movies show no episode text.

- **Layout.** `LibraryGalleryLayoutPolicy` now returns a `Layout` (card size, uniform
  slot width, visible neighbor count, perspective). `Layout.pose(at:)` maps a
  fractional distance from center to the card's angle, scale, offset and opacity.
  It packs each card against the projected edges of the cards nearer the center, so
  the gaps stay equal at every point in a swipe. Cards beyond the visible count fade
  out and are parked far outside the viewport, so they never receive hits.
- **Card.** `AnimeEntryCard` was rewritten as the Gallery carousel card. It is used
  only by `LibraryGalleryView`. A `visualEffect` reads the card's layout position
  against the named viewport coordinate space
  (`LibraryGalleryLayoutPolicy.viewportSpace`) and applies `rotation3DEffect`,
  `scaleEffect`, `offset` and `opacity` from the pose, so scrolling runs no card body
  (corrected 2026-12-04; see [002](002-visualeffect-transforms.md)). The reflection reuses the poster
  image and has a gradient mask. It does not receive hits.
- **Interaction.** The status, favorite, score and progress overlays are visible and
  hit-testable only on the centered card, and only when the card is at least 180 pt
  wide, so the landscape shelf shows bare posters. Tapping a side card centers it. Detail
  opening and the context menu apply only to the centered card, and the context-menu
  preview is size-capped so Delete stays reachable.
- **Scroll container.** The scroll view keeps `scrollPosition(id:)`, the bookmark,
  jump and deletion handlers, and `onScrollPhaseChange`. It is re-identified when the
  slot width changes, so a reflow (such as rotating the device) restores the
  selected entry. Phones no longer rebuild on rotation; see [007](007-phone-rotation.md).
- **Landscape.** `LibraryView` drops the gallery's vertical scene padding when the
  vertical size class is compact.

Key files:

- `MyAnimeList/Sources/Views/Library/LibraryGalleryView.swift`
- `MyAnimeList/Sources/Views/Library/AnimeEntryCard.swift`
- `MyAnimeList/Sources/Models/Library/LibraryGalleryLayoutPolicy.swift`
- `MyAnimeList/Sources/Views/Library/LibraryView.swift`
- `MyAnimeList/Tests/MyAnimeListTests/LibraryGalleryLayoutPolicyTests.swift`
- `MyAnimeList/Resources/Localizable.xcstrings` (new key `%lld / %lld episodes`, with `ja` and `zh-Hans`)

## Deviations from plan

- **Transform mechanism.** The plan specified `visualEffect`. Codex found on the
  simulator that cards transformed with `visualEffect`, including invisible ones,
  still received taps at their layout positions. It switched to a `GeometryReader`
  per card, with the pose applied in the view body, so hit testing follows what is
  drawn. That re-evaluated each visible card's body on every scroll frame. The
  `visualEffect` approach was restored on 2026-12-04 once the actual cause was found;
  see [002-visualeffect-transforms.md](002-visualeffect-transforms.md).
- **Paging.** The plan left one-at-a-time versus free paging to experiment; the
  result uses `.alwaysByOne` in both orientations.
- **Reused card type.** `AnimeEntryCard` was reshaped into the carousel card rather
  than wrapped. The old per-card `AnimeEntryDates` header is gone from Gallery.

## Validation

Run by Claude Code on 2026-12-04:

- After the 45°/42° change: `make test-app-sim APP_TEST_ONLY='MyAnimeListTests/LibraryGalleryLayoutPolicyTests'` passed (4 tests), and `make run-sim` was run and a portrait screenshot checked. Landscape was not rechecked at these angles.
- After the badge change: the layout-policy tests passed again; `make run-sim` portrait screenshot showed the tightened insets, and a landscape screenshot (rotated with `sim-use`) showed no badges on the centered card.

- `make test-app-sim APP_TEST_ONLY='MyAnimeListTests/LibraryGalleryLayoutPolicyTests'`
  succeeded on the booted iPhone 18 Pro simulator, with every test in the suite
  passing.
- Reviewed the portrait-dark, portrait-light and landscape-dark screenshots against
  the reference.

Reported by Codex and not repeated by Claude Code. Evidence is in
`.tmp/gallery-carousel-verification/`, which is not tracked by Git.

- `make build` succeeded.
- On an 800-entry fixture: dragging, snapping, side-card taps and caption updates
  were checked, and `scroll-800.mov` was recorded. The smoothness check was
  qualitative.
- Single- and double-tap detail opening, the long-press context menu, bookmark
  restoration across a view-style switch, a library search jump, and selecting the
  next surviving entry after deleting the centered one were checked.
- Both orientations, light and dark appearance, accessibility Dynamic Type, and the
  empty library were checked.

Not run: a physical device, and any scroll benchmark.

## Open questions

- **Scroll smoothness on a device.** Resolved in part by
  [002](002-visualeffect-transforms.md), which removed per-frame card body runs. No
  device run or hitch measurement has been made.
- **Website.** The marketing Gallery screenshots were recaptured with the carousel
  (`1571852a`). `../anishelf-site` has the new images and updated copy locally; it is
  not committed or deployed yet. The site does not mention Gallery Style.
