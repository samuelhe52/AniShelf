# Airing timeline — HTML prototype

Static visual and interaction prototype for [046 — Library airing timeline](../000-plan.md).

## Open

Open `airing-timeline.html` directly in a browser. All assets are local and relative,
so `file://` works; no server is required.

The page starts on a small design board. Use the top-right controls to switch between
**iPhone / iPad / Mac** and **light / dark**. On iPhone/iPad, click the calendar button
in the app's top-right toolbar. On Mac, select **最近播出** in the sidebar; it sits
immediately after **资料库** and replaces the library main page with the timeline page.

## Query parameters

The prototype is also usable as a screenshot surface:

| Parameter | Values | Purpose |
| --- | --- | --- |
| `platform` | `iphone`, `ipad`, `mac` | Selects the device frame and panel width. |
| `theme` | `light`, `dark` | Appearance. |
| `macview` | `library`, `timeline` | Mac starting destination. The app itself defaults to **资料库**; `timeline` is useful for screenshots. |
| `open` | `ojiisan`, `kimi` | Pre-opens a specific iPhone/iPad next-episode card. `ojiisan` shows localized TMDB content; `kimi` shows the original-language fallback. |
| `history` | `3`, `7` | Pre-enables history for 3 or 7 days (default is off). |
| `historyscroll` | `1` | Starts the visible list at the history section instead of today. |
| `settings` | `1` | Opens the timeline settings popover. |
| `closed` | `1` | iPhone/iPad: starts with the timeline panel closed. |
| `capture` | `1` | Hides the board chrome and renders the app on a fixed canvas for screenshots. |

Example:

```sh
open "preview/airing-timeline.html?platform=iphone&theme=light&open=ojiisan"
```

## Interactions

- iPhone/iPad calendar button: open or close the panel; close button, `Esc`, or the
  scrim dismisses it.
- Mac sidebar: **资料库** and **最近播出** switch the main page. The timeline tab is
  after **资料库** and the Mac top-right button is intentionally absent.
- Week strip: jump to a day in the next seven days.
- iPhone/iPad row with a chevron: expand or collapse its next-episode card.
- Mac row: selects it and updates the right-hand next-episode detail card.
- Bell pill: opt a show in or out of reminders. The list bell, week dot, header count,
  and footer count update together.
- Gear: open **时间表设置**. Enable history, then choose 前 3 天 or 前 7 天. The header
  chip jumps between “前 N 天历史” and “回到今天” while scrolling.
- Rows without a card show a short toast explaining the available data.

## Data and assets

Schedule data and synopses are **illustrative**, not fetched live. Real posters and
stills live in `../assets/` and stand in for library and TMDB imagery. The design
assumes TMDB provides episode content and TVmaze (when mapped) provides the exact
`airstamp`; see the plan for the fallback rules.

## Screenshots

The `../assets/preview-*.png` files were captured with headless Chrome on a fixed
canvas and cropped to the device screen:

- `preview-iphone-entry.png` — 1170 × 2532; library with the top-right entry.
- `preview-iphone-light.png` — 1170 × 2532; localized next-episode card.
- `preview-iphone-fallback.png` — 1170 × 2532; original-language fallback.
- `preview-iphone-history.png` — 1170 × 2532; history enabled and scrolled above today.
- `preview-iphone-dark.png` — 1170 × 2532; dark appearance.
- `preview-ipad-light.png` — 2048 × 1536; anchored popover, no scrim.
- `preview-mac-library.png` — 2360 × 1520; library with **最近播出** after
  **资料库** in the sidebar.
- `preview-mac-timeline.png` — 2360 × 1520; dedicated main-page timeline.
- `preview-mac-history.png` — 2360 × 1520; history scrolled above today.
- `preview-mac-settings.png` — 2360 × 1520; timeline settings with the history switch.
- `preview-board.png` — 2583 × 1350; design board overview.

These are design artifacts, not production screenshots.
