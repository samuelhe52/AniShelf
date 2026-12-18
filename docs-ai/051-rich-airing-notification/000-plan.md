# 051 — Rich airing notification card: Plan

| Field | Value |
| --- | --- |
| Status | Implemented; device delivery unverified |
| Anchor date | 2026-12-04 |
| Origin | Samuel, after reviewing the Rich Notification part of PR #33 (`feat/airing-timeline`); design accepted through an HTML plan review on 2026-12-04 |
| Related | [006-broadcast-and-reminders](../006-broadcast-and-reminders/000-plan.md) |

## Background

Airing reminders ([006](../006-broadcast-and-reminders/000-plan.md)) are local
notifications that `AiringReminderManager` schedules from TVMaze's next-episode
instant. The banner shows the series title and a body such as
`S01E09 airs in 15 minutes.`; a tap opens the entry detail through
`AiringReminderCoordinator.pendingRoute`.

PR #33 added a rich long-press card with an episode still, title, and synopsis from
TMDb. It was rejected for this design because:

- it fetched TMDb episode data with TVMaze's season and episode numbers, which differ
  from TMDb numbering for split-cour shows, so the card could show the wrong episode;
- every scheduling pass made up to 64 serial TMDb requests;
- episode content was frozen at scheduling time, often days before TMDb had it.

Samuel ruled out cross-referencing TVMaze and TMDb episodes, ruled out TVMaze-only
episode content because TVMaze is not localized, and asked for persisted data only,
with no live fetching.

## Goals

- Long-pressing an airing reminder on iOS shows a series card: poster, the
  library's series title, a status line (airs soon / airing now / aired), the air
  time, and the user's watch progress.
- The card and banner use only data the app already has locally when it schedules
  the reminder. Scheduling makes no new network request.
- The banner text stays as it is today and gains the poster as a thumbnail.
- On macOS the banner gains the poster thumbnail only.

### Non-goals

- Episode title, synopsis, or still from any provider; any TVMaze↔TMDb episode
  mapping.
- Network access in the extension or a Notification Service Extension.
- An App Group or shared keychain.
- An action button on the card ("View in AniShelf"): a tap already opens the app.
- The Recently Airing timeline, the episode detail sheet, or any other PR #33 part.
- Changes to reminder timing, the 64-request cap, or background refresh.

## Design / approach

### Card data snapshot

- New `AiringReminderCardSnapshot` (proposed, in
  `MyAnimeList/Sources/Notifications/AiringReminderCard.swift`):
  `posterPath: String?`, `watchedEpisodeCount: Int?`, `episodeCount: Int?`.
- `AiringReminderRequest` gains `card: AiringReminderCardSnapshot?`. It takes part in
  the request's `Equatable`, so `replaceRequests` (which re-adds requests that differ
  from the pending ones) refreshes changed cards on the next pass with no new trigger.
- `AiringReminderPayloadKey` gains `posterPath`, `watchedEpisodeCount`, and
  `episodeCount`. `SystemAiringReminderCenter.add` writes them, and
  `request(from:)` reads them back, so pending requests compare correctly.
- `AiringReminderManager` is an actor without library access. `LibraryStore` registers
  a `@MainActor` card provider on `AiringReminderCoordinator.shared` at init; the
  manager awaits it in `makeRequest` and `rebuildPendingRequests`. The provider:
  - looks up the entry with `LibraryRepository.existingEntry(identityRawID:)`;
  - takes progress by the Gallery caption's rule (shared `EpisodeProgressDisplay`):
    episodes watched summed across seasons, only while tracking is on and the entry is
    Watching, against the entry's own episode total (originally planned as the
    subscribed season's progress; see Amendments);
  - records `selectedPosterPath` only when the poster is in the Kingfisher disk cache,
    so a later cache hit changes the snapshot and triggers a replacement.
- If the provider is not registered (a background launch before `LibraryStore`
  exists) or returns nil for an entry that still exists, the pass reuses the `card` of
  the pending request it replaces. A pass must never strip a card.
- Progress refreshes only on existing scheduling passes (launch, foreground,
  background refresh, reminder settings changes). It can lag by an episode if the
  user does not reopen the app.

### Poster attachment

- `SystemAiringReminderCenter.add` builds a `UNNotificationAttachment` from the cached
  poster: the `posterThumbnail` variant first, then `posterFull`, read from the disk
  cache only, downsampled to at most 540 px wide, written as a JPEG copy to a
  temporary file (the system moves the file). A miss or failure means no attachment;
  it never downloads.
- The same attachment gives the banner thumbnail on iOS and macOS, and gives the
  content extension the image bytes without an App Group.

### Content extension (iOS only)

- New target `AiringNotificationContent` (proposed path `AiringNotificationContent/`),
  bundle ID `com.samuelhe.MyAnimeList.AiringNotificationContent`, embedded in the iOS
  app only, deployment target matching the iOS app.
- Category `AniShelf.AiringReminder`, no actions, registered at launch next to the
  notification delegate setup in `LibrarySyncNotificationBridge`.
  `notificationContent(for:)` sets the category on every request.
- `Info.plist`: `UNNotificationExtensionCategory`,
  `UNNotificationExtensionDefaultContentHidden = YES`, and an initial size ratio.
