# 015.006 — Search add destination

## Context

On 2026-11-13 the maintainer approved choosing a category beside the search add
action, with a remembered default. Some users expect additions made from
category A to join A; others collect uncategorized entries first.

## Decisions

- The default is No Category, with Current Category offered in Library &
  Tracking settings. The preference is stored on the device, so CloudKit and the
  entry schema are unchanged.
- Search takes the opening window's category when it opens. Changing the
  destination during a search never changes the default. Regular search and
  batch add share one destination.
- Only new entries and explicitly restored hidden entries join the destination.
  Visible duplicates and generated hidden parents keep their memberships. The
  destination is checked again after the metadata fetch, since another window
  may have deleted it.
- After adding, the library follows the destination
  ([007](007-search-add-review-fixes.md)).

## Alternatives

Always inheriting the active category would break the uncategorized-inbox
workflow. A confirmation dialog would add a step to every add. A visible,
editable destination with a stable default suits both groups.

## Current state

Implemented 2026-11-13; corrected in [007](007-search-add-review-fixes.md) and
extended to several categories in [008](008-search-add-multiple-categories.md).
Focused simulator tests, `make build-mac`, and simulator UI checks passed.

If the website shows the search or settings screens, its screenshots in
`../anishelf-site` need refreshing for the feature announcement.
