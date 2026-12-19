# 050.009 — Keep the poster proportional during a long press

## What the recording showed

Long-press the centered poster in portrait, then dismiss the menu by tapping
outside it. In the phone recording the poster and badges stretched sideways
by about 1.64× on both lift and return. The reflection and the settled preview
looked normal. The stretch matched the [paging scale](007-phone-rotation.md)
for a 402 × 874 pt window.

Moving the inverse scale and frame inside the menu source fixed the sustained
stretch. A frame-by-frame simulator check still caught a brief squeeze during
the crossfade. The horizontal correction changed the source's aspect ratio
while the custom preview stayed at 2:3. Scaling both axes equally kept the
two aspect ratios aligned throughout the transition.

## Where to change the geometry

- `LibraryGalleryView` keeps the fixed scroll targets and applies
  `pagingScale` uniformly to the viewport. Its height comes from
  `scroll.slotHeight` so scaling preserves the visible shelf height.
- `Layout.scrollMetrics(in:)` converts screen dimensions once per shelf
  layout, including intermediate rotation frames. Put new scroll-space
  dimensions here. The viewport and slot widths already use scroll units.
  `Layout.pose(at:)` packs projected edges in screen points and converts
  the resulting horizontal offset as the card moves.
- `AnimeEntryCard` draws the poster and badges at screen size. Apply
  `scroll.posterScale`, the matching frame and the preview shape **before**
  `.contextMenu` so the system lifts the real artwork with its correction.
  The reflection shares the poster dimensions and flips vertically.
  `EntryContextMenuPreview` stays in screen points. Keep the phone's
  [rotation grouping](008-repeated-rotation.md) around the projected artwork.

## Regression checks on 2026-12-20

`phoneRotationKeepsScrollTargetsWhileNeighborsFadeIn` checks that the
converted dimensions and card positions map back to the intended screen
geometry in portrait, landscape and halfway through rotation. The system
menu animation still needs a recording.

On the iPhone 18 Pro simulator running iOS 27.3, tracking poster features
gave a horizontal-to-vertical scale ratio of 0.999–1.002 across 289 frames
on two posters. After extracting `ScrollMetrics`, a repeat measured
0.998–1.001 across 177 frames. Tapping a neighbor and rotating to landscape
and back kept that entry selected. The original failure came from a phone.
The fix has only been checked on the simulator.
