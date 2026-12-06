# 053 — Image cache: size and roles: Plan

| | |
| --- | --- |
| **Status** | Implemented |
| **Anchor date** | 2026-12-06 |
| **Related** | [036-image-variant-catalog](../036-image-variant-catalog/000-plan.md), [020-native-macos/010-poster-cache-alignment](../020-native-macos/010-poster-cache-alignment.md) |

## Background

While sizing widget images, Claude Code found that the Kingfisher disk cache stored
downsampled images larger than the TMDb files they came from. Every write went
through `DefaultCacheSerializer.default`, whose JPEG `compressionQuality` is 1.0.

Observed in a simulator cache and the Lab cache on 2026-12-06:

| Image | TMDb source | Cached at 1.0 |
| --- | --- | --- |
| List poster (`w500` → 360×540) | 113–184 KB | 260–300 KB |
| Backdrop (`w1280` → 1200×675) | 96–285 KB | 645–890 KB |
| Gallery poster (`original` → 1000×1500) | 0.2–1 MB | 1.1–1.4 MB |

The cache has no size limit (`ImageCache.default` uses `sizeLimit: 0`), library
prefetch keeps every entry's images for 90 days, and Kingfisher renews the expiry
on each disk read (`diskCacheAccessExtendingExpiration` defaults to `.cacheTime`),
so images in use never expire.

A separate session on 2026-12-06 downloaded every prefetched image for Samuel's
Mac library (147 entries, 561 unique variants, gallery posters included) and
encoded them the way the macOS app does:

| Variant | JPEG 1.0 | JPEG 0.8 |
| --- | --- | --- |
| List posters | 38.5 MiB | 11.7 MiB |
| Gallery posters | 182.6 MiB | 55.9 MiB |
| Backdrops | 108.9 MiB | 30.6 MiB |
| Logos (PNG) | 10.0 MiB | 10.0 MiB |
| **Total** | **340.1 MiB** | **108.1 MiB** |

Samuel compared 1.0 and 0.8 side by side with shared zoom and saw no visible
difference.

A code review of the first change then found that one cache served two roles that
need different rules. Kingfisher keys an entry by URL and processor only, not by
serializer, and it derives a missing variant from a cached unprocessed image:

- The poster picker and a Full sharing export loaded the same TMDb original with no
  processor, so they shared one entry. A Full export could read a copy the picker had
  written at 0.8.
- When the gallery variant was missing and the unprocessed original was cached,
  Kingfisher derived the variant and stored it with no original bytes, so
  `DefaultCacheSerializer` fell back to PNG.

Four places loaded unprocessed originals into the display cache: the poster picker's
pages, both search result rows (`EntryMetadata.posterURL` is the original URL), and
sharing.

## Goals

- Write display images at JPEG quality 0.8.
- Keep display images and full-quality sources apart: the display cache holds only
  catalog variants; sources hold the downloaded bytes unchanged.
- Remove the "Cache Large Gallery Posters" setting.

### Non-goals

- A disk size limit: library prefetch exists so the library works offline.
- HEIC: Kingfisher's `ImageFormat` has no HEIC, and 0.8 JPEG already removes most
  of the waste.
- Rewriting or clearing existing cache files at upgrade.

## Design / Approach

**Display cache.**

- `DefaultCacheSerializer.library` (quality 0.8) in
  `MyAnimeList/Sources/Extensions/Kingfisher+Extensions.swift`. PNG sources stay PNG,
  because the serializer keeps the original format.
- `LibraryImageCacheService.configureCacheWrites()` appends it to
  `KingfisherManager.shared.defaultOptions` at launch (`MyAnimeListApp.init`). Library
  prefetch serializes on its own and uses `.library` directly.
- Search result rows load `posterImage(.posterThumbnail)` instead of the original.
- Gallery posters: the setting goes. iOS and iPadOS always prefetch `posterFull`; the
  Mac, which has no Gallery, does not. Gallery cards and the context-menu preview
  cache with `.longTerm`.
- Search writes the library's thumbnail entry with a one-day expiry, and Kingfisher's
  default renewal keeps the expiry an entry was written with. Three reads renew it to 90
  days with `.diskCacheAccessExtendingExpiration(.expirationTime(.longTerm))`: a
  long-term `KFImageView` (library views) reading from disk, or finding the image in
  memory (once per image per launch, since search may have put it there), adding an
  entry with automatic prefetch off, and prefetch. Shorter-lived views keep the default renewal, so
  search never shortens a library image. Prefetch keeps the existence probe for other
  variants.

**Sources.** `SourceImageCache` (`MyAnimeList/Sources/Network/SourceImageCache.swift`)
uses `ImageCache.default` under a `source:` prefixed key with a one-day expiry.

- Full size (the poster picker through `KFImageView(sourceURL:)`, and Full exports)
  writes the downloaded bytes with `preferCacheOriginalData`.
- Downsampled exports write the resized bitmap at JPEG 1.0, so a repeat export works
  offline, as before. A custom serializer keeps it JPEG when Kingfisher derives it from
  a cached full-size source with no original data. They don't also write the downloaded
  bytes, which would add a second, larger file per export.
- `KFImageView`'s memory probe uses the source key in source mode.
- Per-entry eviction (`relatedCacheKeys`) adds the source key of each poster original
  and keeps the plain unprocessed key that earlier builds wrote.

## Alternatives & decisions

| Choice | Reason and alternative |
| --- | --- |
| 0.8 | Visual check found no difference; about a third of the 1.0 size. |
| Sources under a prefixed key in the same cache | Same isolation as a second `ImageCache`, while Settings' size and Clear Cache already cover it. Proposed by the Codex review. |
| Sources keep the downloaded bytes | A Full export uses TMDb's file itself, better than the old 1.0 re-encode and smaller. |
| No content-based serializer (PNG for alpha, JPEG otherwise) | Proposed first, then dropped: a decoded bitmap can carry an alpha channel while opaque, and with the display cache free of new unprocessed originals the PNG derivation only remains as upgrade residue (below). |
| Remove the setting, always prefetch gallery posters on iOS | `a24f3be6` made long-term gallery caching opt-in because of disk cost. At 0.8 a full prefetch with gallery posters (108.1 MiB) is smaller than the previous default without them (157.4 MiB at 1.0). Users who never open the Gallery spend about half of their cache on posters they don't see; accepted. |
| Promote thumbnails by reading them | Kingfisher has no public metadata-only touch. Writing search thumbnails with `.longTerm` instead would keep unadded search results for 90 days. |
| No automatic cache clear at upgrade | It would delete offline images and start a full download unannounced. Old 1.0 files keep being served, and a legacy unprocessed original can still feed a missing display variant once, which then lives 90 days as PNG. The next release's What's New offers the existing "Clear Image Cache and Prefetch" action, as 1.105.0 did. |

## Amendments
