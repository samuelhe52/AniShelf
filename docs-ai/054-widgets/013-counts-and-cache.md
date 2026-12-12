# 054.013 — Circular counts and shelf artwork caching

## Context

The [circular accessory](003-lock-screen.md) counted the first 40 Up Next rows. It
could undercount a busy day, lose the zero after the last airing or show zero
indefinitely after an empty refresh. Separately, [full shelf export](010-full-shelf.md)
limited concurrent decoding, but Kingfisher promoted each disk hit into the app's
memory cache. Decoded images could outlive their batch.

## Change

- Up Next publishes [Week Ahead](009-week-and-picks.md) coverage even when installed
  alone. Only Week Ahead requests thumbnail slots for the daily groups. The circular
  accessory uses the first local day's count and schedules changes at exact airtimes,
  day boundaries and expiry. Missing coverage, including from older snapshots, shows
  a dash. The list still stops at 40 rows.
- Widget reads reuse existing Kingfisher memory and disk entries and skip new memory
  insertions. The app's own reads retain their usual behavior. The extension still
  reads only exported files.
- The writer lists filenames and checks sizes only for artwork charged to the shared
  5 MB budget. It retires obsolete references before removing files. Batches that
  only add artwork publish once, after writing the images. Shelf storage still
  scales with the selection, up to 72,000 bytes per distinct exported shelf image.

## Validation

- Simulator tests covered 41 episodes today, four simultaneous airings beyond the row
  limit, a missing day, expiry, cache reuse and oversized legacy files.
- With 64 disk hits on 1200 × 675 JPEGs, Kingfisher reported 207,360,000 bytes of
  added memory cache cost before the change and zero after. This measures cache
  accounting only.
- A 2,048-title simulator probe used 48,000 bytes of synthetic artwork per title,
  excluding downloads and Vision. Initial publication took 4.63 seconds before and
  1.67 seconds after. Repeat publication took 0.60 and 0.11 seconds respectively,
  with no new image requests. These are single runs.
- On the simulator's 147-title library, relaunching restored one missing backdrop
  byte-for-byte and left the other 165 image files untouched. The circular count
  and memory pressure under a large export still need physical iPhone validation.
