# 061.002 — Pulling the artwork in full screen

The first portrait page reused the landscape bar’s pull to collapse. Readers starting a scroll on the poster could leave full screen after only 32 pt. The portrait page now follows the regular detail view. Pulling beyond the top enlarges the image and releasing it restores the crop. The title, actions and cards move with the page at their usual size. The [action log](001-action.md) now limits pull to collapse to the resting landscape bar.

Removing the collapse gesture alone left the poster unable to scroll. On the iPad simulator the same swipe worked on a card. The gesture sequence used for preview took the pan even when the press failed. A single `UILongPressGestureRecognizer` in `ArtworkPeek` lets the scroll view take movement before the 0.4 s hold. The preview ends on release or cancellation.

The portrait image starts one navigation inset above the content origin. Omitting that inset from the stretch calculation exposed a strip above the image during the pull. `EntryDetailPortraitPage` adds the inset back in its scroll-relative visual effect and anchors the scale at the bottom. A mask dissolves the image into the blurred backdrop. The separate shading under the white title extends past the image edge to preserve contrast in light mode.

In landscape, the panel’s transparent spacer covers the right side of the artwork. A drag there used to return to the inspector because the entire scroll view listened for a pull while at rest. `EntryDetailLandscapePanel` now checks where that pull started. Only the visible bar can collapse full screen. The spacer feeds its overscroll to the image and the rest of the poster measures the drag directly. The compact sheet keeps its own dismissal behavior.

On the 13-inch iPad simulator, a pull 18 pt above the resting bar stayed in full screen. Pulling the bar itself returned to the inspector. A swipe up from the spacer still opened Details.
