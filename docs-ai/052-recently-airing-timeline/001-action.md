# 052 — Recently Airing timeline: Action record

## Timeline

| Date | Change | Ref |
| --- | --- | --- |
| 2026-12-05 | Plan accepted through an HTML plan review | `0c65e1d7` |
| 2026-12-05 | After-midnight broadcast-day match in `BroadcastAvailability` | `0d8ae3b5` |
| 2026-12-05 | Data layer: discover, intersection, per-show resolution, in-memory store | `ef6f415c` |
| 2026-12-05 | Shared title-validation entry point and progress update path | `4c5dec23` |
| 2026-12-05 | iOS/iPadOS sheet, Mac sidebar page, episode card, settings (UI ported from PR #33, co-authored) | `d99c8aea` |
| 2026-12-05 | Entry-driven data, disk cache, scrollable range ([002](002-entry-driven-data.md)) | `9bd240fd` |

Implementation by Codex (gpt-6.2-sol, xhigh); review, docs and commits by Claude Code.
Fixes from Claude Code's review (episode-text language, `ja` progress copy, the still
on compact cards, zero-progress copy) and from an independent Codex review were folded
into the commits above. The independent review's six findings:

| Finding | Fix |
| --- | --- |
| An hour-old snapshot could enable a reminder for a replaced TVMaze match | The card re-reads the saved mapping before enabling; a committed replacement invalidates the snapshot and discards older in-flight refreshes |
| A flagged TVMaze time paired with TMDb's advanced episode could unlock the watched action | Watched requires a matching exact airtime that has passed, or a TMDb aired record |
| Today's episode disappeared once both providers advanced | TMDb `last_episode_to_air` dated today becomes an aired row even with history off |
| A show with only a season-premiere date was dropped | The check uses the matched entry's type, so season-premiere evidence applies |
| Discover used local days as TMDb date bounds | The bounds widen by one day on each side; rows still filter by local day |
| An open "expected" card did not follow a confirmation that moved its day | The card rebinds to the refreshed row of the same series, or closes |

## Outcome and current state (as of 2026-12-05)

> The data layer described here was replaced the same day; see
> [002-entry-driven-data.md](002-entry-driven-data.md).

- The library toolbar opens a native "Recently Airing" sheet (a library view style
  since [005](005-ios-view-style.md)); on Mac a sidebar scope
  under All Anime swaps the library for a timeline page with a fixed detail column.
- `AiringTimelineStore` fetches TMDb discover (genre 16, any language) for the window,
  intersects it with watching and plan-to-watch entries by series ID, and resolves
  each match with `TMDbBroadcastEligibilityChecker`, `TVMazeResolver` and
  `BroadcastAvailability`, four shows at a time. Results stay in memory for an hour.
- `tvSeriesBroadcastDetails` now requests `/tv/{id}` in the resolved anime-info
  language and decodes the next and last episode's number, name, overview and still.
  The card text comes from that record; history rows come from the TMDb season in the
  same language.
- The episode card shows a 16:9 still when TMDb has one, the series with a progress
  line, a relative airtime, "Episode N · title", a two-line synopsis, the reminder
  switch, and a guarded watched action for aired episodes.

Key files:

- `MyAnimeList/Sources/Models/Library/AiringTimelineStore.swift`
- `MyAnimeList/Sources/Models/Library/AiringTimelineModels.swift`
- `MyAnimeList/Sources/Network/InfoFetcher+Timeline.swift`
- `MyAnimeList/Sources/Network/TMDbBroadcastEligibility.swift`
- `MyAnimeList/Sources/Models/Library/EntryDetailBroadcastModel.swift`
- `MyAnimeList/Sources/Views/Library/AiringTimeline/AiringTimelinePage.swift`
- `MyAnimeList/Sources/Views/Library/AiringTimeline/AiringTimelineList.swift`
- `MyAnimeList/Sources/Views/Library/AiringTimeline/AiringTimelineEpisodeCard.swift`
- `MyAnimeList/Sources/Mac/MacAiringTimelinePage.swift`
- `MyAnimeList/Sources/Views/Library/LibraryProfileSettings/LibraryProfileAiringTimelineSettingsSection.swift`
- `MyAnimeList/Tests/MyAnimeListTests/AiringTimelineTests.swift`

## Deviations from plan

- **Automatic TVMaze matches are not saved by the timeline.** `TVMazeResolver.resolve`
  gained `savesMatch`; the timeline passes `false`. Replacing a saved mapping
  reconciles reminders for the previous show, and a background refresh must not do
  that. Matches the user confirms through "Find exact time" still go to
  `TVMazeConfirmedMappingStore`. Cost: a show without a saved mapping repeats its
  TVDB/IMDb lookup on each refresh (at most hourly). 002 removes this cost: the disk
  record keeps the found ID.
- **Language.** The plan did not state the episode-text language. The first build
  showed TMDb's English text in a Japanese UI; the broadcast request now carries the
  anime-info language. There is no fallback to English or to the original language;
  a missing name shows only "Episode N".
- **Week strip.** The strip always spans 7 days before today through 6 days after;
  past days beyond the history setting are dimmed and offer the 3/7-day choice.
- **Still on the card.** The plan's content list omitted the still; the accepted
  mockup had one. The card shows it when TMDb has one.

## Validation

Reported by Codex on the final tree (not re-run by Claude Code):

- `make build` and `make build-mac` passed; 38 focused tests passed after the review fixes; `ja` and
  `zh-Hans` coverage passed for the new strings.
- `make run-sim` on the booted iPhone 18 Pro: the four row kinds, strip-to-list jumps
  and scroll highlight, history settings, synopsis expansion, entry navigation,
  reminder on/off, watched action and undo, saved TVMaze confirmation, Japanese
  episode text, the still on the compact card. The refresh log showed no refresh
  before opening, one on open, none on immediate reopen, and one on pull-to-refresh.
- `make run-mac-lab`: the sidebar scope, the detail column, default and manual
  selection, Today, history options, Cmd-R refresh.

Checked by Claude Code: code review of the diff and of the review fixes, a tree comparison confirming the fold-in rebase changed no content, and the simulator screenshots of the
timeline, exact, flagged and expected cards. The intermediate commits were not built
one by one.

## Open questions

- iPad regular-width layout was build-validated only; no runtime check.
- A TMDb episode whose localized name is a generic "Episode N" string is not detected,
  so the card can repeat the episode number.
- The probe's coverage figures come from one week of data (2026-11-28 to 12-11).
