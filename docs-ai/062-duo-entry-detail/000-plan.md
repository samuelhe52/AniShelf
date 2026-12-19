# 062 — Entry detail on iPhone Duo

| | |
| --- | --- |
| **Status** | Implemented ([action](001-action.md)) |
| **Anchor date** | 2026-12-20 |
| **Related** | [Native inspector adaptation](../031-iphone-duo-adaptation/005-native-inspector-adaptation.md), [landscape detail](../060-landscape-entry-detail/002-compact-summary.md), [expanded inspector](../061-ipad-expanded-detail/001-action.md), [PR #50](https://github.com/samuelhe52/AniShelf/pull/50) |

## Goals

Let a library entry expand from a regular-width Duo inspector. Keep the editor, save and discard behavior, and native cover adaptation. Avoid changes to the gallery, timeline presentation, entry data and the user’s tap preference.

## Design

On the open inner display, use the wide artwork and compact summary in landscape. In portrait use a scrolling hero followed by the standard single column. Keep the title and metadata near the lower leading edge of the artwork. Leave room for the system bar on either edge.

When the user bends the inner display, give the details a permanent scrolling area. With a vertical fold, put artwork and actions on the leading side and details on the other. With a horizontal fold, keep artwork above and the actions, optional summary shortcut and details below. Use the system’s active division in the view’s coordinates. A split at half the available content width can miss the hinge when a toolbar takes space on only one side.

At compact width, exit the expansion and let the existing inspector adapt. The cover gets the regular sheet in portrait and the phone bar in landscape. Unfolding returns to the inspector without reopening the expansion. Preserve the [native glass limitation](../031-iphone-duo-adaptation/006-folded-inspector-glass-limitation.md).

## Validation

Exercise both orientations on the open inner display, a partial fold and the cover. Check separation at the fold, scrolling, keyboard placement, shortcut destinations and a pending edit across a fold and unfold. Check a launch on the inner display and a cover-first launch. Keep the ordinary iPhone simulator out of this validation until iPad and Duo are complete.

## Amendments

- **2026-12-20** — [Blending the artwork and unfolding](002-inner-display-transitions.md) covers the image edge, the two inner-display transitions and scrolled content.
