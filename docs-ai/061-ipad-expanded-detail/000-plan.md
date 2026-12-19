# 061 — Expanding the iPad Inspector to Full Screen: Plan

| | |
| --- | --- |
| **Status** | Implemented ([action](001-action.md)) |
| **Anchor date** | 2026-12-18 |
| **Related** | [PR #50](https://github.com/samuelhe52/AniShelf/pull/50), [060 iPhone landscape entry detail](../060-landscape-entry-detail/000-plan.md) |

## Background

Slice 2 of the PR #50 rebuild. PR #50 added a full-screen detail on large screens as a third presentation host, chosen by a saved preference (`@AppStorage(.entryDetailFullScreenPresentation)`). That conflicts with how AniShelf picks a host: width alone chooses the sheet or the inspector (`LibraryEntryDetailHostPolicy`), and the user has no setting for it. It also let full screen close straight to the library.

## Goals

- In the iPad inspector, an Expand button shows the same entry full screen, using slice 1's artwork and panel layout.
- Full screen goes back only to the inspector. Only the inspector closes the detail.

Non-goals:
- a third host or a saved preference
- restoring full screen at launch
- an Expand button on the iPhone sheet, the Mac, pushed entries or the timeline inspector
- iPhone Duo (implemented in [062](../062-duo-entry-detail/001-action.md))

## Design

**Expansion belongs to the inspector.** `LibraryEntryInteractionState` gets a transient `expandedPresentationID` plus `expandDetail` and `collapseDetail`. Only an inspector presentation of an entry can expand. Replacing or closing the entry clears expansion. A host change that removes eligibility waits for any presented sheet or prompt to finish, then collapses. Expansion is never persisted.

**Presentation.** `LibraryView` presents the full-screen copy with `fullScreenCover`, using a zoom navigation transition from the inspector. `EntryDetailView` derives `isExpanded` from `onCollapse`. The inspector supplies `onExpand` when eligible.

**Back to the inspector.** In full screen, the toolbar shows Collapse in place of Done. Edits are not saved on collapse. They stay pending in the shared session until the inspector saves or discards them. Pulling down from the resting bar collapses the detail. When the window becomes compact, the detail collapses first and then takes the existing move to the sheet, so there is a single path for host changes.

**One live copy.** `EntryDetailSession` drives `activeSheet`, every prompt and the `ScrollPosition`. If two copies of `EntryDetailView` were live, each sheet would present twice and one `ScrollPosition` would be bound to two scroll views. So while the window is covered, the inspector draws only its page background. On collapse it builds the page again, starting at the top so the zoom has the artwork to return to.

**Initial layout.** *Replaced by the [approved revision](001-action.md#layout-revision).* Full screen always uses the panel layout: `usesPanelLayout = isLandscapePhone || isExpanded`. A wide window puts the title column beside the panel, as on the iPhone. The panel's width is capped so the cards stay readable. A tall window, as in iPad portrait, puts the title and actions above the panel; PR #50 had a portrait variant like this. The three detents, the peek and the dim from slice 1 carry over.

## Decisions

| Choice | Reason |
| --- | --- |
| An extension of the inspector, not a mode. | Width already picks the host without a setting. A third host chosen by a preference would compete with that rule, and let full screen skip the inspector. |
| Full screen has no Done; only Collapse. | It is one level above the inspector, and the inspector owns saving and closing. *(Default was: Done saves and collapses.)* |
| A compact width collapses full screen, then moves the detail to the sheet. | It reuses the tested host-change path. A cover that stayed up would outlive its inspector. |
| The inspector shows only its background under the cover. | Only one live `EntryDetailView` per session, so sheets and prompts present once. |
| *Revised below.* A tall full screen uses the panel layout with the title above. | One immersive look in both orientations. *(Default was: the portrait page at a readable width.)* |

## Validation and acceptance criteria

On the iPad simulator:
- Expand appears only in the inspector for an entry, not when pushed or in the timeline. It zooms to full screen and back.
- From full screen there is no way to close straight to the library. Collapse, and a pull-down from the handle, both return to the inspector with the same entry, still holding any unsaved edits.
- Narrowing the window while expanded collapses the detail and moves it to the sheet. Widening the window returns it to the inspector, not to full screen.
- Each sheet and prompt opened from full screen presents once.
- Wide windows cap the panel width. Tall windows use the scrolling layout in the amendment below.
- The Mac and timeline keep their existing presentation. On phones only the landscape title placement changes in this slice.

## Amendments

- **2026-12-19 — Approved layout revision.** Keep the inspector contract. Replace the half-open panel and the portrait detents above. In landscape use the [compact bar and shortcuts](../060-landscape-entry-detail/002-compact-summary.md) with the title and actions together at bottom leading. A short synopsis on a large screen gives way to the full overview when the panel opens. Use the same title placement without a synopsis on phones.
- In portrait the full-width artwork leads into one scrolling page. When two readable columns fit, keep statistics and the existing editor beside the overview, people and episodes. Start Tracking open in this column until the reader chooses otherwise. In narrower windows, use the regular section order. Verify the episode jump, keyboard, return to the inspector with pending edits, rotation and resizing.
- A separate Up Next preview, one-tap progress changes and rearranging the regular inspector were deferred. This change must not require a new episode fetch or change the shared editing controls.
- **2026-12-20** — [Pulling the artwork](002-portrait-artwork.md) keeps the page open in both orientations, preserves press and hold, and blends the portrait image into the cards.
