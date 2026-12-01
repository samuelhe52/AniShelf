# 047 — Library search match snippets: Plan

| Field | Value |
| --- | --- |
| Status | Implemented |
| Anchor date | 2026-12-01 |
| Origin | Maintainer request (2026-12-01): show what matched in library search; design agreed in conversation before coding |
| Related | [046-mac-find-refiltering](../046-mac-find-refiltering/000-plan.md) (shares the match predicates) |

## Background

Library search (`LibrarySearchService`) matches the query against names, name
translations, the parent series, the overview and its translations, notes, episode
notes and the air date, but the result row (`AnimeEntryListRow`) shows only the
entry. For a match in notes, episode notes, a translated name, or overview text past
the three visible lines, the row gives no hint why it appeared. Episode-note search
landed in `555aeed7`, which made this gap more common.

## Goals

- Show the matched text in each search result row, with the query highlighted and a
  short label naming the matched field when it is not obvious.
- Keep the row height and layout identical to the library row.

### Non-goals

- The original iOS slice left Mac Find on its existing Bool matcher. The
  [002 amendment](002-mac-toolbar-find.md) extends the native Mac library List.
- Multiple matches per entry: only the match that ranked the entry is shown.

## Design / approach

- `LibrarySearchService` keeps `results: [AnimeEntry]` and adds
  `matches: [LibraryEntryIdentity: LibrarySearchMatch]`. The ranking loop records
  which priority hit an entry, then derives the match detail only for results, so
  the per-entry Bool predicates (and Mac Find's `matcher(for:)`) do no extra work.
- Proposed `MyAnimeList/Sources/ViewModels/Search/LibrarySearchMatch.swift`:
  the matched field (with language key or episode anchor), the source text, and the
  matched range. It builds the snippet: from the start when the match is early,
  otherwise from a nearby whitespace/punctuation boundary or with a leading ellipsis,
  so the match lands on the first line. Ranges come from
  `range(of:options: .caseInsensitive)` on the original text, not offsets into a
  lowercased copy.
- `AnimeEntryListRow` takes an optional `searchMatch`:

| Matched field | Row change |
| --- | --- |
| Name | Query highlighted in the title |
| Name translation | Overview slot: `<language>: <name>` |
| Parent series | Overview slot: `Series: <snippet>` |
| Overview | Overview slot: excerpt around the match |
| Overview translation | Overview slot: `Overview (<language>): <snippet>` |
| Notes | Overview slot: `Notes: <snippet>` |
| Episode note | Overview slot: `Episode N note: <snippet>` (series rows include the season) |
| Air date | None |

The original iOS slice passed matches from the search page. The
[002 amendment](002-mac-toolbar-find.md) adds matches to the native Mac library
List during toolbar Find.

## Alternatives & decisions

| Choice | Reason and alternative |
| --- | --- |
| Replace the overview slot | The row has a fixed height and the title wraps to two lines, so an extra row would be clipped for long titles. In a search result the overview is the least useful line. |
| No air-date highlight | Search matches `DateFormatter` medium style while the row shows `.dateTime.year().month().day()`; in ja/zh these differ (`2013/01/10` vs `2013年1月10日`), so there is often nothing in the row to highlight. |
| Character-window snippets | CJK text has no word spaces; a character window with optional boundary snapping works for both scripts. |
| Details only for results | Keeps Mac Find's per-update filtering cost unchanged (046). |

## Validation and acceptance criteria

- Focused app test extending `LibraryMetadataRefreshTests+Search.swift`: match
  source and snippet for an episode-note and an overview match.
- `make build` and the focused test on the booted iPhone simulator.
- Simulator screenshots of search results for a name, overview, notes and episode
  note match.

## Amendments

Implementation deviations (snippet window, season handling, translation choice)
are recorded in [001-action.md](001-action.md).

- Updated 2026-12-01 — Native Mac toolbar Find shows match snippets in List.
  See [002-mac-toolbar-find.md](002-mac-toolbar-find.md).
