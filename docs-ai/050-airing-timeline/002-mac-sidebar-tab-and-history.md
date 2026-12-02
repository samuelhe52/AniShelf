# 050.002 — Mac sidebar tab and optional history

## Context

The first prototype put the timeline behind a top-right toolbar button on every
platform. The maintainer asked for two changes:

1. On Mac, do not use the top-right popover. Put **最近播出** in the sidebar after
   **资料库**; selecting it should replace the library main page with the timeline page.
2. Allow the user to scroll up to recent past airings. The visible range is the previous
   3 days or 7 days, and a setting can turn this history on or off.

## Change

- Mac now has a dedicated timeline destination:
  - Sidebar order is **资料库**, then **最近播出**, then the status/category filters.
  - The Mac top-right calendar button and popover are removed.
  - Selecting **最近播出** hides the library grid and shows a two-column timeline page:
    a scrollable day list with the 7-day strip on the left, and a larger next-episode
    detail card on the right. Selecting **资料库** returns to the library.
  - The page header carries the history chip, timeline settings, and manage-reminders.
- iPhone/iPad keep the top-right anchored panel, now with a settings gear.
- History is opt-in:
  - Timeline settings has a “显示历史播出” switch and a 前 3 天 / 前 7 天 range.
  - Historical days are inserted above today. The list still opens at today; scrolling
    up reveals history.
  - The header chip reads “前 N 天历史” at today and “回到今天” while in history.
  - Past rows show 已播出, are visually muted, and have no reminder action.
  - The header date range expands to the history start date.
- The prototype defaults history to **off**. A `history=3|7` query parameter is used
  only for screenshots.

## Refs

- Prototype: [`preview/airing-timeline.html`](preview/airing-timeline.html),
  [`preview/airing-timeline.css`](preview/airing-timeline.css),
  [`preview/airing-timeline.js`](preview/airing-timeline.js).
- Preview instructions and screenshot list: [`preview/README.md`](preview/README.md).
- No production Swift files were changed.

## Current state

The Mac timeline is a page-replacement destination, not a popover. The sidebar tab
order and the history setting are reviewable in the HTML prototype. The production
implementation still needs the aggregate schedule coordinator and TMDb episode-content
fetching described in the plan.
