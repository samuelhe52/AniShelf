# 052.016 — Season-aware episode labels

[Issue 51](https://github.com/samuelhe52/AniShelf/issues/51): “Episode 12” alone is ambiguous when two seasons share a series title.

## Format

- The Timeline episode card heading always spells the number out (“Season 2 · Episode 9”, シーズン2・第9話), because it has the room.
- Timeline rows and Up Next use the spelled-out form in Japanese and Simplified Chinese and `S2E9` in English. A widget too narrow for the wording falls back to `S2E9`, never to a bare episode number, which would read as season one.
- Every `S2E9` code drops the zero padding, as progress badges and note chips already did. This covers reminder banners, the expanded card and the detail broadcast line.
- Samuel rejected the first prototype, `S02E12` everywhere, because the codes looked out of place beside Japanese and Chinese titles.

## When the season shows

- Season one shows only for an explicit season entry or when TMDb data indicates a later regular season. A specials season alone does not count. Specials read “Special 3”.
- Labels use the episode’s own TMDb pair, not the matched library entry’s season, because an entry can stand in for another season. The Timeline and the widget publisher share this decision. The widget snapshot carries it as an optional flag, so older snapshots still decode.
- Reminders use TVMaze’s scheduled pair and fall back to “New episode” if either number is missing, because mixing providers could name an episode that does not exist.
