# 054.016 — Native Mac widgets

## Context

The Mac should offer all five widgets from its own library, without an iPhone. Keep the existing small, medium and large layouts where each widget offers them. Extra-large layouts are deferred. Lock Screen accessories and the Open Timeline control stay on iOS.

## Decisions

- `AniShelfWidgets` builds for both platforms. The same views, filters, timelines and offline snapshot format apply to both. On Mac, removing the desktop widget background does not imply StandBy.
- The iOS `group.` identifier required a Mac provisioning profile that wasn't available. The Mac app and extension use [Apple's team-prefixed group](https://developer.apple.com/documentation/xcode/accessing-app-group-containers) instead. They need local files, not shared Keychain access. Lab embeds no extension and has no group entitlement.
- App activation drives publishing because the Mac app can keep running without windows. Clicks target a library window, opening one if necessary. Episode links reveal the row in Timeline and the inspector. If the episode is unavailable, show the library entry instead. A newer click or the user's selection wins over a pending lookup.
- Lab does not register `anishelf://`. Synthetic launches on Mac and iOS leave installed widgets showing the real library and ignore their links and the iOS Timeline control.

## Validation

The signed Mac build and focused tests passed. Both signed bundles had the same group and sandbox entitlements. All 11 layouts rendered in an offscreen SwiftUI host. This checks layout, not WidgetKit's desktop compositing, installation or click delivery. On the iPhone simulator the Up Next widget opened the displayed episode.
