# 052.003 — Timeline and episode card review

| Field | Value |
| --- | --- |
| Status | Implemented; iPad layout unchecked |
| Date | 2026-12-05 |
| Origin | Samuel's review of the 002 build: the refresh spinner restarted, Today and Close shared the leading slot, the episode card's layout read as cluttered, and the Mac page did not use the window's width (he sent a design prototype) |

## Decisions

| Choice | Reason and alternative |
| --- | --- |
| Today moves to the bottom toolbar, at the trailing end, and stays there (now in the centre, and Close is gone: [005](005-ios-view-style.md)) | Samuel first chose a glass button over the list, shown only while today was off screen; he then found it hard to discover. A system bottom-bar item is always in the same place, as in Calendar. Close stays alone at leading. |
| The episode still leads the card when TMDb has one; the series row then drops its poster | Samuel's choice of the three options. A poster and a still together competed. The alternatives were the still only after airing, or no still. |
| The card order is series row, episode name, a block with the time and the reminder, synopsis, then the watched button | The episode is the subject, so its name is the largest text (title3, title2 when wide: TMDb names can join several titles). Time and reminder are both about when. |
| The reminder is a row that opens the entry page's reminder menu (`EntryDetailAiringReminderMenuItems`) | The toggle looked like a per-episode setting and had no timing. A reminder belongs to the show, so aired episodes offer it too. |
| The full synopsis shows | The two-line limit came from the inline card in PR #33; the sheet scrolls. |
| The watched action uses `EntryEpisodeProgressButtonStyle`, accent in both states; no button once a later episode is watched | It matches the entry page's progress buttons. A grey "Watched" read as disabled. |
| "N behind" shows only once the episode has aired | Before that, the card cannot tell whether the previous episode has aired. |
| TMDb placeholder names ("Episode 10", "第 10 集", "第10話") count as no name | They repeated the episode number. |
| The time column is as wide as the locale's widest time; the strip shows day numbers only; the first day fully in the strip names the month | "11:30 PM" did not fit 61 pt; the day format adds "日" in Chinese and Japanese; a strip scrolled mid-month showed no month. |

## Mac

> The large title and the floating card were replaced on 2026-12-06; see
> [004-mac-inspector-page.md](004-mac-inspector-page.md).

| Choice | Reason and alternative |
| --- | --- |
| The page draws a large title with "Next 7 Days · date range · N anime"; the toolbar title goes | Taken from Samuel's prototype. Without the toolbar title, Today and Refresh need a flexible `ToolbarSpacer` to stay trailing. |
| A week fills the day strip (`containerRelativeFrame(count: 7)`), snapping by day; today's number is accent | The 42 pt cells left most of a wide strip empty. |
| Day sections are split by dividers and show their episode count; rows use a larger poster and type | The rows had the iPhone's sizes in a column three times wider. |
| The episode card floats beside the list at 400 pt, as tall as its content | The prototype's layout. The card is the iOS card; it does not get a Mac variant. |
| Rows of a show with a reminder show a bell, on both platforms | From the prototype; the list did not say which shows notify. |

Left out from the prototype: an "airing now" state and the source line (TVMaze / TMDb),
which need data the timeline does not keep.

## Scrolling and loading

The list starts at yesterday. Earlier days come in only when the reader asks: a
"Show Earlier Days" row at the top adds two weeks at a time, and tapping a past day
in the strip adds the days from a week before it. Their TVMaze times load first.

Why: a SwiftUI scroll view keeps its place through a change above the top only
when the change is not animated. With 90 days above today, rows landing or moving
up there while times loaded made the list jump, and the workarounds (a two-step
store update, timed reveals, corrective scrolls) each caused new jumps. One of them
could list an episode twice or drop it. With nothing above the top while the
schedule loads, every update animates.

- The store publishes one complete schedule per batch, animated after the first.
- The list is one lazy sequence of day headers and episode rows. A row keeps its
  episode ID when its time moves it to another day. The space that lets the last
  day reach the top is a content margin, not part of the last day.
- Adding earlier days is a short fade: the list fades out, takes the days and moves
  to them unseen, then fades in. An animated scroll in the same frame as the insert
  moved the list anyway. All 90 days at once stalled about 150 ms, hence two-week
  pages.
- Row time, caption and dot change in place, by opacity, not by insert and remove.
- The day at the top of the list lives in its own observable object, read only by
  the strip and the TVMaze loader. As page state, each day crossed while scrolling
  rebuilt the page and every day section, dropping frames.
- Rows read their library entry from a dictionary the page builds once, not through
  the repository: that was a SwiftData fetch per row on each update.
- The strip highlights the day at the top of the list and moves only when that day
  leaves it, a week at a time.
- The load-error notice floats over the list, so it no longer pushes rows down. A
  cancelled request is not a failure: pull to refresh's task can be cancelled when
  the control ends, and every pull showed the notice.

Left as is: once earlier days are showing, TVMaze times arriving for days above the
top can still move the list.

## Validation

iPhone 18 Pro simulator in English (24- and 12-hour), Japanese and Chinese: first load
from an empty cache, a language switch with cached rows, the Refresh spinner, Today,
cards for upcoming, expected and aired episodes, the reminder menu, and marking an
episode watched. AniShelf Lab in English and Chinese: the header, strip, sections, cards
with and without a still, and the toolbar. Scrolling and loading: the simulator library
with Samuel's 9 added shows removed and re-added (empty cache, then only the old shows
cached), recorded and compared frame by frame; Lab with wheel scrolling.
The yesterday-first list, in a Release simulator build at 60 fps: an empty-cache open,
"Show Earlier Days", a strip tap on a past day, and injected schedule updates (an
episode added to yesterday, moved into hidden history, and moved into Today). Not yet
run on the Mac or an iPhone.
