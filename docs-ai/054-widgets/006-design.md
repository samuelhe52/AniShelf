# 054.006 — Slice 5: design review and refinement

## Context

Slice 5 of the [plan](000-plan.md), added by Samuel: "make sure the widgets look legit."
A separate Codex reviewer compared every widget and family with Apple's own widgets and
the widget HIG on the booted iPhone simulator, in three languages, four appearances and
two text sizes. A Codex executor fixed its nine findings and slice 4's three carry-overs
([005](005-interactions.md)). Claude Code checked the before/after screenshots, and the
code went through four review rounds, the cap.

## Change

| Finding or carry-over | Result |
| --- | --- |
| Large text broke the hierarchy (fixed 14 pt titles beside growing metadata) | All text uses Dynamic Type text styles. Each family has an accessibility-size layout: fewer complete rows, posters and headings dropped where they cost the title, countdown and behind count kept when they fit. |
| Library gallery previews showed rule characters and empty boxes | The gallery shows the user's own snapshot when one exists; otherwise fictional, localized sample titles with drawn artwork (no real posters or titles bundled). `placeholder(in:)` uses redacted shapes. |
| `氷菓` rendered as a bare ellipsis in From Your Shelf (Japanese) | The cause was typesetting language: with automatic or English typesetting the same width truncated, with explicit Japanese it fit. Widget text sets its typesetting language from AniShelf's preferred localization. |
| From Your Shelf left half the widget or two bands empty | The poster is the subject at every size; large adds status and year in a top-aligned column. Poster corner radius scales with poster size. |
| Continue Watching's Lock Screen +1 squeezed the title | The title gets two full-width lines; +1 sits beside the progress line. |
| Accented mode made metadata faint | Progress and time metadata use the primary style in accented mode; the +1 capsule is quieter. Images stay `accentedDesaturated`. |
| +1 could look like a missed tap | Row and poster identity stay stable through an increment; the progress label has a numeric content transition. |
| Empty states lacked a recovery cue; "Nothing scheduled in the known range" was internal phrasing | Each state names its recovery ("Edit Widget to change filters", "Open AniShelf to update"). The circular accessory tells a known zero from an unavailable count. |
| The Control Center glyph read as Calendar | It uses the app's calendar-with-clock Timeline glyph. |
| Progress text built from fragments ("視聴 7 /12") | Whole localized format strings; the transition applies to the whole label. |
| Carry-over: protected sync awaited widgets before its token commit and export | Publishing runs after both. A revision whose publish was cancelled stays pending, and the next sync publishes it without another edit. |
| Carry-over: Open Timeline left a workflow sheet in front | The widget route dismisses an open workflow sheet. |
| Carry-over: rotation started late after a slow rollover | The new page's rotation starts at the hour it is published. |

Review rounds also fixed: Continue Watching rows fit the widget height (compact iPad), the
tracked season stays visible in compact layouts, a sync test no longer touches the host
app's dirty queue, and the shelf year is read in the calendar TMDb decodes dates in.

Key files: `AniShelfWidgets/WidgetComponents.swift`, `AniShelfWidgets/WidgetSamples.swift`,
`AniShelfWidgets/LibraryWidgetViews.swift`, `AniShelfWidgets/UpNextWidgetView.swift`,
`MyAnimeList/Sources/ViewModels/Library/LibrarySyncCoordinator+Pipeline.swift`.

## Validation

- Codex, on the booted iPhone 18 Pro simulator (iOS 27.2): all nine Home Screen
  placements in English, Japanese and Simplified Chinese; light, dark, tinted and clear;
  default and AX5 text; the Lock Screen accessories; all nine gallery cards with library
  and sample data; the empty states; the control with a sheet open; two +1 taps.
- Claude Code: reviewed the before/after screenshots; `UpNextWidgetTests`,
  `LibraryWidgetTests`, `LibrarySyncCoordinatorTests`, `LibrarySyncNotificationBridgeTests`
  and `LibraryEntryInteractionStateTests` (158 tests) passed; `make build-mac` passed.
- Not verified: the +1 number animation (SpringBoard showed the new value only on a later
  render), StandBy and its night mode, compact iPad sizes, privacy redaction on an
  installed widget.

## Follow-ups

- Samuel: judge `accentedDesaturated` on a device. The reviewer found tinted and clear
  modes wash covers into similar silhouettes, hurting From Your Shelf most. Kept because
  it was Samuel's default and Apple's media widgets also tint artwork.
- Review round 4, unreviewed and not fixed: if a bootstrap export fails and the
  background task expires while widgets publish, the catch rethrows the export error
  without rechecking cancellation, so the bootstrap is recorded as failed instead of
  reset, and the next launch may not retry it automatically. Likely a one-line
  `checkCancellation()` before rethrowing.
- Review round 4, deferred: the shelf year is derived from the stored instant at publish
  time, so a January 1 release fetched in Tokyo can show the previous year after travel
  west. Same root as slice 2's time-zone follow-up: TMDb date-only values are stored in
  the fetch-time zone.
