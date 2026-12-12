# 054.014 — First installation and short foreground visits

## Context

Opening AniShelf before adding a widget used to leave no snapshot for that widget.
After installation a quick return home could cancel the initial 400 ms wait for
Up Next, even with a complete schedule on disk. Tapping the empty widget could
also open Timeline and deliver cached rows before WidgetCenter returned.

The [shelf export](013-counts-and-cache.md) already wrote files off the main actor.
Fetching, deduplicating and projecting 2,048 synthetic titles from a file-backed
store still took a median 236 ms on the main actor in an optimized simulator test.

## Change

- `WidgetLibraryReader` creates a fresh context inside its actor for each changed
  input. Autosave is off. Only value snapshots and image descriptors leave the
  actor. The app's main-context writes stay as implemented in `dfb374e2`.
- An unchanged library with installed readers can reuse its projection and retry
  missing artwork. A save, category or tracking change, replacement store, time zone
  change or change of installed library snapshot kinds invalidates reuse. Filter
  edits apply to the existing candidates. A superseded read cannot publish over
  a later revision.
- Before installation, keep Continue Watching and filterable shelf metadata in the
  App Group. Omit shelf synopses and image work. Removing the last reader releases
  artwork while retaining metadata. The next activation with a widget installed
  fills in the details and artwork.
- Save schedule rows and day counts whenever Timeline delivers usable data,
  including before discovery. Notify newly discovered readers even if the next
  publication has identical bytes. A schedule widget starts its initial refresh
  immediately after discovery. Later query changes still wait 400 ms.
- If the visit ends during discovery, finish from local schedule records when
  available. No new network request is made for this fallback. An installation
  with no prior Timeline data can still need a foreground visit to fetch airings.

## Validation

- File-backed tests cover committed versus unsaved values, first installation,
  retrying missing artwork and refreshing after a save. Schedule tests hold
  installation discovery open across a return home, both with an early Timeline
  callback and with only cached records.
- On the iOS 27.2 simulator, start without the shelf and schedule JSON files
  but with installed widgets and a populated Timeline cache. Open AniShelf and
  immediately return home. Before this change only the shelf file appeared.
  After this change both files were present 1.8 seconds after returning home,
  with 147 shelf entries and 20 upcoming episodes. A longer visit gave the same
  counts. This checks the shared files, not when WidgetKit redraws them.
- In three Debug simulator trials with 2,048 titles, full preparation took
  301–318 ms off the main actor. A 5 ms main-actor probe recorded a maximum gap
  of 6.6 ms during these reads. Reusing the projection took under 0.1 ms.
  These measurements exclude publication and do not measure physical device frames.
