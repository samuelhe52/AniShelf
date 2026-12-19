# 061 — Expanding the iPad inspector to full screen

## Outcome on 2026-12-20

Expand zooms from the selected library entry. Collapse and a downward pull from the resting landscape bar return to the same inspector. [Pulling the portrait artwork](002-portrait-artwork.md) stretches it within the page. Only the inspector saves or discards edits. The session survives rotation and the round trip. Expansion ends when the entry changes or the window needs the compact sheet.

The cover and inspector share an `EntryDetailSession`. Removing the inspector page on the cover’s SwiftUI `onAppear` left the zoom with a blank source. The inspector’s own `onDisappear` can be absent. `ExpansionAppearance` waits for UIKit’s `viewDidAppear` before retiring that page, leaving one presenter for sheets and prompts. On the way out, host migration waits for the cover’s dismissal callback. A pending sheet or prompt also delays migration. See `compactMigrationWaitsForExpandedCoverAndDoesNotReexpand`.

## Layout revision

Landscape reuses the [compact bar](../060-landscape-entry-detail/002-compact-summary.md) and full panel. Grouping the logo, metadata and actions at bottom leading leaves the top of the artwork visible. A short synopsis uses the existing overview and disappears when the panel opens. The bar and editor have the same destinations and editing behavior as on the phone.

In portrait the proposed three stops made the reader raise a panel before reaching content that already fit. The artwork now scrolls with the page. At widths of 800 pt or more, unless using an accessibility text size, statistics and the editor sit beside the reference sections. Tracking starts open only in that column. An explicit disclosure choice follows the session. Narrower pages keep the standard order. There is no new way to advance progress and no additional episode request.

## Evidence

On the 13-inch iPad simulator the first version stretched the notes section to the full episode list height. Giving the editor its intrinsic height lets it follow the visible scroll bounds. As the keyboard shortens those bounds, the top can scroll away to keep notes visible. Only the artwork extends behind navigation, since ignoring the top inset on the whole page put the Episodes target under the title.

A short reference column could stretch the cast card to match the editor while the episode list was loading. Giving both columns their intrinsic height removed the empty area. The portrait artwork keeps a 16:9 minimum and can grow to fit accessible text. Statistics use full-width rows at accessibility sizes because scaling the three tiles left labels truncated in narrow panels. This applies to the shared iOS stats without changing their order or actions.

The episode jump, progress control and notes editor worked together after scrolling. A movie runtime opened Overview. A draft note and progress edit survived rotation and collapse, then the inspector discarded them. Share presented once. Resizing the expanded window from 821 to 715 pt switched from two columns to one. At compact width the same entry appeared in a sheet and returned to the inspector on widening.
