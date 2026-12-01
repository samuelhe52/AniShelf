# 047.002 — Mac toolbar Find match snippets

## Context

The iOS library search page began showing why each result matched in `8d5293ee`.
The maintainer requested the same feedback in the native Mac toolbar Find, which
filters the current scope in place. The existing cache and observation boundaries
are documented in [046](../046-mac-find-refiltering/000-plan.md).

## Change

In List, a non-name match replaces the compact row's date and episode line with
the same labeled, highlighted snippet as iOS, wrapping to two lines; two lines
still fit beside the 60pt poster, so the row keeps its height. Overview matches use the snippet
without a label. Name matches highlight the title and retain the metadata line.
Air-date matches retain the existing metadata because the two date formats can
differ. This change applies to the native toolbar Find in List.

The snippet window is wider on macOS (keep the text from its start within 24
characters, look back 24 for a sentence end, otherwise keep 14 characters of
context). The first pass reused the iOS window, which was tuned for the single
line left on iOS season rows, and cut more context than the Mac row needed
(maintainer review of the first pass, 2026-12-01).

`MacLibraryFind` computes the filtered display items and their match details in
one cached result. It walks the current display order and uses the first matching
field in `MatchKind` order. The query, display revision, and tracked match inputs
govern reuse and invalidation. List rows receive the cached match for their entry.

## Refs

- `MyAnimeList/Sources/Mac/MacLibraryFind.swift`
- `MyAnimeList/Sources/Mac/MacLibraryList.swift`
- `MyAnimeList/Sources/Views/Gadgets/AnimeEntryListRow.swift`
- `MyAnimeList/Tests/MyAnimeListTests/MacLibrarySelectionTests.swift`

## Validation

- `make build-mac` passed with Xcode 27.2. `make test-app-mac`
  with `MacLibrarySelectionTests` and `LibraryMetadataRefreshTests` passed all
  27 tests on macOS 27.2.1. The extended Find test covers display order, field
  priority, the title highlight range, edits to matched text, and clearing.
- A manual pass launched the 800-entry fixture with `make run-mac`. Title matches
  kept the date and episode count. Overview, Notes, episode-note, and translated
  name matches showed the expected snippets and highlights. The Notes and French
  name cases used temporary data in eight fixture entries. Grid kept its existing
  cards for the same query, and clearing in List restored all 800 rows and their
  metadata. The app window was captured for each case.
- Temporary logging compared the observed inputs of the previous Bool matcher and
  the snippet cache in the same run. Each of five queries scanned the 800 items
  once at display revision 0. Eleven selection steps caused zero extra scans and
  zero invalidations from either observer. Switching to Grid and back produced
  four cache hits. Switching to Seasonal with the episode-note query active
  performed one scan of 169 items at display revision 1. The temporary logging
  and fixture data were removed after the pass.
- After the maintainer's review: the two-line snippet and wider macOS window
  were added, and the snippet test's fixture text was lengthened so it holds on
  both platforms. `make build-mac` passed; `make test-app-mac` with
  `MacLibrarySelectionTests` and `LibraryMetadataRefreshTests` passed 27 tests;
  `LibraryMetadataRefreshTests` passed on the iPhone simulator. The maintainer
  verifies the Mac UI manually.
