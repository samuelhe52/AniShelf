# 051 — Rich airing notification card: Action record

## Timeline

| Date | Change | Ref |
| --- | --- | --- |
| 2026-12-04 | Plan accepted in an HTML plan review (progress on existing passes, banner text unchanged, no action button, macOS thumbnail only) | [000-plan.md](000-plan.md) |
| 2026-12-04 | Codex (gpt-6.2-sol, high) implemented the card, the poster attachment, and the extension target, and verified them on the iPhone 18 Pro simulator; Claude Code reviewed the diff | `feat: Show a series card for airing reminders` |
| 2026-12-04 | Diagnostics: the missing banner thumbnail is not caused by the category or extension; the notification tap crash reproduces on `main` (`a0a7f1b0`) | `feat: Show a series card for airing reminders` |
| 2026-12-04 | Card layout and strings reworked after review (Codex), then redesigned by Claude Code | `feat: Show a series card for airing reminders` |
| 2026-12-04 | "Not started" for no progress (later replaced by the Gallery rule); iOS banner thumbnail hidden, then restored after research into the iOS 27 bug | `feat: Show a series card for airing reminders` |
| 2026-12-04 | Review fixes by Claude Code: Gallery progress rule shared with the card; poster retry | `feat: Show a series card for airing reminders` |

## Outcome and current state (as of 2026-12-04)

- `AiringReminderRequest` carries an optional `AiringReminderCardSnapshot`
  (poster path, watched-through episode, episode count). The snapshot is written into
  `userInfo` with a `hasCard` marker and read back from pending requests, so changed
  snapshots replace pending requests on the next pass.
- `LibraryStore` registers a `@MainActor` card provider on
  `AiringReminderCoordinator.shared` (non-in-memory stores only). It records the
  poster path only when a `posterThumbnail` or `posterFull` file is in the Kingfisher
  disk cache.
- `AiringReminderManager.makeRequest(for:episode:)` and `rebuildPendingRequests` await
  the provider and fall back to the pending request's card when it returns nil.
  `rebuildPendingRequests` now goes through `replaceRequests` and skips subscriptions
  that changed while the provider ran.
- `SystemAiringReminderCenter.add` attaches a downsampled (540 px) JPEG copy of the
  cached poster; if the system rejects the attachment, it schedules the request
  without it. Every request gets the category `AniShelf.AiringReminder`, registered
  at iOS launch with no actions.
- The `AiringNotificationContent` extension (iOS only, platform filter `ios`) renders
  poster, title, status line (soon / airing now within 30 minutes / aired), clock time,
  and progress, and falls back to title and body for requests without card data.
- The iOS/macOS notification response delegate now uses the completion-handler
  variant and calls the handler on the main actor (see Deviations).

Key files:

- `MyAnimeList/Sources/Notifications/AiringReminderCard.swift` — payload keys,
  snapshot, category ID; compiled into the app and the extension
- `MyAnimeList/Sources/Notifications/AiringReminderPosterAttachment.swift`
- `MyAnimeList/Sources/Notifications/AiringReminderManager.swift`
- `MyAnimeList/Sources/ViewModels/Library/LibraryStore.swift`
- `MyAnimeList/Sources/App/LibrarySyncNotificationBridge.swift`
- `MyAnimeList/Sources/App/LibrarySyncNotificationBridge+AiringReminders.swift`
- `AiringNotificationContent/NotificationViewController.swift`,
  `AiringNotificationContent/AiringNotificationCardView.swift`,
  `AiringNotificationContent/Info.plist`,
  `AiringNotificationContent/Localizable.xcstrings`
- `MyAnimeList/Tests/MyAnimeListTests/AiringReminderManagerTests.swift`

## Deviations from plan

- **Banner thumbnail not shown on iOS 27.** On the iOS 27.2 simulator the collapsed
  banner shows the app icon and no poster, with or without the category. Public reports
  show the same on physical iPhones with iOS 27.0–27.2 for attachment thumbnails, with no
  Apple acknowledgment or workaround as of 2026-12-04 (for example
  home-assistant/iOS issues 5802 and 5838). The thumbnail was briefly hidden on iOS, then
  restored so it appears if Apple fixes the banner; the attachment uses default options.
