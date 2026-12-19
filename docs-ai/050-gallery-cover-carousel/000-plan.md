# 050 — Gallery cover carousel: Plan

| Field | Value |
| --- | --- |
| Status | Implemented |
| Anchor date | 2026-12-03 |
| Origin | Maintainer request on 2026-12-03: replace the current iOS Gallery with a reference design (two screenshots and a screen recording of another app, kept outside the repository) |
| Related | `MyAnimeList/Sources/Views/Library/LibraryGalleryView.swift`, `MyAnimeList/Sources/Models/Library/LibraryGalleryLayoutPolicy.swift` |

## Background

Gallery is the iOS library view style that shows one large poster card at a time
(`LibraryGalleryView`). Today it is a horizontal `ScrollView` + `LazyHStack` with
view-aligned paging. `LibraryGalleryLayoutPolicy` picks either `.singlePage` (one
full-width card) or `.shelf(cardWidth:)` (a centered card with neighbors peeking
in). Each card (`AnimeEntryCardWrapper`) draws its own `AnimeEntryDates` above the
poster, and `AnimeEntryCard` overlays the watch status, favorite toggle, score and
episode progress on the poster.

The maintainer wants it to look like the reference instead, a perspective carousel:

- The centered poster faces forward at full size.
- Neighbors turn on the Y axis toward the center and recede. They sit **edge to edge
  with a hairline gap and do not overlap.** (An earlier reading that they overlap
  was wrong; zoomed screenshots show the gap.)
- Each poster has a faded mirror reflection below it.
- One caption under the carousel shows the centered entry's title and a secondary
  line (year · episode progress) and updates as the centered card changes.
- Portrait shows about one neighbor on each side. Landscape becomes a wide shelf
  with about five on each side.
- The carousel follows the finger and snaps to one card.

### Non-goals

- The Mac. It still has no Gallery (`MacLibraryView.libraryViewStyle` maps Gallery to
  Grid).
- New dependencies. The effect is built with SwiftUI.
- Changing what tapping, double-tapping or long-pressing a card does, or how the
  bookmark, jump and deletion behave.
- Naming the mode after Apple's "Cover Flow" anywhere in the product. It stays
  "Gallery".

## Design / approach

Keep the existing scroll machinery and change how cards are drawn.

1. **Scroll container unchanged.** Keep `ScrollView(.horizontal)` + `LazyHStack` +
   `scrollTargetLayout()` + `.scrollTargetBehavior(.viewAligned)` +
   `.scrollPosition(id: $currentEntryID)`. Keep every existing `onChange` for the
   bookmark, `scrollInputs` and deletion, and keep `onScrollPhaseChange`. Set
   horizontal `contentMargins` to `(width − slotWidth) / 2` so the first and last
   cards can rest in the center.
2. **Per-card transform with `visualEffect`.** Each card reads
   `proxy.frame(in: .scrollView)` and works out its signed distance from the
   viewport center in slot units. That distance drives, continuously:
   - `rotation3DEffect` on the Y axis with perspective, turned toward the center and
     capped at about 45–60°;
   - `scaleEffect`, largest at the center;
   - an `offset` that keeps neighbors edge to edge with a small gap despite the
     center card's larger scale and the narrower projected width of rotated cards.
   Layout slots stay uniform, so view-aligned snapping is unaffected.
3. **Reflection.** Below each poster, a vertically flipped copy
   (`scaleEffect(y: -1)`) faded with a gradient mask. It rotates with the card. It
   must not be hit-testable or exposed to accessibility.
4. **Single caption.** Remove the per-card `AnimeEntryDates`. Add one caption
   overlay below the carousel, driven by `currentEntryID`, showing the title and the
   secondary line. Any new user-facing strings get `ja` and `zh-Hans` translations.
5. **Poster overlays.** The status, favorite, score and progress overlays from
   `AnimeEntryCard` fade out as a card leaves the center, so rotated side cards show
   bare posters. The centered card keeps its overlays (confirmed by the maintainer on 2026-12-04).
6. **Layout policy.** Replace `.singlePage`/`.shelf` with the values the carousel
   needs: slot width, card size, and the visible neighbor count derived from the
   available size and Dynamic Type. Update `LibraryGalleryLayoutPolicyTests` to
   match. Do not add tests beyond that.
