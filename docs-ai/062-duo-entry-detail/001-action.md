# 062 — Entry detail on iPhone Duo

## Outcome on 2026-12-20

The open inner display uses the [expanded inspector](../061-ipad-expanded-detail/001-action.md). In landscape the quick actions and summary fit beside the system bar. In portrait the detail sections follow the artwork in one column. A partial fold keeps the feed visible without a drawer. The cover uses the usual compact sheet with the phone bar in landscape. Entry detail uses `isCompactHeightPhone` even beside a vertical toolbar. The library gallery still excludes that case.

## Where to split the page

On the simulator a side toolbar took 84 pt on one side. Dividing the remaining width in half missed the hinge by 42 pt. `ExpandedDetailLayout` reads the active `.division` reserved region in local coordinates. The artwork now [blends across the midpoint](002-inner-display-transitions.md). Controls and text stay clear of the entire region. A flat screen has no active division. Window orientation includes the safe area and excludes keyboard changes, so focusing a note cannot turn a tall page into landscape.

In book posture, actions stay with the artwork and the other side scrolls independently. In tabletop, controls and details go below the fold. The software keyboard can cover almost that entire area. When less than 200 pt remains, the same scroll view occupies the upper pane in place of the artwork. Keeping the editor mounted lets it retain focus. See `expandedDetailUsesTheWindowAndItsLocalDivision` for both side-bar positions.

## Crossing to the cover

The [native inspector](../031-iphone-duo-adaptation/005-native-inspector-adaptation.md) keeps its host identity when folding. Expansion eligibility must therefore change independently of that identity. Waiting for a host change would leave full screen over the cover. Keeping the column visible under the expansion also let UIKit try to present a compact inspector sheet while the same controller was already presenting full screen.

On Duo, `visibleInspectorPresentation` hides the column after the zoom finishes. Manual collapse restores it for the reverse zoom. On a fold the zoom source is gone, so the expansion dismisses without a reverse animation. The native inspector can then present the sheet. Any nested sheet dismisses first. Unfolding leaves the inspector open until the user expands it again. See `foldingCollapsesExpansionWithoutRetiringTheNativeInspector`.

On the iOS 27.3 Duo simulator a pending progress edit and an episode note each survived a fold. Discard remained available on the cover. Folding with Share presented returned to one detail sheet. SwiftUI sometimes logged that `glassEffect()` updated multiple times per frame on unfolding the regular inspector. The same warning reproduced on unmodified `5680c499` without expansion. The [compact glass limitation](../031-iphone-duo-adaptation/006-folded-inspector-glass-limitation.md) remains.
