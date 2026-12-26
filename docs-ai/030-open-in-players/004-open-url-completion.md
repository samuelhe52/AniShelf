# 030.004 — Open In completions on macOS

In TestFlight 1.109.0 (22), LaunchServices called the SwiftUI `openURL` completion on a background queue. The closure defined inside `AppItem.body` inherited main-actor isolation. Swift trapped on entry, before it could check `accepted` or whether Remember Last Choice was enabled.

The menu and swipe alert now share an `@Sendable` completion. Only accepted opens hop to the main actor, which serializes updates to the per-entry choices dictionary. Moving just the write into a task would leave the original closure's entry check in place.
