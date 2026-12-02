# 050.006 — Mark watched from the airing card, and 16:9 stills

| Field | Value |
| --- | --- |
| Status | Implemented on iPhone/iPad |
| Date | 2026-12-02 |
| Scope | Airing episode detail card and library progress |
| Related | [Plan](000-plan.md) · [Detail card and translation](004-detail-card-and-translation.md) |

## Watched action

- The detail card of an **already aired** episode replaces the reminder button with
  **Mark as Watched** (标记为已看).
- For **today's** episode, the watched control appears only after its air time. It does
  not appear for today's future episodes or any later day.
- Tapping the button shows a native confirmation:
  - title: **Mark as Watched?**
  - message: the series name and target episode number;
  - buttons: **Cancel** and **OK**.
- Confirming updates the containing library entry:
  - episode progress is set to at least the selected episode
    (`max(current, episode)`, so it never moves progress backwards);
  - `Plan to Watch`/`Dropped` becomes `Watching`; `Watching` and `Watched` are kept;
  - the SwiftData context is saved, so the library row/status and filters update.
- If the entry is already watched through that episode, the card shows a green
  **Watched** state; tapping it opens a remove confirmation and moves progress back to
  the previous episode, restoring the **Mark as Watched** button.
- Progress updates resolve the entry by identity (`repository.existingEntry`) before
  mutating it, so a stale timeline/detail reference cannot leave the library entry
  unchanged.
- Marking an episode also turns on **Track Episode Progress** when it is off. The main
  entry detail otherwise hides progress entirely, which made the action appear to have
  had no effect; the setting can still be turned back off later.
- A 30-second timer re-evaluates today's air time while the sheet remains open.

## Still aspect ratio

- The episode still on the detail card is now **16:9**, derived from the card width
  instead of a fixed height.
- The card's existing continuous corner clip keeps the top corners rounded and the
  image flush with the content below.
- The rich notification content extension uses the same 16:9 treatment for its hero
  image.

## Wide-screen detail layout

- On iPad (and regular-width iPhone Duo), the detail sheet keeps its native medium/large
  detents but the card switches to a wide layout:
  - a 260-point 16:9 still on the leading edge;
  - kicker, title, series, schedule, translation control, and the
    reminder/watched control beside it;
  - synopsis below the header. Keeping the controls above the synopsis prevents a long
    synopsis from pushing them below the fold in a medium-height sheet.
- This prevents the still from covering the entire medium-height sheet. iPhone compact
  width keeps the full-width 16:9 hero.
- The sheet detects iPad via the device idiom as well as horizontal size class, because
  a sheet can report compact width even on an iPad page sheet.
- iPhone landscape uses a full-height right-half overlay pane instead of a bottom sheet;
  portrait keeps the existing sheet. The pane closes from its Done button or by tapping
  the dimmed timeline on the left.

## Files

- `MyAnimeList/Sources/Views/Library/AiringTimeline/AiringTimelinePanel.swift` —
  watched conditions, confirmation/error alerts, progress mutation and 16:9 hero.
- `AiringNotificationContent/NotificationViewController.swift` — 16:9 hero in the rich
  notification card.
- `MyAnimeList/Resources/Localizable.xcstrings` — watched strings.
- `AiringReminderManagerTests.swift` — rich reminder content check.

## Verification

- Simulator build succeeded; history episode cards show the green watched state after
  the library fixture's seeded progress (screenshot `final-watched-card.png`).
- The card hero is visibly 16:9 with rounded top corners.
- The mark action itself could not be exercised on an unwatched fixture episode in the
  available quick pass; the confirmation and progress-update code compiles and uses the
  existing progress/watch-status mutation APIs.
