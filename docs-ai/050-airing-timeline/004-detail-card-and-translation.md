# 050.004 — Episode detail card and Smart Features translation

| Field | Value |
| --- | --- |
| Status | Implemented; successful provider translation not end-to-end verified |
| Date | 2026-12-02 |
| Scope | The native episode detail sheet in **最近播出** |
| Related | [Plan](000-plan.md) · [iPhone implementation](003-ios-native-sheet-and-settings.md) · [Smart Features](../../../MyAnimeList/Sources/Views/Library/LibraryProfileSettings/LibraryProfileSmartFeaturesSettings.swift) |

## Card design decisions

- The card is now a large glass card with a full-width landscape still at the top. This
  gives the artwork a clear focal point and separates the card from the compact timeline
  rows.
- Episode-number and provider-title consistency:
  - The live next-episode item now takes its episode number from the episode selected
    for its title/overview, so the kicker, `SxxExx`, date, and card content can never
    describe different episodes through a fallback.
  - A provider title that is only a generic `Episode N` is rendered as the localized
    episode label; if its `N` disagrees with the schedule's episode number, the
    contradictory title is rejected entirely. Real episode names are kept.
- Information hierarchy:
  1. A small orange kicker: **下一集** / **已播出剧集**, followed by the episode number.
  2. The episode title at `.title2.bold()` — the dominant text.
  3. The series title at `.subheadline` in secondary colour, only when it differs from
     the episode title.
  4. A schedule line with a clock icon, the **time at `.headline` in orange**, the date,
     and `SxxExx` in a smaller monospaced caption. Time is deliberately the first
     attribute after the title because it is the next most important fact.
  5. The complete synopsis at `.body`, with no line limit and fixed vertical growth.
  6. Translation controls and then the reminder action.
- The font sizes are deliberately larger than the old compact card and the timeline
  episode rows: title `.title2`, time `.headline`, synopsis `.body`.
- The **source badge** (TVmaze confirmed / TMDb expected / Demo data) stays at the top
  right, next to the time provenance it qualifies. It is hidden for history rows, where
  the kicker already says 已播出剧集.
- The old standalone **TMDb · 简体中文** language chip is gone. It was metadata noise
  when the content was already in the user's language. Language is now surfaced only
  where it is actionable: in the translation control as **原文 · 日本語**.
- History rows keep the same native detail card and full synopsis, but no reminder
  action.
- Each episode remains its own card. A day with multiple episodes opens one card per
  row, so each episode can have its own synopsis and translation state.

## Smart Features translation

### User control

- **Settings › Smart Features › Episode Translation › Translate Airing Timeline
  Episodes** enables the feature. It is off by default and device-local.
- The toggle is available even before a backend is configured, but the page shows a
  warning and the card action reports the existing `AIError.unavailable` message.
- The page states that only the episode title and synopsis are sent to the selected
  Smart Features backend, and that results are cached on the device.

### Card action

- The Translate button appears only when:
  - the setting is on;
  - TMDb returned a language different from the resolved anime-info language; and
  - there is a title or synopsis to translate.
- The button starts the request. There is **no automatic translation on open**.
- After a successful translation the card shows the translated title and synopsis, an
  **AI 已翻译** label, and **重新翻译**. Tapping that starts a new request.
- If a localized TMDb response supplies only a generic title such as
  `Episode 10` / `第10集`, the timeline fetches the original language (falling back to
  English when needed) and uses its real episode title, while keeping the localized
  synopsis when available. The title and synopsis keep independent language codes, so
  both can appear in the original language and both are covered by the translation
  button.
- A cached translation is loaded from `UserDefaults` when the card opens, so the user
  does not need to tap again after the first successful translation. Opening a card with
  no cache makes no provider request.
- Failures stay visible inline and do not overwrite a cached translation.

### TMDb is temporary-translation authority

- AI translation is explicitly temporary. The timeline stores the language TMDb supplied
  for the title and the synopsis separately.
- If TMDb later supplies a target-language title and/or synopsis, that field is displayed
  from TMDb and is never replaced by the cached AI result. If only one field has arrived
  in the target language, that field uses TMDb and the other may still use AI.
- When both fields are target-language TMDb content, the Translate button disappears and
  the cached AI translation is removed from this device. Reopening the timeline fetches
  the now-localized TMDb content and shows it without a provider request.
- The cache source fingerprint covers the title, synopsis, and both per-field languages,
  so a TMDb language update also invalidates any stale AI result before display.

### Cache

- Key: item identity + resolved target language.
- Value: translated title, translated overview, source and target language codes, a
  SHA-256 fingerprint of the source title/overview/language, and the translation time.
- A cache entry is ignored when the target language or source fingerprint changes. The
  user then sees the Translate button again; there is no stale translation.
- Nothing is written to the library database or CloudKit. This is device-local,
  like the Smart Features key setup.

### Prompt quality guardrails

The model is instructed to:

- translate only into the resolved anime-info language;
- preserve every fact and never add, omit, summarise, explain, infer, or embellish;
- keep the original tone and context and produce fluent, idiomatic prose;
- translate character, place, organisation, and special-term names accurately and
  consistently, preferring established official names and otherwise consistent
  transliteration;
- return an already-target-language title/overview unchanged; and
- return only the title and complete overview fields.

The request sends the series title and S/E code as context, but the typed response
contains only the translated episode title and synopsis.

## Files

- `MyAnimeList/Sources/Models/Library/AiringTimelineTranslation.swift` — typed AI output,
  per-episode observable model, cache, prompt and generation.
- `MyAnimeList/Sources/Views/Library/AiringTimeline/AiringTimelinePanel.swift` — new
  detail card layout and translation actions.
- `MyAnimeList/Sources/Views/Library/LibraryProfileSettings/LibraryProfileSmartFeaturesSettings.swift`
  — Episode Translation setting and disclosure.
- `MyAnimeList/Sources/Extensions/String+Extensions.swift` — device-local preference key.
- `MyAnimeList/Resources/Localizable.xcstrings` — new strings and ja/zh-Hans.

## Verification

- iOS simulator build and install succeeded.
- Light and dark card appearances checked with fixture data: large title, series line,
  highlighted time, full synopsis, source badge, translation button, source-language
  label, and inline failure state.
- The configured provider in the simulator rejected the request with the existing
  model-ID error; this exercised the failure path. A successful provider translation,
  the cached-translation display, and the **重新翻译** transition could not be verified
  without a working backend/model.
- macOS target compiles with signing disabled.
