# 052.002 — Entry-driven airing data

| Field | Value |
| --- | --- |
| Status | Implemented; iPad runtime unverified (Mac checked with 003) |
| Date | 2026-12-05 |
| Origin | Samuel, after the first build; design accepted through an HTML plan review the same day (all four proposed defaults kept) |

## Context

The first build ([000](000-plan.md), [001](001-action.md)) fetched TMDb discover for
the window and intersected it with the library. Samuel asked for the opposite
direction: start from the library entries that pass the reminder gate, query each
show, keep the results in a disk cache for about 90 days, let the calendar scroll
over the whole known range, and refresh on demand. He also asked for a plan for
users with 70–80 airing shows.

Two numbers settled the cost question. On Samuel's Mac library the local gate passes
3 of 138 visible entries. With a cache, a show costs requests only when its record is
stale, not on each open.

## Decisions

| Choice | Reason and alternative |
| --- | --- |
| Gate: visible, watching or plan-to-watch, and `EntryDetailBroadcastModel.passesPreliminaryGate` (not a movie, live series status) | The same local gate reminders use; no request decides it. Discover goes. |
| One TMDb request per show: details, external IDs and `season/N` through `append_to_response` | The same details record reminders read. The record remembers its seasons, so later requests append them; a first fetch of a series entry makes one more request for the season. |
| Exact times for every TMDb episode that TVMaze lists on the same broadcast day | Samuel's choice. The probe showed TVMaze lists the next episode only for 6 of 72 shows; most list 2–4. Pairing uses the date and the after-midnight rule only, never episode numbers (051). A day with unequal counts, or an airing that fits two TMDb days, stays "expected". The next episode keeps `BroadcastAvailability` and its "time unverified" flag. |
| Range: earliest row, at most 90 days back, through the last dated episode (at least today + 6) | Samuel's choice of the 90-day cap. Without it, Detective Conan's TMDb season 1 (1,100+ episodes) starts in 1996. The history setting and its Settings section are removed. |
| Disk cache on Kingfisher's `DiskStorage.Backend`, folder `Caches/AiringTimeline` | Expiry moves forward on each read, so `.days(90)` is "evict after 90 days unread" with no code of ours. A handrolled store would be about 120 lines against 40; the freshness rules are ours either way. Settings' "Clear Cache" clears only `ImageCache.default`'s folder and does not touch this one. |
| One file per show, whatever the language | Dates and TVMaze times do not depend on the language. A record in another language still draws and counts as stale, so a language switch refetches the text without a skeleton. |
| Freshness: 12 hours for a record with a date today or later, 7 days otherwise | Samuel chose 12 hours. The plan had closed records never refetch; 7 days was added so a returning series picks up a newly announced season. |
| On open, TMDb refetches every stale gated show; TVMaze loads only for shows with rows in view | TMDb is fast and has no tight limit; refetching only in view would leave a moved date wrong until the user scrolled to it. TVMaze allows 20 requests per 10 s: requests are spaced 0.5 s apart, two at a time, for shows with rows within a day before and eight days after the focused day. |
| TVMaze ID: the saved mapping, then the ID in the record, then `TVMazeResolver.resolve(savesMatch: false)` | A miss is cached like a hit. This removes the 001 deviation's repeated TVDB/IMDb lookup. A confirmed mapping that differs from the record's ID refetches that show; a replaced mapping drops the record's TVMaze part. |
| No second path for very large libraries | Samuel's choice. The TVMaze daily feed would be a second data path to keep in step. |

## Loading and animation

- Cached rows draw at once; network results replace them in place.
- With nothing cached, a skeleton shows after 0.2 s, so a fast disk read does not
  flash it. Rows stay hidden until the first TMDb pass and the TVMaze times in view are
  in, at most 3 s past the TMDb pass. Without the wait, an expected row sits on its
  Japanese date and moves to the local day when its time lands.
- A row whose show has a TVMaze request in flight shows a small spinner in place of
  its time; the time arrives with a blur-replace transition.
- Results within 120 ms coalesce into one `.smooth` change.
- iOS gains a Refresh button in the sheet's trailing slot that turns into a spinner
  while loading. Pull to refresh only works at the top of the list, which is now up
  to 90 days back. The spinner follows each entry point (open, refresh, a new visible
  range) from its first request to its end, not the requests themselves, which left a
  gap between the TMDb and TVMaze passes.
- `-airing-timeline-reset-cache` (Debug builds) empties the cache at launch, to check
  the first load.

## Outcome

Key files:

- `MyAnimeList/Sources/Models/Library/AiringTimelineModels.swift`: query and gate,
  `AiringTimelineShowRecord`, `AiringTimelinePairing`, `AiringTimelineBuilder`
- `MyAnimeList/Sources/Models/Library/AiringTimelineStore.swift`: open, visible-day
  and refresh entry points, TMDb and TVMaze passes, `TVMazeRequestPacer`
- `MyAnimeList/Sources/Models/Library/AiringTimelineCache.swift`
- `MyAnimeList/Sources/Network/InfoFetcher+Timeline.swift`: `airingTimelineSeries`,
  `airingTimelineSeason`
- `MyAnimeList/Sources/Network/TVMazeClient.swift`: `showWithEpisodes(id:)`, which
  drops episodes without an airtime

## Validation

- `make build` and `make build-mac` passed.
- Tests passed: `AiringTimelineTests` (gate, pairing, row building, range, freshness),
  `InfoFetcherMetadataMappingTests` (appended-season decoding), `TVMazeClientTests`
  (embedded episodes), and the existing `EntryDetailBroadcastModelTests`,
  `TVMazeResolverTests` and `TVMazeModelsTests`.
- iPhone 18 Pro simulator, simulator library: the skeleton on first open, then TMDb
  rows, then TVMaze times replacing the spinners within about 4 s; five records on disk
  of 5–10 KB each; after a cold relaunch the cached rows with times and no skeleton;
  scrolling back to 9/19 with paired aired rows; the strip following the scroll; the
  card for a paired aired row; Today; the Refresh button spinner with rows kept on
  screen. Screenshots were local and not kept.
- Mac and iPad runtime: not checked by Claude Code; Samuel checks the Mac.

## Open questions

- Resolver lookups (first resolution only) are not paced; the client's 429 retry covers
  them.
- When an uncached show's rows arrive above the visible day on a later open, the list
  can shift.
- A show whose first fetch failed has no row until the next open.
