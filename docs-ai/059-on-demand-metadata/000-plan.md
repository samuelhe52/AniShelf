# 059 — On-demand metadata and airing checks: Plan

| | |
| --- | --- |
| **Status** | Implemented ([action](001-action.md)) |
| **Anchor date** | 2026-12-18 |
| **Related** | [Refresh one entry](../056-entry-refresh/000-plan.md), [Timeline data](../052-recently-airing-timeline/002-entry-driven-data.md), [Broadcast Airtimes](../052-recently-airing-timeline/015-broadcast-airtimes-switch.md), [Detail edits](../049-detail-sheet-dismissal/000-plan.md) |

## The case and the rule

Take [#46](https://github.com/samuelhe52/AniShelf/issues/46). A user adds a show in Chinese before TMDb has a Chinese title, so the library keeps the Japanese one. Opening the show ten times says nothing about whether a translation has appeared since.

- If Timeline or Details next needs the series schedule, and that response now carries the Chinese title, the library and any open Details both pick it up. No separate translation lookup. A library holding only season 2 benefits through its hidden parent.
- If only the season synopsis changed, a series response can't fix it. It waits for a response that actually contains that season.
- If no feature needs another response, the old title stays. **Refresh Metadata** ([056](../056-entry-refresh/001-action.md)) is how the user asks now.

**Would this feature still need the request if no other field improved?** If the answer is no, skip it. Once it makes the request, use every reliable field the response already carries. The same test applies to extra endpoints, `append_to_response` resources and follow-up image downloads.

A timer per entry repeatedly checks unchanged data. A missing-translation flag that triggers a retry on every open repeats the same mistake as the logo check.

## Today

These describe the code as of the anchor date. Rows marked **change** in later tables depart from them.

- **Missing logo refetches detail.** `EntryDetailViewModel.load` refetches a complete same-language detail when the header shows a title logo and none is stored. For a series, `tvSeriesPayload` then requests the series, images and aggregate credits, plus image configuration on a cache miss. The "no logo" answer (`fetchedRequestKey`) lives only as long as that view model, so each new session asks again.
- **Counts and Airtime share a short cache.** `EntryDetailSession` hands both one `TMDbBroadcastEligibilityChecker` through `forDetailSession()`. Its cache lasts 60 seconds and does not outlive the session. Counts run whenever `passesPreliminaryGate` passes, whatever the Airtimes setting, but are applied only when the check returns `.eligible`. TVMaze also needs the setting and qualifying TMDb evidence.
- **The series schedule response is half-read.** `tvSeriesBroadcastDetails` (Details) and `airingTimelineSeries` (Timeline) both request `/tv/{id}` in the user's language, but `TMDbSeriesBroadcastResponse` keeps episode and schedule data, counts and external IDs. The title, synopsis and status in the same response are dropped.
- **Timeline already keeps a record per series on disk** (`AiringTimelineShowRecord`), refetched after 12 hours if it has a date today or later, and after 7 days otherwise ([052.002](../052-recently-airing-timeline/002-entry-driven-data.md)).
- **A missing parent triggers a full refresh.** `LibraryStore.restoreMissingParentSeries` refreshes the whole season through `LibraryMetadataRefresher`, guarded by a per-store attempt set that is released on cancellation.
- **Detail loads don't touch library text.** A Details language switch replaces `entry.detail` only. The library row keeps its old text.

## What may start a request

Read saved values first. Decide missing detail, parent repair and schedule needs together before starting any request. This table covers metadata requests. Downloading the bytes of an already-known image for display is separate.

| User action or state | Proposed behavior |
| --- | --- |
| Browse, search locally, relaunch, switch windows, change header layout | No revalidation. A new consumer can join work already running. Search results and suggestions never silently rewrite library entries. |
| Open a complete detail in the requested language | **Change.** No descriptive requests, even for empty text, a fallback title, missing cast or a missing logo, including entries saved before logos existed. Show text until a compatible image response or an explicit refresh supplies a logo. Check airing separately. |
| Open an entry with no detail, including an imported one | Load the movie, series or season detail once and repair library fields from the same response. Don't upgrade to `latestInfo` just for translation dictionaries or extra artwork. |
| Change info language | No library sweep. A visible or later-opened detail in another language reloads once, showing the old text while loading and on failure. **Change:** a successful response also updates the library text. Unopened entries may stay in the old language. |
| Expand a season or open an episode preview | Request only the missing list or episode for that identity and language. A single preview, a dated subset from Timeline or a changed count is not a full episode list. Never fetch siblings to spread a parent title. |
| Refresh Metadata or Refresh All | Bypass reuse for the requested scope. Keep the season and parent save, feedback and sibling limits from 056. Refresh All keeps its own scope and image behavior. Neither command changes the airing cache. |

## Airing and progress

**Keep the existing checks when a user opens Details.** Suppose Details shows Friday at 23:00. Fifteen minutes later someone corrects TVMaze to 22:30. The TMDb episode and date are unchanged. Waiting until 23:00 to check would make the correction useless. Even a fresh TMDb response cannot tell us whether the TVMaze time changed.

| Case | Behavior to preserve |
| --- | --- |
| New Details session for a potentially airing series or season | Check TMDb even if a previous session or Timeline already showed a future date. Evaluate the selected season against the response. With Airtimes enabled and qualifying evidence, resolve TVMaze again. A saved show ID identifies the show, never the current time. |
| Counts and Airtime need the same series in one session | Keep the shared in-flight request and existing 60-second TMDb reuse. A view remount is distinct from opening a new session. Do not add polling while the page stays open. |
| Date moved, episode withdrawn, no next date or no TVMaze match | Evaluate the new evidence with the existing eligibility and recent-episode rules. Never transfer an old time to a different episode. An empty result cannot suppress the next session's check. |
| Offline or provider failure | Preserve saved library content and the existing failure and retry behavior. A failed lookup cannot establish that no airing exists. |
| Movie or status outside `passesPreliminaryGate` | No schedule request. A required detail load can supply a new status. |
| Airtimes off | No Details or Timeline TVMaze requests. The independent TMDb count check remains. Preserve the [existing reminder exception](../052-recently-airing-timeline/015-broadcast-airtimes-switch.md). |

### Why leave Timeline separate?

Timeline loads many series. Details checks the one the user chose. Keep Timeline's existing disk cache, refresh intervals and manual reload. A recent Timeline record never suppresses a Details check. The two views can disagree until Timeline refreshes. A Details response lacks Timeline's episode coverage (`TVMazeClient.show` versus `showWithEpisodes`), so writing it as a complete record could hide stale rows.

If repeated opens prove costly, measure duplicate requests and how often the returned date or time changes before choosing a reuse interval. Any future cross-session cache belongs with `AiringTimelineShowRecord`. It could supply an initial display while Details checks again. Sharing storage and skipping a check are separate decisions. No new cache, migration or sync fields in this plan.

### Reuse the response

Decode localized series text alongside the schedule in `TMDbSeriesBroadcastResponse`. Apply it from a live app request even if TVMaze finds no match. Reading an old Timeline record never writes its text back to the library. Keep notification and widget processes out of library writes.

## What a response may update

Return the fields actually decoded with the result. Keep absent, empty and populated distinct. Don't build a full `EntryMetadata` with empty defaults to push a partial response through the full refresh writer.

| Response | Safe update and limits |
| --- | --- |
| Localized movie or series | Apply a nonempty name and overview to the entry and to a detail in the same language, together. Accept supplied dates and links. Leave status changes to full detail loads. A mistaken ended status from a schedule lookup could otherwise suppress the next check that would correct it. Never create a partial detail or relabel old credits as the new language. A full detail load may replace the whole detail. |
| Series with linked seasons | Update the shared parent, visible or hidden. Both `displayName` and `EntryDetailViewModel.displayTitle` read it. Leave sibling details alone. |
| Season plus series | The parent name is the detail title. The season name is the entry name and detail subtitle. The season overview stays on the season, and `displayOverview` falls back to the parent. Save the selected season and the parent together. |
| Series counts | **Change.** Apply valid positive totals and matching season counts even when the schedule no longer qualifies for TVMaze. Today they apply only on `.eligible`. Don't create episode cards, lower recorded progress, complete a show or restart an expanded list. A corrected limit shows without rewriting the user's history. |
| Localized text without translation dictionaries | Requesting a language does not prove a translation exists. Never write a fallback into a locale dictionary. Keep dictionaries until an authoritative translations response arrives. Prefer a known translation over an identifiable fallback. If it's unclear where the text came from, prefer usable text over empty, and use the provider's nonempty display text. Search aliases may lag the display name. |
| Image candidates | Apply only for the image kinds the response covers and the current preferences. No speculative downloads. Keep a working path on a partial miss. Full refresh keeps its existing replacement behavior. |
| TVMaze, episode preview, incomplete season list | Stays in its own scope. A TVMaze match never renames a TMDb entry. An incomplete list never deletes episodes. |

### Writes, errors and races

1. **Check the target before saving.** At request start, capture the library, persistent and provider identity, language and relevant preferences. Before saving, reject deleted, converted, re-added or relinked targets and out-of-date settings. Order overlapping writes to the same resource, including a shared parent, by request generation. A manual refresh beats earlier automatic loads even if they finish later.
2. **Save only what changed, off the editing context.** Extend the separate save path in `LibraryMetadataRefreshWriter`. Compare with stored values first. An unchanged response costs no save, sync work or refresh animation. A changed full detail replaces the whole graph, as in 056. Merge saved relationships into open editors without resetting drafts or their Discard baseline. Never advance user clocks or record a draft through `LibrarySyncChangeRecorder`.
3. **Publish after commit.** Announce changed identities after the save. Update open windows and library snapshots without starting another fetch. Coalesce a Timeline batch so the library doesn't rebuild per show. A metadata change must not invalidate the schedule that produced it.
4. **Keep optional failures local.** A failed optional update never discards a usable schedule or blocks an episode preview. Roll back a failed library write as a unit. Automatic failures stay quiet when saved content works. A missing required detail keeps its load error and retry. Explicit operations report their own outcome.

## Acceptance

Count outgoing requests by endpoint **and appended resource**, separately from image bytes, library saves and sync queue changes. Use recorded response fixtures and a counting transport. None of these have been run.

Each slice is committed separately after review and acceptance.

| Slice | Scope | Must hold before moving on |
| --- | --- | --- |
| 1. Details opens | Drop the missing-logo refetch. A language-switch detail load also updates the library row. | Replace the missing-logo fetch expectation in `EntryDetailViewModelTests+Loading.swift`. A finished movie with no logo, opened in two fresh sessions, makes zero metadata requests. A language switch loads detail once, updates both Details and the library row, and adds no translations request. Cover a hidden parent with two seasons open. |
| 2. Reuse the series response | Decode text and counts from `TMDbSeriesBroadcastResponse` in Details and Timeline. Write them through a partial-update path in `LibraryMetadataRefreshWriter` with the target checks above. Apply counts without TVMaze eligibility. | Replay #46 with a localized series response, once from Details and once from Timeline. One schedule request updates the parent title with zero extra image, credit, translation or sibling requests. Replaying the unchanged response causes zero library saves. A series synopsis never overwrites a season synopsis. In `EntryDetailSessionTests`, counts and Airtime share one TMDb request. Reopening before broadcast with a warm Timeline record, an unchanged TMDb date and a corrected TVMaze time checks again and shows the corrected time. Repeat with a moved TMDb date, a previous miss and a failed lookup. Cover Airtimes off and an ineligible movie. In `AiringTimelineTests`, Details does not extend the life of Timeline rows. |
| 3. Integration | Races and runtime checks. | Run a slow automatic reply across a manual refresh, a language change, deletion and conversion. Inspect stored data and the separate sync queue with an unsaved note, then Discard. Mount an expanded season and count the list requests. Check the iOS sheet and the Mac inspector, including two windows at once, and compare request traces before and after. |

## Deferred

Today's behavior stays for these. Each needs its own decision if pursued.

- **Missing season parent.** `restoreMissingParentSeries` still refreshes the whole season. The alternative: relink a matching local series first, otherwise reuse an in-flight season load's parent data or fetch only what rebuilds the hidden parent.
- **Translations for a hidden parent on add.** Request only the missing translations instead of the full parent payload.
- **Artwork picker and poster language.** Keep current artwork until candidates arrive and choose only from an image collection already loaded or requested.
