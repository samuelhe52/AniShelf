# 062.002 — Blending the artwork and unfolding

The first version clipped the artwork at the hinge and switched entire pages as soon as the active division disappeared. The [action log](001-action.md) now distinguishes the image fade from the space reserved for controls.

The book and tabletop feeds share a separate mask. Its lower fade stopped at the safe area, leaving a blank strip below the cards. Only the top edge now fades. Extending the mask through the bottom container inset lets rows reach the screen edge while the scroll view keeps the last card clear of the home indicator.

In book posture, the artwork and lower leading controls stay mounted in `EntryDetailLandscapePage`. The image is centered on the leading pane. The mask fades into a blurred copy behind the details. As the hinge opens, the image recenters and the fade travels to the trailing edge while the feed gives way to the bar. The mask must stay inside the moving image throughout that animation. Extending it offscreen too early exposed a bright vertical strip.

Tabletop and flat portrait use the [same image fade as iPad](../061-ipad-expanded-detail/002-portrait-artwork.md). Moving one scroll view from the bottom half to full height left a blank area above it during the transition. `EntryDetailPortraitPage` gives each scroll view its final bounds and matches the artwork, title, actions and sections between them. Matching an offscreen header sent it through the entire scroll distance. A deep scroll now dissolves the affected content in place.

Opening an entry in tabletop first exposed a second gap. The flat page needed its navigation inset before its scroll view existed. The parent now measures the inset in either posture. The incoming page fades in faster than the outgoing one fades out so the light backdrop stays behind the artwork throughout the fold.

`ExpandedDetailLayout.changesPosture(from:)` limits this animation to inner display folds within one orientation. Rotation, resizing, the first measurement and the [handoff to the cover](001-action.md#crossing-to-the-cover) keep their existing transitions. See `expandedDetailUsesTheWindowAndItsLocalDivision`.

On the iOS 27.3 Duo simulator, the software keyboard moved the tabletop notes editor above the fold. Unfolding dismissed the keyboard and opened the flat page at the top. The unsaved episode note was still present after scrolling back to Tracking, and the inspector could discard it.
