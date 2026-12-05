# 052.004 — Mac timeline page in the library's columns

## Context

Samuel's review of the Mac page in Release builds:

- the toolbar band above the page was empty, because the page drew its own large title
  below it, while the card column on the right had a toolbar background of its own;
- switching between All Anime and Recently Airing in the sidebar lagged, as did the
  card's `>`, which opens the entry in the library;
- clicking a row sometimes left the card unchanged;
- the selected row's highlight touched the time on its leading edge.

## Findings

Measured in a Release Lab build from screen recordings, from the click to the first
changed frame:

| Action | Before | After |
| --- | --- | --- |
| Timeline → library | 345–380 ms | 190–250 ms |
| Library → timeline | 295–315 ms | 185–195 ms (first open: ~380 ms) |
| `>` on the card | same path as timeline → library | 225–265 ms |
| Watching → All Anime, for comparison | 190–205 ms | unchanged |

- Most of the cost was AppKit, not SwiftUI. The sidebar swapped the library's
  `NavigationStack` for the timeline page, so each return rebuilt the library's
  `NSTableView` and its row heights, and added or removed the inspector column. Showing
  the inspector alone took 190–270 ms, even with "No Selection" in it.
- What remains is mostly swapping toolbar items and updating the menu bar (samples
  under `NSToolbarView layout` and `PlatformItemList`), which every sidebar switch pays.
- Missed clicks: the list's bottom content margin (viewport height − 60, so the last day
  can reach the top) stopped mouse clicks from reaching the rows on macOS. An
  accessibility press on the same row worked, and removing the margin alone fixed
  clicks. The iOS list keeps the margin.

## Change

| Choice | Reason and alternative |
| --- | --- |
| The episode card moves into the window's inspector column | Samuel's choice once the measurements showed the column change dominated. The window keeps the same columns on both pages, and the inspector toggle works on both. The alternative kept the floating card but still closed and reopened the inspector on each switch. Replaces 003's "floats beside the list at 400 pt". |
| The library page and its inspector stay mounted under the timeline, hidden (`macLibraryPageShown`); the timeline stays mounted once opened | A switch becomes a visibility change. The timeline is not mounted before its first open, so no provider request happens at launch. |
| Toolbar items of the hidden page are `.hidden`, not removed | Removing them rebuilt their AppKit item views on each switch. The toolbar search field cannot be hidden this way, so Find stays on the timeline: typing in it, ⌘F, and View As return to the library. |
| The window title is "Recently Airing" with "Next 7 Days · dates · N anime" as its subtitle, as library scopes show their counts | Samuel's choice over keeping the large title under a transparent toolbar. |
| `.inspectorColumnWidth` sits on the inspector's shared stack | Inside one of the two stacked pages, the column lost its minimum; content overflowed the 270 pt column and drew a stray line. |
| Library commands stay published on the timeline without the library's selection | Add Anime, Find, the inspector toggle, and category and metadata commands work on both pages; entry commands and Select All are off on the timeline. |
| On the Mac, a clear view after the rows replaces the bottom content margin | See Findings. |
| The selected row's highlight fits the row's height and is outset 10 pt on both sides; the day header has 6 pt below it, and the day strip's edges line up with the highlight's | A highlight outset vertically, under a header with 2 pt below it, touched the header. Rows keep their alignment with the day headers. |
| On the Mac the card takes the library inspector's layout: the poster at 96 × 144 beside the episode, the show as a link to its library entry, the progress, and a standard Mark as Watched button, then grouped boxes with the inspector's 14 pt margins | Samuel found the iOS card odd in the inspector: a small poster row on top, a full-width button, and box padding unlike the boxes around it. iOS keeps its card. |

## Refs

- `MyAnimeList/Sources/Mac/MacLibraryView.swift`
- `MyAnimeList/Sources/Mac/MacLibraryView+Actions.swift`
- `MyAnimeList/Sources/Mac/MacAiringTimelinePage.swift`
- `MyAnimeList/Sources/Mac/MacLibraryCommands.swift`
- `MyAnimeList/Sources/Views/Library/AiringTimeline/AiringTimelinePage.swift`
- `MyAnimeList/Sources/Views/Library/AiringTimeline/AiringTimelineList.swift`
- `MyAnimeList/Sources/Views/Library/AiringTimeline/AiringTimelineEpisodeCard.swift`

## Validation

- `make build` and `make build-mac` pass.
- Release Lab: the timings above; the toolbar on both pages; the inspector toggle on the
  timeline; ⌘F from the timeline opens the library.
- Debug Lab: mouse clicks select rows and update the card; no stray line in the
  inspector; the inspector keeps 400 pt on both pages; `>` shows the entry selected in
  the library with its details; Today scrolls the list; Escape on the timeline keeps the
  library's selection. The Mac card: a selected aired episode shows Mark as Watched; the show
  link opens the entry in the library, whose header lines up with the card's.
- Not checked: Light mode, a second window, and the iOS sheet (its code changed only
  behind `#if os(macOS)` and in the selected-row highlight, which iOS never draws).

## Open questions

- On three of about eight Lab launches, the day strip opened a week early (Nov 26 – Dec 2 instead
  of the week around today, Dec 6). Seen once before this change too; not investigated.
