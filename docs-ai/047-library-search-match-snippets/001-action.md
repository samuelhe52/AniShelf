# 047 — Library search match snippets: Action record

## Timeline
| Date | Change | Ref |
| --- | --- | --- |
| 2026-12-01 | Match details on the search service, snippet model, row support, strings, focused test | Uncommitted at time of writing |

## Outcome and current state (as of 2026-12-01)

`LibrarySearchService` tags each match predicate with a `MatchKind` (ranking order)
and, for results only, stores a `LibrarySearchMatch` in `matches`. `matcher(for:)`
still returns a Bool and does no extra work, so Mac Find is unaffected. The iOS row
replaces the overview slot with the labeled, highlighted snippet, or highlights the
title for name matches. Highlights use the accent color in semibold.

Key files:
- `MyAnimeList/Sources/ViewModels/Search/LibrarySearchMatch.swift`
- `MyAnimeList/Sources/ViewModels/Search/LibrarySearchService.swift`
- `MyAnimeList/Sources/Views/Gadgets/AnimeEntryListRow.swift`
- `MyAnimeList/Sources/Views/SearchPage/LibrarySearchContent.swift`
- `MyAnimeList/Tests/MyAnimeListTests/LibraryMetadataRefreshTests+Search.swift`

## Deviations from plan

Each came from the simulator pass on a real library in Japanese:

- **Snippet window tightened.** Season rows also show the season line, which leaves
  room for one snippet line, and an early version pushed the match off it. A match
  now keeps the text from its start only within the first 12 characters. Otherwise the
  snippet starts after a sentence end within 12 characters (skipping a closing quote),
  or at the first space within 8 characters with a leading ellipsis.
- **Series overview on a season shows unlabeled.** A season without its own overview
  already displays the series overview, so a match there uses `.overview`, not
  `Series:`.
- **Series name translations on a season are labeled with the language.** A season
  displays its series' name, so the series' translations are its own title.
- **Translation choice prefers familiar languages.** Many TMDb languages share one
  romanized title; the label prefers the UI language, then English, then key order
  (it first showed `ドイツ語` for "Bocchi").
- Mac rows (`compactRow`) ignore `searchMatch`; the Mac search page shows no snippet.

## Validation

- `make test-app-sim APP_TEST_ONLY='MyAnimeListTests/LibraryMetadataRefreshTests'` on
  the booted iPhone 18 Pro simulator (iOS 27.2): 22 tests passed, including the new
  `testLibrarySearchReportsWhatMatched`.
- `make build-mac`: succeeded.
- `make run-sim` on the simulator's library in Japanese, with searches for 熬夜
  (series episode note: `シーズン1 第1話のノート：`), 过年 (notes, ellipsis cut),
  友達 (overview excerpt on a season row; unlabeled series overview), Bocchi
  (`英語：BOCCHI THE ROCK!`) and ぼっち (title highlight). Screenshots were local and
  not retained.

## Open questions

- Series rows always name the season in episode-note labels, even for single-season
  series, where `シーズン1` is noise.
- Air-date matches show no indication; aligning the search date format with the row's
  would allow a metadata highlight.
