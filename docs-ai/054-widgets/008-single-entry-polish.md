# 054.008 — Single-entry widget polish

## Context

Samuel, after using the widgets on a device: in widgets that show one entry, the
"Up Next" and "From Your Shelf" headings tell the user nothing and cost space; give it
to the artwork, edge to edge. References were Apple TV's widgets (artwork band with text
below in small and large, full-bleed artwork in medium). Review rounds then asked for
smaller type in the large widget, artwork that continues under the text instead of a
white band, list widgets that don't leave an empty strip at the bottom, more room under
list headings, and a configurable rotation for From Your Shelf.

## Change

- **Headings.** Single-entry layouts (Up Next small, Continue Watching small, From Your
  Shelf at every size) have none. List widgets and empty states keep theirs.
- **Backdrops.** Snapshots carry an optional downsampled TMDb backdrop for the rows that
  carry a full poster; the band falls back to the poster when there is none.
- **Artwork.** Full-color small widgets use one full-bleed image. The title can wrap
  to two lines without changing the crop or moving the metadata. A gradual dark scrim
  starts higher when the title wraps. Medium From Your Shelf is also full-bleed.
  Large From Your Shelf keeps the artwork band and an app-language synopsis (up to
  400 characters in the snapshot, three visible lines at standard text sizes).
- **Large artwork extension.** In full color the art stays sharp until just above the
  text, then fades into a blurred reflection. A wider crop than full bleed preserves
  more of the scene. `backgroundExtensionEffect()` shows WidgetKit's unsupported-view
  placeholder, so the reflection uses a quarter-size blur.
  Tinted, clear and StandBy keep their separate layouts without text over artwork.
- **Lists.** `WidgetRowStack` shows as many rows as fit; when no further row fits it
  spreads the leftover height between rows (at most 8 pt per gap) and centers the rest.
  Medium lists sit 4 pt closer to the top and bottom edges so three Japanese two-line
  rows still fit with a clear gap under the heading.
- **Rotation.** From Your Shelf has a Rotation option (30 minutes to daily, hourly by
  default). It is widget-side only: rotation counts from the page's first hour, and the
  app still rolls the 24-title page daily, so a daily rotation shows the first pick of
  each new page.

Key files: `AniShelfWidgets/WidgetComponents.swift`, `AniShelfWidgets/LibraryWidgetViews.swift`,
`AniShelfWidgets/UpNextWidgetView.swift`, `AniShelfWidgets/LibraryWidgets.swift`,
`MyAnimeList/Sources/Widgets/LibraryWidgetPublisher.swift`,
`MyAnimeList/Sources/Widgets/FromYourShelfConfiguration.swift`.

## Validation

- iPhone 18 Pro simulator (iOS 27.2), Japanese, light and dark: every Home Screen
  placement. Codex's earlier rounds also covered tinted and AX5 for the band layouts.
- `UpNextWidgetTests` and `LibraryWidgetTests` passed; `make build-mac` passed.
- Not verified: tinted and clear with the extension in place, StandBy, a device.
