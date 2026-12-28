# 054 — Widgets: Plan

| | |
| --- | --- |
| **Status** | Implemented |
| **Anchor date** | 2026-12-07 |
| **Related** | [052-recently-airing-timeline](../052-recently-airing-timeline/000-plan.md), [053-image-cache](../053-image-cache/000-plan.md), [051-rich-airing-notification](../051-rich-airing-notification/000-plan.md), [028-window-state-ownership](../028-window-state-ownership/000-plan.md) |

## Background

AniShelf has no widgets. External PR `davidch81-tech/AniShelf#1` (stacked on the closed
PR #33) added two iOS widgets, Recently Airing and Random from Library. Samuel used it
as a reference only, as with #33. What it got wrong, and what this plan avoids:

- It was built on #33's timeline model, which 052 replaced with `AiringTimelineStore`.
- Every Recently Airing size showed one episode, and its timeline had one entry, so an
  aired episode stayed on screen until the app published again.
- App launch and backgrounding ran a full network refresh, against 052's rule that no
  provider request happens before the timeline opens.
- Every library save rewrote the whole library (with synopses) to JSON and reloaded all
  widgets; up to 48 cached images were stored at full size.
- It showed `S01E02` codes and a TVmaze/TMDb source label, both rejected in 052.003.
- Four of its records chased white text over images in tinted and clear modes.

What it got right and this plan keeps: an App Group snapshot rather than a shared store,
downsampled widget images, and the random widget's folder and status filter.

## Goals

Slices, each its own PR, merged before the next starts:

| Slice | Content |
| --- | --- |
| 1 | Foundation and Up Next on the Home Screen: App Group, the iOS widget extension, the snapshot and image writer, publishing from `AiringTimelineStore`, the widget-gated foreground refresh, Up Next small/medium/large, the tap route. |
| 2 | Up Next beyond the Home Screen: Lock Screen (rectangular, inline, circular), StandBy readability, Smart Stack relevance. |
| 3 | Library widgets: Continue Watching (small/medium/large and Lock Screen rectangular) and From Your Shelf (small/medium/large, folder and status filter); library publishing on save. |
| 4 | Slice 3 follow-ups that affect ordinary use (shelf rotation beyond 24 titles, background sync publishing, poster eviction; see [004](004-library-widgets.md)), then the could-haves: iOS 27 interactive "+1 episode" on Continue Watching, and a Control Center control that opens Timeline. |
| 5 | Design review and refinement of every widget and family (added by Samuel on 2026-12-07): a separate UX reviewer compares them with Apple's own widgets and the HIG on the simulator, and the findings are fixed; slice 4's follow-ups (see [005](005-interactions.md)) go first. |

### Non-goals

- Extra-large widgets on iPad and Mac are out of scope indefinitely. Reconsider only
  if a compelling use case needs more space than the large layout provides.
- A pinned-show widget is deferred pending the unmerged 019 App Intents branch.
- Background refresh for widgets. Samuel ruled it out.
- A shared SwiftData store in the App Group (see Alternatives).
- Live Activities and a stats widget.

## Design / Approach

### Data: a snapshot in the App Group

- The app and `com.samuelhe.MyAnimeList.Widgets` share a local App Group container:
  `group.com.samuelhe.MyAnimeList` on iOS, a team-prefixed group on macOS.
  Lab has neither the group nor the extension.
- One small versioned JSON file per data kind (Up Next in slice 1, library widgets in
  slice 3). The widget treats a missing, unreadable, or newer-version file as "no data".
- The app stores raw values (dates, numbers, titles in the library's display language),
  not formatted strings. The widget formats dates when it draws, so text such as
  "in 2 hours" stays current.
- Keep library metadata available before installation. Include schedule metadata when
  Timeline produces it. New image work and widget-driven schedule requests require
  installed readers.
- The writer only writes when the encoded payload changes. If installation discovery
  finishes after a write, notify the newly discovered readers of that change too.

### Images

- The app produces every widget image; the extension never touches the network.
- Source: the Kingfisher cache through the existing `TMDbImageVariant`s (cache first,
  download otherwise). Output: downsampled to the size the widget draws (thumbnail about
  240 px long edge, single-item poster about 540 px), encoded compactly (HEIC or JPEG at
  about 0.7), stored in the App Group under a stable hash of the source URL.
- The writer deletes images no current snapshot references. The 5 MB budget covers
  schedule and progress widgets; shelf artwork scales with the installed selections
  ([010](010-full-shelf.md)). Measured on 2026-12-06: a 360×540 poster
  re-encoded as HEIC is 33–55 KB; a 160×240 JPEG is 17–24 KB.

### Up Next freshness (no background refresh)

- The timeline's data stays in `AiringTimelineStore` and its disk cache (052.002). The
  app publishes Up Next whenever the store produces usable content, whether the Timeline
  page or the widget refresh caused it. On activation publish cached data immediately
  after discovering an installed schedule widget. Debounce later query edits only.
- Widget-gated foreground refresh (Samuel's choice): when the app becomes active and
  `WidgetCenter` reports Up Next or Week Ahead installed, the app opens the store with the
  library's query without showing the page. The store's existing freshness rules apply
  (12 hours for records with an upcoming date, 7 days otherwise). TVMaze times load for
  today through the next 7 days, as if those days were in view. Without an installed
  widget, 052's rule stands: nothing is requested before Timeline opens.
- The widget's own timeline advances without the app: one entry now, one at each exact
  airtime, and one at each midnight. When the known rows run out it shows an
  "Open AniShelf to update" state.

### Up Next content

- The same shows as Timeline: the gated watching and plan-to-watch entries.
- Rows from now through the end of the snapshot (at most about 40 rows, 14 days).
- An episode leaves the widget at its airtime (Samuel's choice). Expected (date-only)
  rows show their date only, never a clock time, and sort to the end of their day, as in
  Timeline. A flagged ("time unverified") row keeps its time; no tag on the widget.
- "Episode 10" (revised in [052.016](../052-recently-airing-timeline/016-episode-labels.md)). TMDb placeholder episode names count as no name; no
  source label.
- Sizes:
  - Small: the next episode. Poster, series title, episode label, and a time line
    ("Tonight 23:00", weekday and time, or the date for an expected row) with a relative
    countdown when less than a day away.
  - Medium: the next three rows, with a time column as in Timeline.
  - Large: up to six rows with dates in the time column and rules between days.
- Week Ahead (medium) and the circular Up Next accessory share daily counts taken
  before the 40-row limit. A covered day can show zero until midnight. Missing or
  expired coverage shows a dash. Both widgets open Timeline.
- Empty states: no tracked airing shows; nothing in the known range; no data yet.

### Rendering

- Keep artwork framing and captions fixed across appearances. Clear and Tinted
  recolor artwork and fade it into the system material by default. With full color
  enabled, compact layouts darken the image behind captions instead ([019](019-full-color.md)).
- Check every size in light, dark, tinted, and clear appearances.

### Tap route

- A URL scheme `anishelf://`. Up Next rows (per-row `Link` in medium and large,
  `widgetURL` in small) open the episode: the window switches to the Timeline view style
  and presents that episode's card in the detail host (052.006), once the store's
  content contains the row. If the row cannot be found, it opens the entry's detail.
  Empty states open Timeline. Library widgets (slice 3) open the entry's detail.
- With several windows, one window claims the route, following
  `AiringReminderCoordinator.claimPendingRoute`.

### Lock Screen and StandBy (slice 2)

- Rectangular: next series title and the localized episode label and time or the relative time.
- Inline: series title and time.
- Circular: today's episode count.
- StandBy uses the small family; check its readability.
- Relevance: entries near an airtime score higher, so Smart Stack can surface Up Next.

### Library widgets (slice 3)

- Continue Watching: watching entries by latest `trackingUpdatedAt`, with progress
  ("EP 8 / 12"). It shows a "behind" count only where stored episode air dates make it
  certain. Small one show, medium three, large six; Lock Screen rectangular one.
- From Your Shelf and Three Picks share the full library index and export artwork for
  the union of their selections. Each widget filters by category, watch status, entry
  type and favorites. Rotation is hourly by default. Each title opens its own entry.
  From Your Shelf can show watch anniversaries ([010](010-full-shelf.md)).
- Published on library save, debounced, only when the widgets' payload changed. This
  includes saves applied by sync.

### Interactions and controls (slice 4, could-have)

- "+1 episode" on Continue Watching through `Button(intent:)`. The store is not in the
  App Group, so the intent runs in the app (`allowedExecutionTargets = .main`, iOS 27)
  and writes through `updateEpisodeProgress`, so sync records the change. On iOS 26 the
  button does not appear.
- A Control Center control that opens Timeline.

### Strings

The extension keeps its own `Localizable.xcstrings`, following
`AiringNotificationContent`; app-side strings go in the app catalog. Every string has
`ja` and `zh-Hans`. Widget names: "Up Next", "Continue Watching", "From Your Shelf".

### Credit

Slices 1 and 3 carry `Co-authored-by: davidch81-tech
<davidch81-tech@users.noreply.github.com>` (App Group snapshot and downsampled images;
category and status filter).

## Alternatives & decisions

| Choice | Reason and alternative |
| --- | --- |
| Snapshot, not the SwiftData store in the App Group | Samuel's choice after review. Moving the store needs a crash-safe one-way migration, breaks downgrades, risks 0xdead10cc on background writes, lets a new widget meet an unmigrated store after updates, and still leaves the airing rows and images as snapshots. Text data scales with the library. Images dominate storage. |
| Widget-gated foreground refresh, no background refresh | Without it Up Next updates only when Timeline opens. Background refresh was ruled out. |
| Timeline built from airtimes | The widget stays correct between app launches; the fork's 30-minute single entry left aired episodes on screen. |
| Images produced by the app, budgeted and swept | The extension stays offline and within memory; disk stays small. The fork cached 48 full-size images. |
| Episodes leave at airtime | Samuel's choice. Keeping today's aired episodes would pair with a mark-watched action later. |
| Same shows as Timeline, no widget setting | Samuel's choice; one rule for both surfaces. |
| `accentedDesaturated` images | Samuel's default. Full color is now a per-widget option ([019](019-full-color.md)). |
| Full shelf export | Replaces daily pages, which skipped or repeated titles at different rotation speeds. |
| Tap switches to Timeline and opens the card | Episode cards belong to the Timeline style on iOS (052.006). The fallback is the entry detail. |
| One extension for iOS and native Mac | Share the layouts and offline data rules. Mac clicks use the window's inspector. |

## Validation

Per slice: `make build`, `make build-mac` (shared code must still build for the Mac),
the smallest relevant tests, and runtime checks on the booted iPhone simulator: widgets
added to the Home Screen (and Lock Screen in slice 2) in light, dark, tinted, and clear
appearances, the tap routes, and the empty states. Mac and iPad are not run.

## Amendments
- Updated 2026-12-07: slice 1 landed (foundation and Up Next) — see [002-up-next.md](002-up-next.md)
- Updated 2026-12-07: slice 2 landed (Lock Screen, StandBy, relevance) — see [003-lock-screen.md](003-lock-screen.md)
- Updated 2026-12-07: slice 3 landed (library widgets); slice 5 (design review) added by Samuel; slice 4 takes slice 3's follow-ups — see [004-library-widgets.md](004-library-widgets.md)
- Updated 2026-12-07: slice 4 landed (follow-ups, +1, Timeline control); its follow-ups move into slice 5 — see [005-interactions.md](005-interactions.md)
- Updated 2026-12-07: slice 5 landed (design review and refinement, slice 4's carry-overs); action log written — see [006-design.md](006-design.md) and [001-action.md](001-action.md)
- Updated 2026-12-07: "+1" removed from Continue Watching (Open Timeline control kept); cancelled-sync failure record fixed — see [007-remove-plus-one.md](007-remove-plus-one.md)
- Updated 2026-12-12: artwork and rotation for single-entry widgets — see [008-single-entry-polish.md](008-single-entry-polish.md)
- Updated 2026-12-12: list and synopsis changes, Week Ahead and Three Picks — see [009-week-and-picks.md](009-week-and-picks.md)
- Updated 2026-12-12: replaced the shelf pages and shared image cap, separated Three Picks and added memories and subject-aware crops — see [010-full-shelf.md](010-full-shelf.md)
- Updated 2026-12-12: preserve groups in each widget frame and isolate synchronous Vision requests — see [011-artwork-framing.md](011-artwork-framing.md)
- Updated 2026-12-12: score visible artwork windows while preserving groups and allowing for bottom captions — see [012-attention-windows.md](012-attention-windows.md)
- Updated 2026-12-12: share schedule coverage with the circular accessory and limit decoded artwork retention during shelf export — see [013-counts-and-cache.md](013-counts-and-cache.md)
- Updated 2026-12-12: prepare library metadata off the main actor, retain it before installation and publish cached schedules on short visits — see [014-first-install.md](014-first-install.md)
- Updated 2026-12-13: retain cached rows and require fresh schedules for widget counts — see [015-schedule-freshness.md](015-schedule-freshness.md)
- Updated 2026-12-13: extend the five existing widgets to native Mac, replacing the iOS-only target and App Group decision — see [016-native-mac.md](016-native-mac.md)
- Updated 2026-12-13: replace separate clear and tinted layouts with a fade behind captions — see [017-artwork-fade.md](017-artwork-fade.md)
- Updated 2026-12-13: separate Mac Debug and installed widget registrations — see [018-mac-debug-registration.md](018-mac-debug-registration.md)
- Updated 2026-12-13: keep artwork in full color per widget — see [019-full-color.md](019-full-color.md)
- Updated 2026-12-18: widget episode labels follow [052.016](../052-recently-airing-timeline/016-episode-labels.md) instead of the bare "Episode 10"
- Updated 2026-12-28: repair missing Mac widget registrations after app replacement — see [020-local-release-registration.md](020-local-release-registration.md)
