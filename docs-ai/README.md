# AniShelf design and decision records

This directory records why AniShelf is built this way and what actually shipped.
Use the [workflow](workflow.md) for substantial new features and decision-shaping
fixes. Ordinary tasks do not need numbered documentation.

## Index

Entries 001–012 and 014 were backfilled on 2026-10-07: their plans are
retrospective, and their action records were assembled from source and local Git
history without running tests or runtime checks. For those entries, Implemented
means the recorded scope is present in the inspected source, not that every
historical runtime scenario was rerun. Entry 010 remains an unimplemented proposal.

| ID | Anchor date | Topic / plan | Status | Outcome |
| --- | --- | --- | --- | --- |
| 001 | 2026-05-30 | [Selective library sync](001-selective-library-sync/000-plan.md) | Implemented (retrospective) | [Action](001-selective-library-sync/001-action.md) |
| 002 | 2026-06-13 | [Image-path storage and bounded rendering](002-image-path-storage/000-plan.md) | Implemented (retrospective) | [Action](002-image-path-storage/001-action.md) |
| 003 | 2026-06-19 | [Persistent-store recovery](003-persistent-store-recovery/000-plan.md) | Implemented (retrospective) | [Action](003-persistent-store-recovery/001-action.md) |
| 004 | 2026-07-11 | [Respectful review prompts](004-respectful-review-prompts/000-plan.md) | Implemented (retrospective) | [Action](004-respectful-review-prompts/001-action.md) |
| 005 | 2026-07-13 | [Adaptive library and detail ownership](005-adaptive-library/000-plan.md) | Implemented (retrospective) | [Action](005-adaptive-library/001-action.md) |
| 006 | 2026-08-09 | [Broadcast resolution and device-local reminders](006-broadcast-and-reminders/000-plan.md) | Implemented (retrospective) | [Action](006-broadcast-and-reminders/001-action.md) |
| 007 | 2026-08-25 | [Background sync suspension safety](007-background-sync-safety/000-plan.md) | Implemented (retrospective) | [Action](007-background-sync-safety/001-action.md) |
| 008 | 2026-09-27 | [Multi-window presentation](008-multi-window-presentation/000-plan.md) | Implemented (retrospective); sharing boundary superseded by 028 | [Action](008-multi-window-presentation/001-action.md), [audit backlog](008-multi-window-presentation/002-audit-backlog.md) |
| 009 | 2026-09-27 | [Cloud sync convergence and partial failures](009-cloud-sync-correctness/000-plan.md) | Implemented (retrospective) | [Action](009-cloud-sync-correctness/001-action.md) |
| 010 | 2026-09-27 | [Reusable selective sync package](010-selective-sync-package/000-plan.md) | Planned | — |
| 011 | 2026-09-28 | [Parent-preserving library deletion](011-parent-preserving-deletion/000-plan.md) | Implemented (retrospective) | [Action](011-parent-preserving-deletion/001-action.md) |
| 012 | 2026-10-03 | [Rewatch tracking and clocked progress resets](012-rewatch-tracking/000-plan.md) | Implemented (retrospective) | [Action](012-rewatch-tracking/001-action.md) |
| 013 | 2026-10-07 | [Curated decision records](013-documentation-workflow/000-plan.md) | Implemented | [Action](013-documentation-workflow/001-action.md) |
| 014 | 2026-06-20 | [Library multi-selection rendering invariants](014-multiselect-invariants/000-plan.md) | Implemented (retrospective) | [Action](014-multiselect-invariants/001-action.md), [002](014-multiselect-invariants/002-store-display-cache.md) |
| 015 | 2026-10-13 | [Library categories](015-library-categories/000-plan.md) | Implemented | [Action](015-library-categories/001-action.md), [optional sticky strip](015-library-categories/002-sticky-category-strip.md), [interactive reordering](015-library-categories/003-interactive-tab-reordering.md), [highlight without matched geometry](015-library-categories/004-selection-highlight-without-matched-geometry.md), [page-style animation isolation](015-library-categories/005-page-insertion-after-scrolling.md), [search add destination](015-library-categories/006-search-add-destination.md), [search add review fixes](015-library-categories/007-search-add-review-fixes.md), [search add to multiple categories](015-library-categories/008-search-add-multiple-categories.md) |
| 016 | 2026-10-13 | [Settings hub](016-settings-hub/000-plan.md) | Implemented | [Action](016-settings-hub/001-action.md), [visual review](016-settings-hub/002-visual-review.md), [inline language](016-settings-hub/003-inline-language.md), [section palette](016-settings-hub/004-section-palette.md), [iPad workspace](016-settings-hub/005-ipad-workspace.md), [palette strength](016-settings-hub/006-palette-strength.md), [opening animation](016-settings-hub/007-opening-animation.md) |
| 017 | 2026-10-14 | [CloudKit zone lifecycle and account errors](017-cloud-zone-lifecycle/000-plan.md) | Implemented | [Action](017-cloud-zone-lifecycle/001-action.md) |
| 018 | 2026-10-15 | [Default poster language and onboarding language step](018-poster-language/000-plan.md) | Implemented | [Action](018-poster-language/001-action.md), [language page](018-poster-language/002-language-page.md) |
| 020 | 2026-10-15 | [Native macOS feasibility and migration options](020-native-macos/000-plan.md) | Implemented on `feat/native-macos`; local production export corrected on `main` | [Action](020-native-macos/001-action.md), [002](020-native-macos/002-implementation-decisions.md), [slice 1](020-native-macos/003-slice-1-native-build.md), [slice 2](020-native-macos/004-slice-2-mac-shell.md), [slice 3](020-native-macos/005-slice-3-feature-parity.md), [slice 4](020-native-macos/006-slice-4-polish.md), [boundary refactor](020-native-macos/007-platform-boundary-refactor.md), [Mac-native UI](020-native-macos/008-mac-native-ui.md), [local production export](020-native-macos/009-local-production-export.md), [poster cache alignment](020-native-macos/010-poster-cache-alignment.md), [quit without iCloud wait](020-native-macos/011-quit-without-icloud-wait.md) |
| 021 | 2026-10-16 | [Mac selection and inspector model](021-mac-selection-model/000-plan.md) | Implemented on `feat/native-macos` | [Action](021-mac-selection-model/001-action.md), [Selection work](021-mac-selection-model/002-hidden-inspector-work.md) |
| 022 | 2026-10-17 | [Separate Mac and iOS library roots](022-mac-library-root-split/000-plan.md) | Implemented on `feat/native-macos` (`129150c`) | [Action](022-mac-library-root-split/001-action.md) |
| 023 | 2026-10-17 | [Store-owned library display cache](023-library-display-cache/000-plan.md) | Implemented on `feat/native-macos` (`80300c5`) | [Action](023-library-display-cache/001-action.md) |
| 024 | 2026-10-17 | [Mac inspector entry switch without a flash](024-inspector-entry-switch/000-plan.md) | Implemented on `feat/native-macos` (`c4cab57`) | [Action](024-inspector-entry-switch/001-action.md) |
| 025 | 2026-10-17 | [Mac tracking inspector layout](025-mac-tracking-inspector-layout/000-plan.md) | Implemented on `feat/native-macos` (`ab61824`) | [Action](025-mac-tracking-inspector-layout/001-action.md), [picker alignment](025-mac-tracking-inspector-layout/002-status-picker-layout.md) |
| 026 | 2026-10-17 | [Library fixture and performance benchmarks](026-library-performance-benchmarks/000-plan.md) | Implemented on `feat/native-macos` (`1622953`) | [Action](026-library-performance-benchmarks/001-action.md) |
| 027 | 2026-10-17 | [Mac inspector grid reflow](027-mac-inspector-grid-reflow/000-plan.md) | Implemented — maintainer accepted | [Runtime diagnosis](027-mac-inspector-grid-reflow/001-action.md), [Endpoint reflow](027-mac-inspector-grid-reflow/004-endpoint-transition.md) |
| 028 | 2026-10-18 | [Window state ownership](028-window-state-ownership/000-plan.md) | Implemented — maintainer accepted | [Action](028-window-state-ownership/001-action.md), [local browse preferences](028-window-state-ownership/002-local-browse-preferences.md) |
| 029 | 2026-10-18 | [Half-star scores](029-half-star-scores/000-plan.md) | Implemented — maintainer accepted | [Action](029-half-star-scores/001-action.md) |
| 030 | 2026-10-20 | [Open In Infuse and Kazumi](030-open-in-players/000-plan.md) | Implemented; Bangumi mapping deferred | [Action](030-open-in-players/001-action.md), [remember last choice](030-open-in-players/003-remember-last-choice.md) |
| 031 | 2026-10-22 | [iPhone Duo adaptation](031-iphone-duo-adaptation/000-plan.md) | Implemented — maintainer accepted; known glass limitation | [Action](031-iphone-duo-adaptation/001-action.md), [Empty inspector column](031-iphone-duo-adaptation/002-empty-inspector-column.md), [native host migration](031-iphone-duo-adaptation/003-native-host-migration.md), [vertical library toolbar](031-iphone-duo-adaptation/004-vertical-library-toolbar.md), [native inspector adaptation](031-iphone-duo-adaptation/005-native-inspector-adaptation.md), [accepted folded glass limitation](031-iphone-duo-adaptation/006-folded-inspector-glass-limitation.md) |
| 032 | 2026-10-23 | [Mac detail header modes](032-mac-detail-header/000-plan.md) | Implemented; fixture UI reviewed | [Action](032-mac-detail-header/001-action.md) |
| 033 | 2026-10-26 | [Episode notes with scope chips](033-episode-notes/000-plan.md) | Implemented; production sync unverified | [Action](033-episode-notes/001-action.md), [unified editor](033-episode-notes/002-unified-placeholder-editor.md), [compact strip and macOS fade](033-episode-notes/003-compact-strip-and-macos-fade.md), [Overall default](033-episode-notes/004-overall-default-without-episode-notes.md), [scope swipes](033-episode-notes/005-swipe-scope-navigation.md), [return to All](033-episode-notes/006-return-to-all.md), [unselected overview](033-episode-notes/007-unselected-overview.md), [Discard session edits](033-episode-notes/008-discard-session-edits.md), [caret reveal](033-episode-notes/009-inline-caret-reveal.md) |
| 034 | 2026-10-28 | [AI integration](034-ai-integration/000-plan.md) | In progress — foundation, settings, and described categories (with the sieve review) | [Foundation](034-ai-integration/002-foundation.md), [reasoning off](034-ai-integration/003-reasoning-off.md), [settings and described categories](034-ai-integration/004-settings-and-described-categories.md), [category sieve](034-ai-integration/005-category-sieve.md), [Bailian and DeepSeek](034-ai-integration/006-bailian-and-deepseek.md) |
| 035 | 2026-10-30 | [Single-entry category assignment](035-single-entry-categories/000-plan.md) | Implemented — maintainer accepted | [Action](035-single-entry-categories/001-action.md), [review fixes](035-single-entry-categories/002-maintainer-review.md) |
| 036 | 2026-10-30 | [Image variant catalog](036-image-variant-catalog/000-plan.md) | Implemented; runtime pass and release What's New entry pending | [Action](036-image-variant-catalog/001-action.md) |
| 037 | 2026-10-31 | [View-style transition under the top bars](037-view-style-transition-under-bars/000-plan.md) | Implemented — maintainer accepted | [Action](037-view-style-transition-under-bars/001-action.md) |
| 038 | 2026-10-31 | [Library scroll bookmark](038-library-scroll-bookmark/000-plan.md) | Implemented — maintainer checked iOS and Mac | [Action](038-library-scroll-bookmark/001-action.md) |
| 039 | 2026-10-31 | [Library membership changes drive save refreshes](039-library-save-invalidation/000-plan.md) | Implemented | [Action](039-library-save-invalidation/001-action.md) |
| 040 | 2026-10-31 | [Per-entry library display updates](040-per-entry-display-updates/000-plan.md) | Implemented | [Action](040-per-entry-display-updates/001-action.md) |
| 041 | 2026-11-10 | [Mac inspector selection latency](041-mac-inspector-selection-latency/000-plan.md) | Implemented | [Action](041-mac-inspector-selection-latency/001-action.md), [detail deletion lifetime](041-mac-inspector-selection-latency/002-detail-deletion-lifetime.md) |
| 042 | 2026-11-20 | [Mac screen saver](042-mac-screen-saver/000-plan.md) | Implemented | [Action](042-mac-screen-saver/001-action.md), [slice 1](042-mac-screen-saver/002-slice-1-saver-and-host-gate.md), [slice 2](042-mac-screen-saver/003-slice-2-snapshot-publisher.md), [slice 3](042-mac-screen-saver/004-slice-3-settings-pane.md), [revision](042-mac-screen-saver/005-export-speed-and-pane-revision.md), [rows and details](042-mac-screen-saver/006-preview-rows-and-details.md), [uninstall and more details](042-mac-screen-saver/007-uninstall-thumbnail-and-more-details.md), [slide typography](042-mac-screen-saver/008-slide-typography.md), [category scope](042-mac-screen-saver/009-category-scope.md), [build ID](042-mac-screen-saver/010-saver-build-id.md), [Cover Wall shuffle](042-mac-screen-saver/011-cover-wall-shuffle-bag.md), [reshuffle](042-mac-screen-saver/012-slideshow-reshuffle.md), [Your Score](042-mac-screen-saver/013-user-score-detail.md), [one snapshot version](042-mac-screen-saver/014-single-snapshot-version.md), [Timeline chronology](042-mac-screen-saver/015-timeline-chronology-and-pacing.md), [Timeline date options](042-mac-screen-saver/016-timeline-date-options.md), [idea backlog](042-mac-screen-saver/backlog.md) |
| 043 | 2026-11-21 | [AniShelf Lab on macOS](043-mac-lab/000-plan.md) | Implemented | [Action](043-mac-lab/001-action.md), [Lab TMDb key](043-mac-lab/002-lab-tmdb-keychain.md) |
| 044 | 2026-11-21 | [Screen saver layout unification](044-screen-saver-layout-unification/000-plan.md) | Implemented | [Action](044-screen-saver-layout-unification/001-action.md), [layout notes](044-screen-saver-layout-unification/layout-notes.md), [Poster line caps](044-screen-saver-layout-unification/002-poster-line-limits.md) |
| 045 | 2026-11-28 | [App icon Liquid Glass appearances](045-app-icon-liquid-glass/000-plan.md) | Implemented | [Action](045-app-icon-liquid-glass/001-action.md), [tinted contrast](045-app-icon-liquid-glass/002-tinted-contrast.md), [flat artwork and vector mask](045-app-icon-liquid-glass/003-flat-artwork-vector-mask.md) |
| 046 | 2026-12-01 | [Mac Find refiltering](046-mac-find-refiltering/000-plan.md) | Implemented | [Action](046-mac-find-refiltering/001-action.md) |
| 047 | 2026-12-01 | [Library search match snippets](047-library-search-match-snippets/000-plan.md) | Implemented | [Action](047-library-search-match-snippets/001-action.md), [Mac toolbar Find](047-library-search-match-snippets/002-mac-toolbar-find.md) |
| 048 | 2026-12-01 | [Episode bookmarks](048-episode-bookmarks/000-plan.md) | Implemented | [Action](048-episode-bookmarks/001-action.md) |
| 049 | 2026-12-01 | [Detail sheet Cancel and Done](049-detail-sheet-dismissal/000-plan.md) | Implemented | [Action](049-detail-sheet-dismissal/001-action.md) |
| 050 | 2026-12-03 | [Gallery cover carousel](050-gallery-cover-carousel/000-plan.md) | Implemented | [Action](050-gallery-cover-carousel/001-action.md), [render-only transforms](050-gallery-cover-carousel/002-visualeffect-transforms.md), [watch dates header](050-gallery-cover-carousel/003-watch-dates-header.md), [gallery style choice](050-gallery-cover-carousel/004-gallery-style-choice.md), [iPad layout](050-gallery-cover-carousel/005-ipad-layout.md), [inspector scroll viewport](050-gallery-cover-carousel/006-inspector-scroll-viewport.md) |
| 051 | 2026-12-04 | [Rich airing notification card](051-rich-airing-notification/000-plan.md) | Implemented; device delivery unverified | [Action](051-rich-airing-notification/001-action.md) |
| 052 | 2026-12-05 | [Recently Airing timeline](052-recently-airing-timeline/000-plan.md) | Implemented; entry-driven data in [002](052-recently-airing-timeline/002-entry-driven-data.md), UI review in [003](052-recently-airing-timeline/003-ui-review.md), Mac inspector page in [004](052-recently-airing-timeline/004-mac-inspector-page.md), iOS view style in [005](052-recently-airing-timeline/005-ios-view-style.md), episode card in the detail host in [006](052-recently-airing-timeline/006-episode-in-detail-host.md), iPad inspector motion in [007](052-recently-airing-timeline/007-ipad-inspector-motion.md), iOS title transitions in [008](052-recently-airing-timeline/008-ios-title-transitions.md), leading Timeline title in [009](052-recently-airing-timeline/009-leading-timeline-title.md), release reload fixes in [010](052-recently-airing-timeline/010-release-reload.md), shared gateway retries in [011](052-recently-airing-timeline/011-tvmaze-gateway-retry.md), Timeline reload feedback in [012](052-recently-airing-timeline/012-reload-feedback.md), and native pull refresh in [013](052-recently-airing-timeline/013-native-pull-refresh.md); iPad runtime unverified | [Action](052-recently-airing-timeline/001-action.md), toolbar and pull animation [014](052-recently-airing-timeline/014-toolbar-refresh-animation.md) |
| 053 | 2026-12-06 | [Image cache: size and roles](053-image-cache/000-plan.md) | Implemented | [Action](053-image-cache/001-action.md) |
| 054 | 2026-12-07 | [Widgets](054-widgets/000-plan.md) | Implemented; signed build needs the App Group on the provisioning profiles | [Action](054-widgets/001-action.md), [Up Next](054-widgets/002-up-next.md), [Lock Screen](054-widgets/003-lock-screen.md), [library widgets](054-widgets/004-library-widgets.md), [interactions](054-widgets/005-interactions.md), [design review](054-widgets/006-design.md), [+1 removed](054-widgets/007-remove-plus-one.md) |

