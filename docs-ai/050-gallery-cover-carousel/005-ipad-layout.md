# 050.005 — iPad layout fixes

## Context

The carousel was tuned on iPhone. On iPad the maintainer found three problems
(2026-12-04, screenshots and screen recordings kept outside the repository):

1. **Posters sit too low.** There was a wide empty band under the title bar. The
   header, poster and reflection were placed as one group, and the leftover height was
   split 82% above and 18% below (`posterOffset` = leftover × 0.32 below center). On
   iPhone the leftover is small. On iPad it runs to hundreds of points in both
   orientations, so the same ratio pushed the posters well down.
2. **The carousel jumps when detail opens or closes.** On iPad, detail opens as the
   trailing inspector, which narrows the Gallery. `layout(for:)` picks the arrangement
   by comparing width with height (`width > height × 1.45`). The narrower Gallery
   flipped from the wide shelf (5 neighbors, small posters) to the narrow one
   (1 neighbor, large posters). Because the scroll view is re-identified by
   `slotWidth`, the change was an instant rebuild with no animation.
3. **The watch dates pill looks detached.** The pill had no width limit. With full
   Japanese dates it was much wider than the centered poster (the wide-shelf poster is
   about 190 pt), and it sat only about 12 pt above the poster.

Claude Code diagnosed the problems from the recordings and the code. Codex
(gpt-6.2-sol, high effort) implemented the fixes and verified them on the iPad Pro
13-inch (M5) simulator.

## Change

- **Capped low bias on roomy windows.** `Layout.limitsPosterBias` caps the downward
  bias at 24 pt. The group is otherwise centered in the leftover space, and
  `headerTop` uses the same bias, so the pill stays attached to the poster.
  `LibraryView` turns the cap on only for regular width with regular height, which
  means iPad full screen and large windows. iPhone and compact iPad windows keep the
  uncapped leftover × 0.32 placement, so their look does not change.
- **Arrangement from the window width.** `LibraryView` reads the library's full
  width with a `GeometryReader` outside the `.inspector`. It passes that width to
  `LibraryGalleryView` as `windowWidth`. The policy sizes cards and picks the
  arrangement from `windowWidth` and the Gallery's own height, so opening the
  inspector changes neither. The scroll view still centers the selected card in the
  narrower pane through its content margins, which use the real Gallery width.
  Rotation, Stage Manager and split view change the window width, so they still
  reflow.
- **Slide with the inspector.** Keeping the layout stable was not enough. On opening,
  UIKit gives the main column its final width in a single frame and only then slides
  the inspector over it, so the carousel still jumped to the new center. The
  maintainer saw this jump on the first pass. `LibraryGalleryView` now watches its own width with
  `onGeometryChange`. When that width changes but `windowWidth` does not, so the
  inspector caused it, the posters, pill and caption are shifted by
  `inspectorShift` = half the width change, which keeps them where they were. The
  shift then eases to 0 (`.smooth(duration: 0.4)`). The scroll view's `.clipped()`
  became `.clipShape(HorizontallyExtendedRect)`, a rectangle widened by the current
  shift, so posters stay visible until the panel covers them. A clip shape was chosen
  over a `.mask` because a mask can force the whole carousel to be drawn offscreen on
  every frame, scrolling included. With no shift, the clip is the same as `.clipped()`. Only a width change of at least 200 pt
  counts as opening or closing. Opening or closing changes the width by the whole column
  (400 pt or more). Dragging the column's edge moves it a few points per frame within
  400–520 pt. Before this threshold, every step of a drag started its own shift and glide,
  and the maintainer saw the carousel flicker while making the inspector narrower. Closing uses the same path in reverse: the column widens as
  the panel fades, and the carousel glides to the new center.
  The scroll view itself now keeps the full window width; see [006](006-inspector-scroll-viewport.md).
- **Pill fitted to the poster.** `AnimeEntryDates` gains an optional `maximumWidth`.
  The Gallery passes the centered card's width. `ViewThatFits` then tries, in order:
  full dates, numeric dates, and a compact numeric pill with tighter spacing that can
  shrink to 70%. The compact variant exists only when a maximum width is given, so the
  other call sites, such as the classic Gallery, render as before. The header reserve
  grew from 72 to 84 pt (`@ScaledMetric`), which leaves a gap of about 24 pt between
  the pill and the poster. On the maintainer's second pass, roomy layouts lift the
  pill by a further `Layout.roomyHeaderLift` (16 pt), taken from the spare space above
  it, which gives a gap of about 40 pt. The posters do not move, and compact layouts
  keep the 24 pt gap. The 180 pt rule from [003](003-watch-dates-header.md) still
  decides whether the header is shown.

