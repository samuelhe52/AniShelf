# 059 — On-demand metadata and airing checks: Action Log

## Timeline

| Date | Change | Ref |
| --- | --- | --- |
| 2026-12-18 | Plan revised: Details keeps today's airing checks instead of a new cache. Missing-parent repair, add-flow translations and artwork rules deferred. | |
| 2026-12-18 | Slice 1: no detail refetch for a missing logo; a detail load also updates the library row | `602efde9` |
| 2026-12-18 | Slice 2: Details and Timeline apply text, dates, link and counts from the series schedule response | `a841ec05` |
| 2026-12-18 | Slice 3: crash fix for detail replacement, sync-suppressed manual refresh, quiet stale loads | `fix: Keep metadata saves from crashing or queueing sync changes` |

## Outcome & current state (as of 2026-12-18)

The request rule holds for Details and Timeline:

- **Opening a complete detail makes no descriptive requests.** The missing-logo refetch and its `fetchedRequestKey` are gone. Airing checks still run on every new Details session, as planned.
- **Detail loads update the library.** `LibraryMetadataRefreshWriter.applyDetailLoad` writes the entry and its hidden parent from the same response. When TMDb returns the original-language text as a fallback, a known translation wins.
- **The schedule response is fully read.** `TMDbSeriesBroadcastResponse` now decodes name, overview, homepage and first air date. `LibraryMetadataRefreshWriter+Broadcast.swift` applies them to the series (a season gets only its count). Timeline writes a single batch, and only from live responses; its disk cache carries no text.
- **Counts no longer depend on TVMaze eligibility.** Positive totals apply whenever the TMDb check runs. Only a manual refresh restarts an expanded episode list.
- **Ordering.** `LibraryRepository.acceptsBroadcast` drops a reply that started before the latest metadata write to the same entry, or before Refresh All, a fetcher change or a language change.
- **No sync noise.** Automatic and manual metadata saves go through `LibraryRepository.saveLoadedDetail`, which suppresses `LibrarySyncChangeRecorder`.

## Deviations from plan

| Change | Reason |
| --- | --- |
| A detail-replacing save first unlinks the old root from the main-context entry (`saveReplacingDetails`). It restores it if the save fails. | The isolated save deletes the old detail. A main-context entry still holding it crashed the Mac app with SwiftData's "model instance was invalidated" (`applyDetailLoad` → `mergeSavedEntry` → `AnimeEntry.detail` setter). Found in slice 3's `make run-mac-lab`. It was not isolated against `a841ec05`, but the crashing path came from slice 1, so the pushed slices are likely affected. |
| The schedule's first air date is parsed in the local time zone, matching the TMDb package's decoder. | Parsing it as UTC midnight differed from stored dates. In UTC+8 every unchanged response saved; west of UTC the date moved back a day. Covered by `broadcastKeepsLocalPremiereDateWithoutSavingUnchangedSeries` (Los Angeles). |
| Discard still publishes its revert as a newer change, even for a draft that was never saved. Slice 3 briefly restored the old clock for unsaved drafts; review caught it before push. | Sync snapshots (`LibrarySyncCoordinator.localSnapshotsByIdentity`) read the main context. With an upload already pending, a sync pass can export the unsaved draft. Restoring the old clock afterwards queues nothing, so iCloud keeps the discarded note with a newer clock. Reading snapshots from saved rows was rejected for now: import decisions and first-sync conflict detection also use them. |
| 056's manual refresh now saves under sync suppression. | It predated this entry and recorded metadata saves as sync changes. |
| A load whose target changes mid-flight keeps the current content without an error. | Slice 1 showed a generic load error in this case. |

## Evidence

All of the following were run by Codex.

- **Tests:** a narrowed `make test-sim` passed 148 tests in seven app suites, plus 4 DataProvider tests. That covers `EntryDetailSessionTests`, `AiringTimelineTests`, `LibraryMetadataRefreshTests` and `InfoFetcherMetadataMappingTests`. The run includes the race cases (manual refresh, language change, deletion, conversion in both directions) and a check that metadata saves keep a draft out of the sync queue. The Discard assertion in `metadataSaveKeepsDraftOutOfQueueAndDiscardPublishesRevert` was changed after that run and has not been rerun.
- **iPhone (`make run-sim`):** opening and reopening an airing series made one TMDb schedule request (with `external_ids`) and one TVMaze lookup, with no descriptive refetch.
- **Expanded season:** an automatic count correction kept the list requests at two. A manual refresh made a third.
- **Mac (`make run-mac-lab`):** with two windows open, both inspectors showed the updated series title, and the second window repeated only the airing checks. A finished movie opened in the second window made zero requests.

Request traces came from temporary logging, which has since been removed. There is no counting transport or recorded fixtures as the plan described.

## Open issues

- `602efde9` and `a841ec05` were pushed before the crash fix. The slice 3 commit should ship with them.
- No pre-059 build was traced for a before/after comparison. A live provider count correction was exercised only by tests.
- Discard restores the values from when editing began, so it can overwrite a remote change imported while the sheet was open. This predates 059.
- Deferred, per the plan: missing season parent repair, translations for a hidden parent on add, and artwork picker language.