- `NotificationViewController.didReceive(_:)` reads `content.title`, the payload, and
  the poster attachment (security-scoped access), then hosts a SwiftUI card view.
- The status line and time are computed when the card appears, from `airStamp`:
  before airtime "New episode airs soon"; from airtime to 30 minutes after "New
  episode is airing now"; later "New episode aired". The time uses the device
  locale's short time style.
- Missing data shrinks the card: no poster shows a neutral tile; a nil
  `episodeCount` shows "Watched through episode N" without the bar or percentage; no
  progress hides the progress section.
- A request without card payload (scheduled by an older build) falls back to the
  system banner text until the next pass replaces it.
- Payload keys and parsing live in one file compiled into both targets
  (`AiringReminderCard.swift`), so the app and extension cannot drift.
- The extension's strings need `ja` and `zh-Hans` translations.

### Banner and tap

- Banner title and body are unchanged (`notificationBody` stays as is).
- The tap route is unchanged: `userNotificationCenter(_:didReceive:)` →
  `openAiringReminder` → `LibraryWindowBehaviors.handleAiringReminderRoute()`.

### Files

| File | Change |
| --- | --- |
| `MyAnimeList/Sources/Notifications/AiringReminderManager.swift` | request `card`, payload keys, provider call, carry-forward, attachment in `add` |
| `MyAnimeList/Sources/Notifications/AiringReminderCard.swift` (proposed) | snapshot, payload parsing, category ID, attachment builder; shared with the extension where possible |
| `MyAnimeList/Sources/ViewModels/Library/LibraryStore.swift` | registers the card provider |
| `MyAnimeList/Sources/App/LibrarySyncNotificationBridge.swift` | registers the category on iOS |
| `AiringNotificationContent/` (proposed) | extension target, view controller, card view, `Info.plist`, strings |
| `MyAnimeList.xcodeproj/project.pbxproj` | new target, embed in iOS app only |
| `MyAnimeList/Tests/MyAnimeListTests/AiringReminderManagerTests.swift` | card payload and carry-forward tests |

## Alternatives & decisions

| Choice | Reason and alternative |
| --- | --- |
| Series card, with the scheduled number added in [052.016](../052-recently-airing-timeline/016-episode-labels.md) | Localized episode content exists only in TMDb, and identifying the TMDb episode requires matching TVMaze numbering or dates. Samuel rejected matching as not robust enough for production. TVMaze-only episode content was rejected because TVMaze is not localized. |
| Persisted data only | Local notification content is fixed at `add` time; a Notification Service Extension runs only for remote pushes. Live fetching in the content extension was possible but rejected by Samuel ("not recommended by apple anyway"). |
| Poster via attachment | The attachment carries the bytes to the extension and also gives the banner thumbnail, with no App Group. Alternative: an App Group container shared with the extension. |
| Progress refreshes on existing passes | Accepted in plan review. Alternatives: also reschedule on each progress change; or no progress. |
| Banner text unchanged | Accepted in plan review. Alternative: drop `SxxExx` and show the air time in the subtitle, which avoids TVMaze/TMDb season disagreement in the banner. |
| No action button | Samuel's choice in plan review; a tap already opens the entry detail. |
| macOS gets thumbnail only | Accepted in plan review. Alternative: a second content extension target for macOS. |
| Carry forward the card when the provider is absent | Without it a background refresh before `LibraryStore` exists would replace good requests with card-less ones (inference from the existing `replaceRequests` equality check). |

## Validation and acceptance criteria

- Focused tests: `make test-app-sim APP_TEST_ONLY='MyAnimeListTests/AiringReminderManagerTests'`
  covering the card payload round trip through `request(from:)`, the carry-forward
  when the provider is absent, and replacement when the snapshot changes. Update the
  existing `systemNotificationContentUsesAnimeTitleAndNumberedEpisodeBody` test for
  the category.
- `make build` and `make build-mac` pass; the Mac app does not embed the extension.
- iPhone 18 Pro simulator (Samuel allowed booting it), `make run-sim` with its
  disposable library: schedule a reminder for an entry with a cached poster and
  progress, deliver it (a Debug-only short delay or a direct test request is
  acceptable if it does not ship in Release), then check and screenshot:
  - the banner thumbnail;
  - the long-press card with poster, title, status line, time, and progress;
  - a card for an entry without a cached poster or episode count;
  - a tap on the card opens the entry detail.
- Dark and light appearance, and one CJK locale (`zh-Hans` or `ja`) for the card
  strings.

## Amendments

- Updated 2026-12-04: implementation deviations (banner thumbnail, tap crash fix, rebuild rework, card layout) — see [001-action.md](001-action.md)
- Updated 2026-12-04: iOS 27 does not render attachment thumbnails in collapsed banners (a public, unacknowledged bug); the thumbnail stays enabled so it appears once fixed — see [001-action.md](001-action.md)
- Updated 2026-12-04: review fixes — card progress follows the Gallery caption through a shared `EpisodeProgressDisplay`, and attachment-less pending requests read as posterless so the poster is retried — see [001-action.md](001-action.md)
- Updated 2026-12-18: the card now shows the scheduled season and episode number, so "no episode content" no longer holds — see [052.016](../052-recently-airing-timeline/016-episode-labels.md)
