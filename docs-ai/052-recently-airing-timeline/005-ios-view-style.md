# 052.005 — The iOS timeline as a library view style

## Context

The iOS sheet opened from a library toolbar button. With it, the top-right group held
Select, Recently Airing and Library Settings; Samuel found three too many. Moving the
button into the bottom bar left it beside Search, which then felt cluttered. Samuel
chose to make the timeline a library view style instead and drop the sheet on iOS;
the Mac stays as it is.

## Change

| Choice | Reason and alternative |
| --- | --- |
| `LibraryViewStyle.airing`, named "Timeline" in the View Style menu and the toolbar title | Samuel: "Recently Airing" was too long. The Mac sidebar keeps "Recently Airing". |
| The Mac shows `.airing` as List, as it shows Gallery as Grid | The style is shared with the window scope and its seeded preference; the Mac's timeline is a sidebar destination, not a style. |
| The toolbar title becomes "Timeline" over the week summary that the Mac shows as its window subtitle (`AiringTimelineSummary`, moved from the Mac file) | The library count does not describe the page. |
| Refresh takes Select's slot, in `LibraryToolbar`; Settings stays last | Select does not apply to the timeline, as in Gallery. Items the page adds to the toolbar land after the library's, so a page-owned Refresh sat right of Settings. Refresh no longer re-reads the date first; day-change notifications and returning to the app still do. |
| Today replaces the browse menu in the bottom bar's centre; Close is gone | Filters and sort do not apply to the timeline. Replaces 003's Today at the bottom trailing end. |
| The category strip hides, and the timeline ignores categories | As in Gallery, and as the Mac timeline. |
| "Open" on the episode card opens the entry after the card's sheet has gone | On iPhone the entry opens in a sheet of its own. |
| On iPad the page is a 720 pt column, centred | The rows keep their iPhone sizes; the sheet had about this width. |

Rejected: Recently Airing paired with View Style at the bottom leading end. The bar
put any second bottom-bar item beside Search, even inside one `ToolbarItemGroup`.

## Validation

On the iPhone 18 Pro simulator (iOS 27.2), Claude Code checked the style switch both
ways, the title and toolbar items, launching into the style, and opening an entry from
the episode card; Samuel checked the title animation. `make build-mac` passed. iPad
and iPhone Duo were not run.

## Open questions

- On a style switch the new toolbar title flies in from the bar's top-left corner;
  Samuel treats it as pre-existing and left it. `.geometryGroup()`, and clearing the
  animation on the title with a fade transition that carries its own animation, did
  not change it. Keeping both titles mounted and fading their opacity stopped it, but
  the wider title then moved the shown one; that was rejected as a workaround.
- The day strip sometimes opens off centre (for example on Nov 24 instead of today),
  including when the schedule is already loaded. Not diagnosed.

## Refs

- `b5314222` (code), `64a71443` (lighter row time, from the same review)
- `MyAnimeList/Sources/Views/Library/LibraryViewStyle.swift`
- `MyAnimeList/Sources/Views/Library/LibraryView.swift`
- `MyAnimeList/Sources/Views/Library/LibraryToolbar.swift`
- `MyAnimeList/Sources/Views/Library/AiringTimeline/AiringTimelinePage.swift`
- `MyAnimeList/Sources/Mac/MacLibraryView.swift`