Rejected:
- **Presenting the inspector inside `withAnimation`.** Tried on the simulator: the
  main column still received its final width in the first frame.
- **Animating the arrangement flip when the inspector opens.** The poster under the
  user's finger would still change size and neighbor count just because detail
  opened.
- **One uncapped centering rule for all devices.** It would move the iPhone posters,
  which the maintainer had already accepted.

## Refs

- `MyAnimeList/Sources/Models/Library/LibraryGalleryLayoutPolicy.swift`: `limitsPosterBias`, `posterBias(for:)`, `roomyHeaderLift`, `headerTop(in:)`, `posterOffset(in:)`
- `MyAnimeList/Sources/Views/Library/LibraryView.swift`: window-width `GeometryReader`, `limitsPosterBias` from the size classes
- `MyAnimeList/Sources/Views/Library/LibraryGalleryView.swift`: `windowWidth`, `inspectorShift`, `HorizontallyExtendedRect`, 84 pt reserve, `maximumWidth` for the pill
- `MyAnimeList/Sources/Views/Gadgets/AnimeEntryDates.swift`: `maximumWidth`, compact pill
- `MyAnimeList/Tests/MyAnimeListTests/LibraryGalleryLayoutPolicyTests.swift`: the portrait test now pins the uncapped bias; `roomyLayoutsLimitPosterBiasAndKeepTheHeaderAligned` covers the cap and header alignment

Validation (Codex, 2026-12-04; screenshots checked by Claude Code):

- `make test-app-sim APP_TEST_ONLY='MyAnimeListTests/LibraryGalleryLayoutPolicyTests'`:
  all 6 tests passed.
- iPad Pro 13-inch (M5) simulator screenshots (local, not kept):
  - Portrait and landscape, with dates on and off, with the inspector closed and open.
  - Opening the inspector keeps the selected entry, the poster size and the
    arrangement. The poster recenters in the narrower pane.
  - The pill fits within the poster with a gap of 23–25 pt. Full Japanese dates fit
    in portrait. A resized window with a 192 pt poster falls back to numeric dates.
    A smaller window hides the header.
  - The classic Gallery still shows its per-card dates.
- Second pass (Claude Code, 2026-12-04), iPad Pro 13-inch (M5) simulator, landscape:
  - Screen recordings of opening and closing detail, checked frame by frame
    (local, not kept). Before the fix, the carousel re-centered within one frame
    of the tap. After it, the centered poster holds still for the first frame, then
    reaches the new center over about 0.35 s as the panel slides in. Closing glides
    the same way. The title in the system navigation bar still steps sideways,
    which comes from UIKit and is not the Gallery's.
  - Screenshots in landscape and portrait: the pill sits about 40 pt above the
    poster and still fits within it. After rotating, the carousel is centered with
    no leftover shift.
  - The layout-policy tests pass, with the header-alignment check updated for the
    lift.
  - After switching from the mask to the clip shape, a new recording of opening
    detail showed the same glide: posters beyond the new edge stay visible until
    the panel covers them. Closing was not recorded again; it uses the same path.
    No frame-time measurement was taken.
- The maintainer accepted the second round after a visual pass.
- After the drag fix (Claude Code, 2026-12-04), recordings on the iPad simulator: opening
  and closing detail still glide over several frames. Dragging the inspector narrower
  reflows the carousel directly, with no glide. The simulator applied the drag in one
  step, so the flicker itself was not reproduced. The fix removes the cause found in
  the code.
- Not verified: the iPhone simulator, because none was booted. The iPhone code path
  is unchanged by design (`limitsPosterBias` is off, and the slide only runs when an
  inspector column resizes the Gallery).

Open:
- With the inspector open in iPad portrait, the 420 pt centered poster fills most of
  the pane and the neighbors are barely visible. This was accepted as a trade-off for
  not resizing the posters.
