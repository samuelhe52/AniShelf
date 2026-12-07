# 050.004 — Gallery style choice

## Context

The maintainer wants users to choose between the classic Gallery (the paging shelf
replaced in `d1c16e9d`) and the carousel. "Show Watch Dates"
([003](003-watch-dates-header.md)) applies only to the carousel, so it belongs next to
this choice.

## Change

- **Setting.** `LibraryGalleryStyle` (`carousel`, `classic`) is stored under
  `LibraryGalleryStyle`. Default: `carousel`. It is included in backups and CloudKit
  sync, like the other library display preferences. In Settings › Library on iOS,
  a "Gallery Style" menu row shows it. "Show Watch Dates" appears only while the
  carousel is selected. An `.animation(value:)` on the settings stack makes the
  row fade in and out as the style changes, and the rows below slide with it.
- **Watch dates default off.** At the maintainer's request, "Show Watch Dates" now
  defaults to off.
- **Classic restored under its own names.** The pre-`d1c16e9d` code comes back
  unchanged apart from renaming:
  - `LibraryGalleryView` → `LibraryClassicGalleryView`
  - `AnimeEntryCard` → `ClassicGalleryPosterCard`
  - `LibraryGalleryLayoutPolicy` → `LibraryClassicGalleryLayoutPolicy`, with its
    tests
  The carousel types keep their current names. The classic view keeps its per-card
  `AnimeEntryDates` header, which it always showed.
- **Routing.** `LibraryView` picks the view for `.gallery` from the style. Vertical
  scene padding stays as each look had it: always for classic, dropped at compact
  vertical size for the carousel. The view-style menu still offers a single
  "Gallery".

Rejected: making the classic look a fourth `LibraryViewStyle`. It is a look of the
same browsing mode and shares the bookmark and paging behavior; a fourth top-level
style would crowd the view-style menu and the per-window browse state.

## Refs

- `MyAnimeList/Sources/Views/Library/LibraryViewStyle.swift`: `LibraryGalleryStyle`
- `MyAnimeList/Sources/Views/Library/LibraryView.swift`: routing
- `MyAnimeList/Sources/Views/Library/LibraryClassicGalleryView.swift`,
  `MyAnimeList/Sources/Views/Library/ClassicGalleryPosterCard.swift`,
  `MyAnimeList/Sources/Models/Library/LibraryClassicGalleryLayoutPolicy.swift`,
  `MyAnimeList/Tests/MyAnimeListTests/LibraryClassicGalleryLayoutPolicyTests.swift`:
  restored from `d1c16e9d^`
- `MyAnimeList.xcodeproj/project.pbxproj`: the restored test file is excluded from
  both app targets, like the other unit tests
- `MyAnimeList/Sources/Views/Library/LibraryProfileSettings/LibraryProfileInterfaceSections.swift`:
  the menu row, and the conditional toggle
- `MyAnimeList/Sources/Extensions/String+Extensions.swift`: key, added to the backup
  and CloudKit lists
- `MyAnimeList/Resources/Localizable.xcstrings`: "Gallery Style", "Carousel" and
  "Classic", with `ja` and `zh-Hans`

Validation (Claude Code, 2026-12-04):

- `make test-app-sim APP_TEST_ONLY='MyAnimeListTests/LibraryGalleryLayoutPolicyTests MyAnimeListTests/LibraryClassicGalleryLayoutPolicyTests MyAnimeListTests/LibraryCloudSyncPreferencesTests'`
  passed.
- `make build-mac` succeeded.
- On the simulator:
  - With the stored style set to `classic`, the library shows the classic Gallery,
    including its per-card dates pill.
  - Settings › 表示と操作 shows "Gallery Style: Classic" with no watch dates toggle.
  - Choosing Carousel in the menu shows the toggle.
  - Closing settings shows the carousel without a relaunch.
