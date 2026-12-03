# Main-detail episode sheet

The entry detail page now opens an episode as a native full-height sheet instead of
an anchored popover. Tapping an episode row opens it; the row's swipe actions still
provide the separate note editor shortcut.

The sheet mirrors the Recently Airing episode detail:

- Native large sheet with a drag indicator, a centered glass title bar, and Done
  as a liquid-glass action. The title bar is a scroll safe-area bar: the episode
  card slides underneath it and iOS applies its progressive top-edge blur while
  scrolling.
- 16:9 full-resolution episode still, episode title, series name, air date,
  `SxxExx`, overview, and the same translation control used by the timeline.
  The title bar and the card share the same 16-point content edge, with generous
  vertical space between them.
- The episode note follows the card directly. Its draft is saved when Done is
  tapped or the sheet is dismissed, using the same `EpisodeNoteAnchor` and
  `EntryDetailSession` path as the main page, so the notes stay in sync.
- Production staff and guest cast are plain text outside the glass card and are
  collapsed by default below the note, so long credit lists never push the note
  field out of reach.

The translation model is built from the episode detail's title and overview. It uses
the entry's original language as the source so the original and translated title and
synopsis can be shown together.

## Large-screen layout

On iPad both the entry-detail sheet and the timeline episode-detail sheet use a
page-sized, large-detent presentation with a 620-point content column. The episode
card switches to the same wide layout used by the timeline: a 260-point 16:9 still
on the left, metadata and translation on the right, and the synopsis across the
full card below. The top bar and the card share the same content edges.

Top-bar controls are 64 × 36 on iPhone and 88 × 46 on regular-width iPad sheets.

## Language-aware translation and episode rows

The entry-detail sheet fetches the original-language episode details when the display
language differs and compares the two responses. It marks each field as target or
original language independently, so the Translate button only appears when at least
one field still lacks system-language content. The same merge fills a missing
synopsis from the original language instead of showing "No overview".

The season episode rows can render the TMDb episode overview beneath the date (two
lines). This is controlled by **Settings → Tracking → Show Episode Synopsis** and is
off by default, so the compact list and its note presentation stay unchanged unless
the user opts in.

## In-place presentation

The preview is owned by the entry-detail page instead of each episode row. The row
only sends a selection to the detail session; the page overlays the preview card and
uses a single measured page-width binding. This removes a second modal presentation
that could conflict with the library's inspector-to-sheet migration while a Stage
Manager window is being resized. The card width switches between compact and wide
layouts live, without dismissing the preview.