## Find a contract or source

- [Adaptive library requirements](005-adaptive-library/requirements/adaptive-library-experience/spec.md).
- [Adaptive modal requirements](005-adaptive-library/requirements/adaptive-modal-presentations/spec.md).
- [Recovery requirements](003-persistent-store-recovery/historical/specs/persistent-store-recovery/spec.md).
- [Known legacy schema bridge](003-persistent-store-recovery/002-legacy-schema-bridge.md).
- [Why shipped schema versions must never change in place](003-persistent-store-recovery/003-v279-schema-collision.md).
- [Broadcast availability policy](006-broadcast-and-reminders/broadcast-availability-policy.md).
- [Why reminders use individual occurrences](006-broadcast-and-reminders/recurring-notifications-rationale.md).
- [Reusable sync package design and pending stages](010-selective-sync-package/design.md).
- [Migration inventory and provenance](013-documentation-workflow/migration-inventory.md).

## Read historical sources carefully

The retained requirements are behavioral references; editing them needs no special
CLI. `historical/` attachments preserve older source documents, findings, and task
lists. Their original dates and statuses remain intact, except for relocated Markdown
links. A parent action record explains later changes and known differences.

Source inspection establishes implemented structure. Memory can recover motives
but is identified as recollection; it is not substituted for runtime observation.
Historical test reports are preserved as reports, not claimed as tests run today.

Public tutorials and images remain under `docs/`; root READMEs and privacy policy
retain their public paths. Operational asset READMEs remain with their packages.