7. **Interaction.** Tap/double-tap opening details and the context menu act on the
   centered card. A tap on a side card scrolls it to the center. Whether
   `visualEffect` transforms move hit testing must be checked in the running app.

`scrollTransition` is not used: its phase is based on how visible an item is, so it
stays at identity for every fully visible card. On a landscape shelf most cards
would never rotate.

## Alternatives & decisions

| Choice | Reason and alternative |
| --- | --- |
| Keep `ScrollView` and transform with `visualEffect` | Keeps paging, `scrollPosition(id:)`, the bookmark logic, laziness and system accessibility scrolling. Rejected: a custom `ZStack` carousel driven by a drag gesture, which only pays off if cards overlap and need per-frame z-ordering. They do not. Revisit only if the prototype shows a real problem in motion. |
| `visualEffect` over `scrollTransition` | `scrollTransition` only animates items at the viewport edges (see above). |
| No third-party library | Open-source Cover Flow carousels found were demos or tutorials; the effect is small. |
| Background | Follows the system background in both appearances, with the reflection fading into it. The reference is pure black; the maintainer chose the system background on 2026-12-04. |

## Validation and acceptance criteria

- `make build` succeeds. `make test-app-sim APP_TEST_ONLY='MyAnimeListTests/LibraryGalleryLayoutPolicyTests'`
  passes.
- On the booted iPhone simulator (`make run-sim`), screenshots or recordings show:
  - portrait and landscape matching the reference look described above, with no
    overlap, no clipping of the outer cards, and a visible reflection;
  - smooth tracking while dragging and snapping to one card;
  - the caption updating to the centered entry;
  - tap/double-tap on the centered card opening details, a tap on a side card
    centering it, and the long-press context menu working;
  - a restored bookmark, a search/jump request and deleting the centered entry
    still landing on the right card;
  - empty library, light and dark mode, and an accessibility Dynamic Type size
    still usable.
- Scrolling stays smooth on a large simulator library. Look for no visible hitches;
  this is not a formal benchmark.

## Amendments

- Updated 2026-12-04: implemented and accepted by the maintainer after visual passes. Per-card transforms use a `GeometryReader` instead of `visualEffect` so hit testing follows the drawn card — see [001-action.md](001-action.md#deviations-from-plan)
- Updated 2026-12-04: per-card transforms moved back to `visualEffect`, with hidden cards parked outside the viewport so they take no touches; scrolling no longer re-runs card bodies — see [002-visualeffect-transforms.md](002-visualeffect-transforms.md)
- Updated 2026-12-04: start/finish dates return as one pill above the centered poster, hidden when the posters would drop below badge size, with a "Show Watch Dates" setting — see [003-watch-dates-header.md](003-watch-dates-header.md)
- Updated 2026-12-04: users can choose the classic Gallery or the carousel ("Gallery Style", default Carousel); the classic code is restored under `Classic` names — see [004-gallery-style-choice.md](004-gallery-style-choice.md)
- Updated 2026-12-04: iPad fixes: the downward bias is capped at 24 pt on roomy windows, the arrangement and card size come from the window width so the inspector no longer flips them, the carousel slides with the inspector, and the watch dates pill is limited to the poster width with a larger gap — see [005-ipad-layout.md](005-ipad-layout.md)
- Updated 2026-12-06: the inspector clips a window-width scroll viewport instead of resizing it, so the posters and caption slide together — see [006-inspector-scroll-viewport.md](006-inspector-scroll-viewport.md)
- Updated 2026-12-19: phones page over the long edge in both orientations and animate the layout through rotation, so the scroll view is no longer rebuilt — see [007-phone-rotation.md](007-phone-rotation.md)
- Updated 2026-12-19 after a device recording showed overlapping posters on successive turns. The shelf now resizes over 0.3 s and stays centered in the safe area. See [008-repeated-rotation.md](008-repeated-rotation.md).
- Updated 2026-12-20. Uniform paging scale keeps the poster proportional during context-menu transitions. `ScrollMetrics` centralizes the conversion from screen points. See [009-context-menu.md](009-context-menu.md).