- **Notification tap crash fixed.** Main's `async` variant of
  `userNotificationCenter(_:didReceive:)` crashed on tap of a plain airing reminder
  (no category, no attachment) on the iOS 27.2 simulator:
  `NSInternalInconsistencyException: 'Call must be made on main thread'` in
  `-[UIApplication _performBlockAfterCATransactionCommitSynchronizes:]`. This is a
  pre-existing bug, not caused by this feature; fixed separately in `fecf4238`.
- **`rebuildPendingRequests` reworked** to use `replaceRequests`, because the new
  `await` on the card provider lets subscriptions change mid-rebuild.
- **`hasCard` payload key** added so an empty snapshot still renders the card.
- **Card layout** was reworked twice after Samuel's reviews. Final shape at the time: the text
  column exactly as tall as the 84×126 pt poster (scaled with Dynamic Type, capped
  at `xxLarge`); title (15 pt semibold, two lines) and status start at the poster's
  top edge, the episode line ends at its bottom edge, and the air time sits between
  them.
- **Progress follows the Gallery caption** (review finding: series progress showed
  one season as the whole series). `EpisodeProgressDisplay`
  (`MyAnimeList/Sources/Models/Library/EpisodeProgressDisplay.swift`, compiled into the
  app and the extension) decides between watch progress and the episode total; the
  Gallery caption and the card both use it, with entry inputs from
  `EpisodeProgressDisplay+Entry.swift`. The card shows "Your progress" with
  "W / N" and a bar, "Your progress" with "Episode W" without a total, or "N episodes"
  when not watching. The planned subscribed-season progress was dropped.
- **Poster retry** (review finding): `request(from:)` reads a pending request without
  an attachment as posterless, so a later pass replaces it once the poster attaches.
- **Project settings:** `MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`, and
  `IPHONEOS_DEPLOYMENT_TARGET = 26.0` moved to the project level so the extension
  inherits the app's version. The project-level iOS target rose from 18.1; the app
  target was already 26.0. fastlane's single-version check still passes by
  inspection; the `anishelf-release` skill text about target-level versions needs an
  update.

## Validation

Run by Codex on 2026-12-04; logs and screenshots under `.build/rich-airing-verification/`
and `.build/airing-notification-diagnostics/` (local, not committed):

- `make build`, `make build-mac`, `make run-sim` passed; the macOS app bundle has no
  content extension.
- `make test-app-sim` with `AiringReminderManagerTests`: 30 tests passed; final run
  including the notification bridge suite: 36 tests passed.
- iPhone 18 Pro simulator, delivered local notifications from a temporary Debug probe
  (removed afterwards): light card, dark `zh-Hans` card, missing poster and episode
  count, legacy fallback, and tap opening the matching entry detail.
- Layout rework: `make build` passed; long-press screenshots under
  `.build/airing-card-layout-verification/` (en light with poster, zh-Hans dark with
  and without poster, ja light without episode count and without progress).
- Final layout (Claude Code): `make run-sim` passed; long-press screenshots of pushed
  test notifications (`xcrun simctl push`, no poster attachment) for a two-line title,
  no progress, no episode count, and dark appearance.
- Review fixes (Claude Code): `make build`, `make build-mac`, and
  `make test-app-sim APP_TEST_ONLY='MyAnimeListTests/AiringReminderManagerTests'`
  passed; long-press screenshots of pushed notifications for progress with a total,
  progress without a total, and the episode total.

## Open questions

- After hiding the thumbnail, the card with a real poster attachment was not
  re-screenshotted (a Debug probe delivered it, but the long-press could not be
  captured); Apple documents that the hidden-thumbnail option affects only the
  thumbnail.
- Native macOS banner rendering with the attachment is unverified.
- Delivery from a real TVMaze schedule (rather than the probe) is unverified.
- Card layout acceptance after the rework.
- Updated 2026-12-18: the status line now carries the episode number and the text column may outgrow the poster — see [052.016](../052-recently-airing-timeline/016-episode-labels.md)
