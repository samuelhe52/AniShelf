# 053 — Image cache: size and roles: Action Log

## Timeline

| Date | Change | Ref |
| --- | --- | --- |
| 2026-12-06 | Measured cache files and source sizes; a separate session measured the full Mac library at 1.0 and 0.8 and rendered a visual comparison. | — |
| 2026-12-06 | Wrote display images at JPEG 0.8 and removed the gallery poster setting. | `1dbc10a2`, `11e15a39` |
| 2026-12-06 | After a code review, separated sources from display images; the design was settled with a Codex debate thread. | fix: Keep source images apart from the display cache |
| 2026-12-06 | A second review found two regressions: thumbnails added from search kept a one-day expiry, and resized exports no longer worked offline. Fixed both. | fix: Keep source images apart from the display cache |
| 2026-12-06 | A third review found search could still cache a library title's thumbnail first; long-term views now renew what they read to 90 days. | fix: Keep source images apart from the display cache |
| 2026-12-06 | A fourth review found a long-term view showing that thumbnail from memory never renewed it; such memory hits now renew the disk entry once per launch. | fix: Keep source images apart from the display cache |

## Outcome & current state (as of 2026-12-06)

- `MyAnimeList/Sources/Extensions/Kingfisher+Extensions.swift`: `DefaultCacheSerializer.library`.
- `MyAnimeList/Sources/Network/SourceImageCache.swift`: source key, resource, and options.
- `MyAnimeList/Sources/ViewModels/Library/LibraryImageCacheService.swift`:
  `configureCacheWrites()`, the prefetcher's serializer, `imagePrefetchTargets` adding
  `posterFull` everywhere except macOS, `promoteCachedThumbnails` and `promoteCachedImage` (used by prefetch and,
  with automatic prefetch off, by `LibraryStore.prefetchImagesForDefaultBehavior`), and
  `CachedImageKey(sourceURL:)` in `relatedCacheKeys`.
- `MyAnimeList/Sources/Views/Gadgets/KFImageView.swift`: `init(sourceURL:)`, used by
  `PosterSlides`; the memory probe follows the source key; `displayOptions` renews
  long-term reads (`StorageExpiration.isLongTerm`), and `renewDiskEntryAfterMemoryHit`
  renews long-term memory hits.
- `MyAnimeList/Sources/ViewModels/Sharing/SharingCardExportPipeline.swift`: loads
  through `SourceImageCache`.
- `MovieResultItem` and `SeriesResultItem` load `posterImage(.posterThumbnail)`.
- Removed: the `LibraryLongTermGalleryPosterCachingEnabled` key and its backup
  allowlist entry, `LibraryPreferences` load and save, the `LibraryStore` property,
  the `LibraryMetadataRefresher` parameter, the settings row, and its two catalog
  strings.
- Tests: one platform-aware prefetch-target test, the source key in the related-keys
  test, thumbnail promotion, and `SourceImageCacheTests` (full-size source keeps the
  downloaded bytes; a downsampled source stays on disk as JPEG, including when derived
  from a cached full-size source; neither touches the display key).

## Validation

- `make build`, `make build-mac`, and `make test-mac` passed; after the review fixes,
  `make build`, `make build-mac`, and the affected app suites on macOS passed.
- AniShelf Lab on a fresh copy of the live Mac library (147 entries), Lab's image cache
  emptied first:
  - Browsing wrote 360×540 thumbnails of 52–101 KB with a 90-day expiry.
  - Refresh All Metadata prefetched 419 images with none failed: 145 thumbnails
    averaging 83 KB (11.7 MB), 137 backdrops averaging 226 KB (30.2 MB), logos kept as
    PNG (6.8 MB), no gallery posters; 53 MB in all. Lab's previous cache was 69 MB for
    200 files.
  - Three thumbnails set to expire the next day moved to a 90-day expiry after a second
    prefetch.
- Sharing and the poster picker were not driven in the UI; `SourceImageCacheTests`
  covers their cache behavior.

## Deviations from plan

- The plan was written after the first implementation, in the same session.
- Downsampled exports were designed to write the downloaded bytes with
  `.cacheOriginalImage`, then made memory-only because that tripped Kingfisher's
  `CacheCallbackCoordinator` assertion together with `.cacheMemoryOnly`. Review showed
  memory-only broke offline repeat exports, so they now write the resized JPEG.

## Open questions

- Sizes were measured with the macOS encoder (`NSBitmapImageRep`); iOS encodes with
  `jpegData(compressionQuality:)` and was not measured.
- No test asserts that prefetch writes at 0.8; the prefetcher is `fileprivate`.
- The What's New entry with the clear-and-prefetch action is pending for the next
  release.
- Website follow-up: the light and dark iPad `04-library-stats-and-settings.jpeg`
  screenshots in `anishelf-site` still show the removed "Cache Large Gallery Posters"
  row.
- Reading a thumbnail to promote it decodes it; with large libraries this adds work to
  every prefetch. Not measured.
