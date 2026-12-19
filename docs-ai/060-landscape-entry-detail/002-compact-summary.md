# 060.002 — Compact landscape summary

## Decision on 2026-12-19

[PR #50](https://github.com/samuelhe52/AniShelf/pull/50) put artwork and details side by side. [PR #54](https://github.com/samuelhe52/AniShelf/pull/54) aligned a closed bar with the quick actions. The [first local implementation](001-action.md) opened halfway, showing ratings and production over the artwork. Keep the bar placement and the app’s single scroll view. Ratings and production now take a tap or drag to reach.

**Details owns the middle of the bar.** The first shortcut took 292 of 375 pt in a Japanese example. Tapping empty space sent the reader deep into Episodes. Give the shortcut only its label and padding. The divider, space beside it, Details and the chevron open the first card. Once open, only the grabber stays pinned. The section itself supplies the Episodes heading.

| Leading shortcut | Destination |
| --- | --- |
| Progress ring and ratio, or last watched episode if the total is unknown | Expanded Tracking |
| Episode count alone | Expanded Tracking, including watch status and notes even if episode progress is off |
| Movie runtime | Overview |
| No usable length or progress | Details fills the bar |

`LandscapeSummary` uses the Gallery’s `EpisodeProgressDisplay`. Its count may span several seasons. Tapping it leaves season selection to the editor and needs no episode fetch. The Episodes stat still jumps to the list when one exists. The title omits the length only when the bar carries it. A compact ratio keeps the shortcut small. At large text sizes remove the spaces before scaling the digits. Its accessibility label includes the unit and the hint names Tracking.

The existing Edit action scrolls to the score card. The stars take enough space to push the progress stepper below the fold. For the shortcut, expand the same disclosure through `isEditingDetails` and scroll to `trackingSection` in one tap. Both scoring layouts keep that anchor on the disclosure even while it is closed. This avoids a delayed second scroll and leaves save, discard and the user’s tracking preferences alone.

## Motion and layout

- `EntryDetailLandscapePanel` keeps the spacer and scroll margin independent of the drag. One gesture can expand and continue scrolling. Release velocity feeds the existing spring. A pull from inside the panel can collapse it. Only a separate pull from the bar requests dismissal through the usual discard check.
- `PanelOffset` feeds the glass and the trailing dim. Only the first 72 pt of travel affect the summary and card opacity. Cap the fade at the available travel. With the software keyboard open, 16 pt was enough to reach full expansion on the test phone. A fixed 72 pt fade left the note editor unable to keep focus.
- Disable automatic offset adjustments while collapsed. Otherwise resizing text after a deep jump can pull the panel back to an offscreen episode. Returning from deep in a list fades the rows, resets to the start and shrinks the glass. Scrolling past every intervening row can start artwork loads.
- At the largest text size two 291 pt date pickers forced a 315 pt column to 672 pt, changing the lazy list’s row heights. `AnimeEntryDatePickers` now stacks them when the pair cannot fit. At standard size they stay side by side.

## Cost of opening Tracking

The first version selected the next unwatched row. On a Release fixture with 61 of 250 episodes watched, positioning episode 62 after the panel opened cost 148 ms of late main-thread time on the first jump and 104 ms on the repeat. It also required handling delayed season loads, paging, cancellation and missing rows. The Tracking shortcut removes that work.

Expanding Tracking has a different cost. Building the entire editor includes the episode note chips below the fold. Making the whole editor lazy caused a pause during the lift. Waiting until the scroll settled to build Notes still blocked the main thread then. Instead, use a `LazyHStack` for the chips in `EntryNotesSection`. Give `ForEach` the same `EntryNoteScope` IDs as the reader so a jump can reach an offscreen chip. Keep the entry validity checks because the chip scroller can outlive the detail page.

Temporary instrumentation on the same iPhone simulator fixture showed four distinct episode chips built at first expansion, down from 63. In four trials after manually folding Tracking, tap to the animating scroll phase took 100–115 ms with the lazy row and 146–157 ms with the eager one. Reopening a panel whose Tracking section was already expanded took 2–3 ms to start. First expansion after a fresh launch still took 262–399 ms in two lazy runs. Simulator load and diagnostic logging affect these times. Device frame rate requires separate measurement on hardware.

## Evidence

On the iPhone 18 Pro simulator, Details got 277 of 375 pt for 2 / 19 and 258 pt for 61 / 250. The latter previously got 103 pt. The middle opened the first card even at the largest text size. Dragging from either side scrolled the panel. The Episodes stat showed a single Episodes heading and was inactive for an entry with no list.

Tapping progress placed the Tracking heading below the grabber with the status picker and stepper visible at standard size. Incrementing to 62 updated the bar. Discard restored 61 in Gallery. With scoring and episode progress disabled, tapping the count still revealed status, dates and notes. A film’s runtime opened Overview.

The notes check selected a new E62 chip from a row starting at E249, then selected E249 from All. Both chips scrolled into view. In portrait, swiping from E62 to E61 updated the editor and chip together. Rotating back to landscape restored the bar.

The uninstrumented Release simulator build, 51 selected app tests, 25 filtered DataProvider tests, native macOS build, string catalog and formatting checks passed. Physical hardware, spoken VoiceOver, iPad and Mac runtime behavior were outside these checks.
