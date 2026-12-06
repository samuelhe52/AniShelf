# 052.006 — The episode card in the detail host, and entry detail pushed from it

## Context

`4a009ceb` put the iPad episode card in the library's inspector column at regular width
and kept the page's own sheet at compact width. It did so beside the entry-detail host
(docs-ai 024, 031, 049) rather than through it: a second selection object with its own
sheet-on-screen flag, a size-class copy written from the page's body, a second
dismissal path in `syncInspectorColumn`, the page's own `.sheet`, and, for the card's
Open, a dismiss-then-reopen of the entry. Each edge case of the host (the sheet still
leaving when the inspector appears, a dismissal reported mid-resize, iPhone Duo's native
adaptation, a lost disappearance callback) had to be handled twice, and some only once.

Opening the entry from the card replaced the card with no way back and no transition.

## Change

Planned in this record before implementation; the text below describes what landed, and
matches the plan except where Deviations says otherwise.

**One host, two kinds of item.** The iOS detail host presents a `LibraryDetailItem`:
an entry, or a timeline episode. `LibraryEntryInteractionState` keeps one presentation,
one host presentation, one sheet route and one migration path for both; the existing
names stay, with the entry identity replaced by the item. Selecting a timeline row
presents its episode, which replaces whatever the host showed, as selecting another entry
does. The iOS page reads the presented row from the library through
`AiringTimelineEpisodePresenter` instead of owning a selection; `AiringTimelineSelection`
is now Mac-only. Leaving the timeline closes an episode card (and its pushed entry), but
not an entry opened there from a notification or link.

The sheet and inspector glue in `LibraryView` is the entry detail's, unchanged: the
episode-only paths from `4a009ceb` (`isSheetOnScreen`, `showsInInspector`, the second
dismissal branch in `syncInspectorColumn`, the page's `.sheet`, `entryToOpen`) are gone.
The host's content sits in one container that carries the appearance callbacks, so an
item that changes kind in place (an entry opened over a card) does not report the host
as gone, which would break the visibility check that host migration relies on.

Entry-only behavior stays entry-only:

| Concern | Episode item |
| --- | --- |
| Inspector persistence and launch restoration | Not persisted or restored; the persisted entry clears, as switching to the timeline already did. |
| Edit requests | Dropped when an episode is presented; `setEditingEntry` presents an entry. |
| Detail session (`EntryDetailSessionStore`) | None for the card itself. |

**Entry detail pushes inside the card.** The card's Open pushes the entry's detail onto
the card's `NavigationStack`, in the inspector and in the sheet alike, so Back returns to
the card. The pushed entry is part of the item (`timelineEpisode(row, pushedEntry:)`),
not view state:

- the session store's one session serves it, so the coordinator's migration block
  (a sub-sheet or alert open in detail) and its sheet dismissal before a host change
  apply to it as to any entry;
- a host that migrates rebuilds the stack with the entry already pushed.

In the pushed context `EntryDetailView` drops its checkmark, so the system Back button is
the way out. With unsaved changes it shows 049's X and checkmark instead and hides Back,
which also stops the edge swipe, as a dirty sheet blocks swipe-down. Both then return to
the card. The pushed page keeps the session it opened with, so it still draws while Back
animates after the store has let the session go.

The schedule can refresh away the card's row. Without a pushed entry the item closes,
as before; with one it stays, so editing the entry (for example marking it watched, which
takes it off the timeline) does not close the page under the reader. Back then shows the
Mac's "No Episode Selected".

On iPhone the card's sheet opens at 75%; pushing the entry raises it to full height.

The card keeps `b04c5035`'s host backgrounds (entry detail's, per host) and its
cross-fade to another episode. The fade sits on the stack's root page only, so pushing
and popping entry detail keep the stack's own animation; selecting another row while an
entry is pushed pops and fades together.

**Mac.** No behavior change. The card's Open still opens the entry in the library. The
shared page lost its unused `openEntry` parameter, so `MacAiringTimelinePage` lost it too.

### Deviations from the plan

None in behavior. The pushed entry's session is held by a small wrapper view
(`HeldEntryDetailSession` in `LibraryView.swift`) rather than by the destination itself.

## Alternatives & decisions

| Choice | Reason and alternative |
| --- | --- |
| Generalize the item at the presentation layer | Proposed by Claude, accepted by Samuel as the starting point. A separate state machine for episodes would keep the duplication; a fully generic host (restoration, edits for any item) would widen the change for no current need. |
| The pushed entry lives in the interaction state | Pushing as pure view state would create a second `EntryDetailSession` outside the store, invisible to the migration block, and lost when the host migrates. |
| Back replaces the checkmark; X and checkmark return with unsaved changes | Brief: "Close should become Back". 049's rule (leaving with changes asks) carries over; Back silently keeping live edits would differ from the sheet. |
| A row refresh keeps a pushed entry | Marking the entry watched from its detail can remove the row; closing the whole page then would discard the reader's place. |
| Selecting another row pops to its card | The selection changed; the pushed entry belonged to the previous card. |
| The card's modals do not hold a host move | Resizing an iPad window across size classes while the card's reminder timing, Find Exact Time, or Mark as Watched prompt is open closes it with the outgoing host and drops what was typed; nothing wrong is saved. Entry detail's own timing sheet (view state in its header) already behaves this way. Samuel chose on 2026-12-06 not to fix it: the trigger is rare and the loss is a few values. If it comes back: keep the card's modal state where `detailHostMigrationBlocked` can see it, and move entry detail's `editingReminder` into `session.presentation`. Not run: whether the new host can fail to present while the timing sheet is still leaving. |

## Validation

- Added to `LibraryEntryInteractionStateTests`: episode migration in both directions with
  a pushed entry (and a retiring host's pop ignored), push and pop in one host, entries
  and episodes replacing each other in place, the row refresh rule, and entry-only
  restoration (`restorableDetailEntryID`).
- `make build` and `make build-mac` pass; `LibraryEntryInteractionStateTests` pass on the
  iPad simulator.
- iPad Pro 13-inch (iOS 27.2), Claude Code: entry detail in the inspector and the sheet,
  and its migration across a window resize both ways; the card in the inspector and in the
  narrow window's sheet; resize both ways with an entry pushed on the card; Back, another
  row while an entry is pushed, and unsaved changes (Back hidden, X asks to discard,
  checkmark saves, both return to the card); leaving and entering the timeline closes
  what does not belong.
- iPhone 18 Pro (iOS 27.2): the card's sheet, the push to full height, Back, and a
  swipe-down with unsaved changes (asks, then returns to the card); entry detail from the
  list.
- Fixed during these checks: Open now raises the sheet before pushing (raising it from
  `onChange` after the push did nothing), and pushed detail takes the host's background
  (a pushed page is opaque white, which left a seam under the hero in the grouped sheet).
- iPhone Duo (iOS 27.1, at `f0c0aa1e`): the card as a sheet on the cover display, moving
  to the inspector on unfold; an entry pushed in the inspector stays pushed in the
  full-height sheet after folding, and Back returns to the card; unfolding again; another
  row while an entry is pushed; closing. Not checked on the Duo: library entry detail
  across a fold.
- Not run: dismissing the episode sheet in the middle of a migration.
