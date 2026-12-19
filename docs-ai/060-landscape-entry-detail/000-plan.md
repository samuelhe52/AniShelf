# 060 — iPhone Landscape Entry Detail: Plan

| | |
| --- | --- |
| **Status** | Implemented ([original action](001-action.md), [compact summary](002-compact-summary.md)) |
| **Anchor date** | 2026-12-18 |
| **Related** | [PR #50](https://github.com/samuelhe52/AniShelf/pull/50), [PR #54](https://github.com/samuelhe52/AniShelf/pull/54), [Immersive Gallery](../057-immersive-gallery/000-plan.md), [Duo](../031-iphone-duo-adaptation/000-plan.md) |

## Background

PR #50 adds immersive entry detail for iPhone landscape, large screens and folded iPhone Duo. We are splitting it into three slices and rebuilding them ourselves, using the PR as a reference. This entry covers slice 1, iPhone landscape. Presentation hosts and preferences stay as they are.

A first port of the PR was discarded before review. Its panel looked like a sheet but didn't behave like one. A grabber drawn over a mask that grew as you scrolled could not be dragged. The page also re-rendered on every scroll frame, and a `GeometryReader` with hard-coded breakpoints left the leading column narrower than the space it had. The contributor also reported that [a gap grows](https://github.com/samuelhe52/AniShelf/pull/50#issuecomment-7800378390) above the panel after repeated pulls to the top.

## Goals

- In landscape on a phone, the detail shows full-bleed artwork. A leading column holds the title, metadata and quick actions. A panel on the trailing side holds the existing detail sections.
- The panel behaves like a sheet: it rests collapsed or expanded, dragging and scrolling hand off within one gesture, and its grabber works.
- Edit requests, Jump to Episodes, the notes caret, sheets and prompts behave as they do in portrait.

Non-goals: large-screen full-screen detail (slice 2), Duo layouts (implemented in [062](../062-duo-entry-detail/001-action.md)), PR #50's branded background artwork (deferred to a later round), and the long press that hides the panel (added during implementation; see the [action log](001-action.md)).

## Design

The first implementation opened halfway. The [compact summary](002-compact-summary.md) replaces that middle stop with a bar aligned to the quick actions.

**Original layout rule.** *Superseded for entry detail by [062](../062-duo-entry-detail/001-action.md).* `LibraryView` already has a private `isLandscapePhone` rule: a phone at compact height, with no vertical toolbar. It moves to one read-only computed `EnvironmentValues.isLandscapePhone`, which `LibraryView` and `EntryDetailView` both read. A view that reads a computed environment value re-renders only when the result changes. This avoids `@Environment(\.self)` on `EntryDetailView`.

**One page, two layouts.** `EntryDetailView.page` keeps one `ScrollViewReader`, one `entryDetailReveal` action, the editing-request task and every sheet and prompt. Only the reader's content switches between the portrait `ScrollView` and `EntryDetailLandscapePage`. The detail stays in its existing sheet host.

**Leading column.** The title block moves out of `EntryDetailHeroSection` into a shared `EntryDetailTitleBlock(alignment:)`, which the hero uses centered and landscape uses leading. Metadata is white text over a localized gradient behind the title. When a shortcut shows the runtime or episode count, the title omits that item. The column fills the width the panel leaves. The [title placement revision](003-title-placement.md) moves the title down to the actions. The panel takes half the width through `containerRelativeFrame`. No `GeometryReader` is used.

**Original panel motion.** *Superseded by [002](002-compact-summary.md).* The panel is one `ScrollView`. A fixed spacer one collapsed-fraction tall sits above the details, and a custom `ScrollTargetBehavior` snaps any resting offset above that point to either collapsed (0) or expanded (the spacer height), depending on velocity and position. Beyond the expanded position, scrolling is free. Because it's one scroll view, a single drag can expand the panel and keep scrolling its content. The behavior reads the height from `TargetContext.containerSize`. The grabber is a pinned section header and a real button: tap and VoiceOver toggle the panel through `ScrollPosition`. The glass background and its top edge stay at `max(spacer − offset, 0)`.

**Gap bug.** The spacer and the content insets never change in response to scrolling. *Inference:* the gap in PR #50 came from changing insets in response to the offset they were measuring. We have not confirmed this.

**Per-frame work.** The scroll offset goes into a small `@Observable` that the panel owns. The glass and the backdrop dim follow the panel. The summary and cards also crossfade during the first part of the drag. `EntryDetailView` passes the title, actions and details in as built views, so moving the panel doesn't re-run its body.

**Rotation.** Neither layout keeps the other's scroll position. Switching to portrait lands at the top; switching to landscape opens the panel collapsed. That way the artwork is on screen on both sides of the switch, and it morphs between the landscape backdrop and the portrait hero with a matched-geometry transition. One `@Namespace` owned by `EntryDetailView` spans the switch. *Superseded: the morph was replaced by a quick fade; see the [action log](001-action.md).*

## Decisions

| Choice | Reason |
| --- | --- |
| One scroll view with two snap points, not a drag gesture plus an inner scroll view. | SwiftUI can't hand one drag from a gesture to a scroll view, so the user would have to lift their finger at full expansion. A UIKit pan container would hand off natively but adds more code for us to own. |
| A custom panel, not a nested sheet. | At compact height iPhone sheets open at full height, which loses the collapsed state. A sheet would also block the actions behind it and separate the sections from the page's `ScrollViewReader` and its prompts. |
| Pulling down on the collapsed panel closes the detail. | This matches portrait. Unsaved changes still ask before closing. |
| Rotation resets the scroll position: portrait opens at the top, and landscape opens collapsed. | The artwork has to be visible in both layouts to morph from one to the other. That matters more than keeping the reader's place. An earlier version of this plan kept the section the reader saw, using a scroll ID per section. |
| Metadata uses the portrait hero's scrim, not a glass pill. | One visual language across orientations. In the discarded port, light glass over bright artwork read poorly. |

## Validation and acceptance criteria

On an iPhone simulator in landscape:

- One continuous drag from collapsed expands the panel and then scrolls the content. Pulling down at the top collapses it. Releasing between positions snaps to the nearer one or follows the flick.
- The middle of the bar and Details open the first card. The progress or count button opens Tracking with its controls visible, even after folding that section. Movie runtime opens Overview. Tapping the grabber collapses the panel. All expose accessible actions.
- Repeated pull-to-top cycles leave no growing gap above the first card.
- Edit, Jump to Episodes and the notes caret reveal their targets, expanding the panel when needed.
- Rotating either way, from any scroll position, lands portrait at the top and landscape collapsed. Check the fade with a frame sequence.
- Pulling down on the collapsed panel closes the detail, or asks first when there are unsaved changes.
- Portrait, iPad and Mac look and behave as before.
- New grabber strings have `ja` and `zh-Hans` translations.

## Amendments

- 2026-12-19 — [Open on a compact summary and move directly to the full panel](002-compact-summary.md).
- 2026-12-20 — [Group the landscape title with the actions](003-title-placement.md).
