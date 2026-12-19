# 050.007 — Phone rotation keeps the scroll targets

## Context

Rotating an iPhone jumped the carousel to another entry before settling on the selected one. The stride followed the card width, so portrait and landscape differed, and `.id(layout.slotWidth)` rebuilt the scroll view mid-rotation. A single rotation passed through these poster widths in the simulator: 273, 167, 340, 363, 105, then 107 pt. SwiftUI briefly combined the new window width with the old gallery height. The first aim was a matched-move poster, but a pre-existing bug made the stock rotation look broken.

## Paths taken

| Attempt | Outcome |
| --- | --- |
| A temporary overlay poster synchronized with UIKit's rotation, modeled on `MacInspectorPosterFlight`. | The recording showed the poster sliding offscreen into landscape and jumping to full size on return. The badges visible in the recording showed that the original carousel was on screen, so the bug predated the overlay. The overlay was deleted. |
| Stop the iPad inspector compensation from firing on phones. | Kept, because it is correct. It did not remove the jump, so it was not the cause. |
| Keep the scroll view alive without fixing the stride. | Interior posters still jumped. |
| Fix the stride at the landscape value in both orientations. | The jump was gone, but the portrait swipe distance fell from about 126 pt to 77 pt, and the gallery retained 16 poster bitmaps (83.6 MB decoded). The maintainer rejected both. |
| Restore the portrait distance by changing the stride directly. | The jump returned. |

## Decision

Phones page over the window's long edge in both orientations, and rotation animates the layout instead of rebuilding the scroll view. The scroll coordinates never change. Portrait gets its swipe distance back through a visual transform.

| Choice | Reason |
| --- | --- |
| `LibraryGalleryView` derives `phonePagingWidth = max(width, height)`, and `LibraryView` passes the window size plus safe-area insets. | The viewport width, content margins, `slotWidth` and `.id` stay constant across rotation. The policy never sees a landscape width with a portrait height. iPad and Mac pass `nil` and keep their behavior. |
| `Layout.pagingScale` (`pagingDistance / slotWidth`). The original horizontal-only scale stretched the long-press preview. Superseded by [009](009-context-menu.md), which scales both axes and fits the poster inside the menu source. | `scaleEffect` also transforms gesture coordinates. The scroll view keeps the landscape target spacing while a swipe in portrait still moves `0.46 × card width` per entry. A refactor that removes either transform brings back the 77 pt sensitivity or the distorted artwork. |
| `Layout` is `Animatable`. `visibleNeighbors` becomes `wideFraction` (0...1), and `immersion: CGFloat?` becomes `isImmersive: Bool`. | Rotation and immersive mode interpolate the layout together. Neighbors fade in, and every intermediate size is repacked, so no poster animates toward the 10,000 pt parking offset. |
| `AnimatedShelf` skips the origin compensation while `wideFraction` is between 0 and 1. | Rotation already animates the origin. Only immersive mode's bar change needs compensation ([057](../057-immersive-gallery/001-action.md)). |
| Artwork mounts only within `Layout.artworkRadius` of the center, and other slots stay as empty placeholders. | The scroll view now spans the long edge in portrait, and the lazy stack retained cards beyond the visible row. This brought retained bitmaps from 16 to 5 (27.7 MB). These counts cover views only, not Kingfisher's cache. |
| The inspector slide is disabled when `phonePagingWidth` is set, and the clip's overhang is the paging width. | Phones have no inspector column, and a second clip cut through the center card mid-rotation. |

## Left alone: artwork size

Landscape requests `.posterFull` for every card, including the tilted neighbors. That is the original image, downsampled to at most 1,500 px. The thread considered a mixed-resolution shelf: full artwork for the center three and `.posterThumbnail` (500 px) for the rest, with the outer posters fading in during rotation. The maintainer decided to leave it. The estimated saving, about 63 MiB for eleven landscape posters, does not justify the complexity. The costs identified were:

- Fast scrolling would promote and demote a poster at every step, causing cache misses, disk reads and decoding.
- Kingfisher might keep both resolutions in memory, which reduces the saving.
- It needs extra state and cancellation handling, and it risks visible artifacts when a poster swaps source.

Revisit only if profiling shows memory pressure or scrolling hitches. The more useful question is whether memory settles after long scrolling, which is a Kingfisher cache question.

## Evidence

On the iPhone 18 Pro simulator, frame-by-frame recordings covered portrait to landscape and back, a first and an interior poster, and immersive landscape to portrait. Swiping and tapping a side poster were also checked, and no recording showed a jump. The seven gallery layout tests passed, including `phoneRotationKeepsScrollTargetsWhileNeighborsFadeIn`. The maintainer then rotated on a phone and reported on 2026-12-19 that it worked. The bitmap counts and swipe distances above come from the thread's simulator measurements. They are not reproduced here.

## Open issues

- The original checks missed overlapping posters when turning back quickly. See [008](008-repeated-rotation.md) for the timing and simulator reproduction.
- The scale transform changes hit-testing geometry. Side-poster taps after rotation were checked in the simulator, with no device check recorded.
- The `artworkRadius` values assume the fade distances in `pose(at:)`. Changing those distances means rechecking the radii, or artwork will pop in.
- iPad, Mac and Duo are meant to be unchanged because `phonePagingWidth` is `nil` there. Only the iPad has the thread's word for this, and no runtime check is recorded.

## Refs

- [057 immersive gallery](../057-immersive-gallery/001-action.md), which first fixed the stride for the landscape shelf.
- [002 render-only transforms](002-visualeffect-transforms.md), [006 inspector scroll viewport](006-inspector-scroll-viewport.md)
- Symbols: `LibraryGalleryLayoutPolicy.Layout.pagingScale`, `artworkRadius`, `wideFraction`, `LibraryGalleryView.phonePagingWidth`
