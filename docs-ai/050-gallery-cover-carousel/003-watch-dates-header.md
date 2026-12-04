# 050.003 — Watch dates header

## Context

The redesign dropped the per-card start/finish dates that the old Gallery showed above
each poster. The maintainer considered a customizable caption (a choice of year,
episode progress and start–end dates) and chose a fixed arrangement instead:

- The start and finish dates go back on top, using the old `AnimeEntryDates` pill.
- The caption below keeps the title and "premiere year · episode progress", with
  progress only when it applies.

A later change will let users choose between the classic Gallery and this carousel.
Its settings entry is where this option belongs, so the toggle added here will move
next to that picker.

## Change

- **One header pill.** A single `AnimeEntryDates` pill shows the centered entry. It
  sits directly above the centered poster, follows `currentEntryID` like the caption,
  and does not receive touches, so swipes that start on it still scroll.
- **Space rule.** `LibraryGalleryLayoutPolicy` reserves the pill's height above the
  posters only if the posters stay at least `Layout.minimumBadgeCardWidth` (180 pt)
  wide. Otherwise the header is hidden and the posters keep the full height. In
  practice the landscape iPhone shelf hides it, and portrait and iPad show it. The
  wide-or-narrow decision uses the full height, so reserving the header never flips
  the arrangement. The reserve is a `@ScaledMetric`, so it grows with Dynamic Type.
- **Setting.** "Show Watch Dates" (`LibraryGalleryWatchDatesEnabled`, default on at first; changed to off in [004](004-gallery-style-choice.md))
  sits in Settings › Appearance › Library on iOS. It is included in backups and
  CloudKit sync, like the other library display preferences.

Rejected: a user-configurable caption (which fields, which order). The fixed
arrangement covers the cases that matter and needs no inline editing UI.

## Refs

- `MyAnimeList/Sources/Models/Library/LibraryGalleryLayoutPolicy.swift`: `Input.headerHeight`, `Layout.headerHeight`, `headerTop(in:)`, `posterOffset(in:)`
- `MyAnimeList/Sources/Views/Library/LibraryGalleryView.swift`: header overlay, `@ScaledMetric` reserve of 72 pt (84 pt since [005](005-ipad-layout.md), corrected 2026-12-04)
- `MyAnimeList/Sources/Views/Library/AnimeEntryCard.swift`: poster offset now comes from the layout
- `MyAnimeList/Sources/Views/Library/LibraryProfileSettings/LibraryProfileInterfaceSections.swift`: the toggle
- `MyAnimeList/Sources/Extensions/String+Extensions.swift`: key, added to the backup and CloudKit lists
- `MyAnimeList/Resources/Localizable.xcstrings`: two new strings, with `ja` and `zh-Hans`
- `MyAnimeList/Tests/MyAnimeListTests/LibraryGalleryLayoutPolicyTests.swift`: `watchDatesHeaderNeedsRoomForBadgeSizedPosters`

Validation (Claude Code, 2026-12-04):

- `make test-app-sim APP_TEST_ONLY='MyAnimeListTests/LibraryGalleryLayoutPolicyTests MyAnimeListTests/LibraryCloudSyncPreferencesTests'`
  passed.
- Simulator screenshots:
  - Portrait shows the pill about 12 pt above the centered poster (about 24 pt since [005](005-ipad-layout.md)), and the poster
    keeps its size because portrait posters are limited by width.
  - The pill follows the centered entry ("N/A" without dates; a start date with no
    finish date).
  - Landscape shows no pill.
  - With the preference set to false, there is no pill.
- The settings row itself was not opened on the simulator.
