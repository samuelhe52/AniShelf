# 030.004 — VidHub search hand-off and YouTube search on iOS

## Context

On 2026-12-19 the maintainer asked to add VidHub and YouTube to the iOS "Open
In" menu after seeing the three existing app choices on the iPhone 17 simulator.
They noted that VidHub may not offer an Infuse-style entry link and asked for a
search hand-off instead. macOS was explicitly left for later
("先在iOS上做做看").

As of 2026-12-19, VidHub's [official third-party integration
documentation](https://vidhub.okaapps.com/3rd-party-app-integration/) documents
only `open-vidhub://x-callback-url/open` and `/play`, both of which need a known
video URL. It documents no title-search URL.

## Change

- `EntryOpenInApp` gains the stable raw values `vidhub` and `youtube`. A custom
  `allCases` adds them only under `os(iOS)`, leaving the Mac menu, swipe
  settings, and existing raw-value expectations unchanged. The iOS menu order is
  Infuse, VidHub, Kazumi, YouTube, bilibili, as requested by the maintainer.
- YouTube builds `https://www.youtube.com/results?search_query=…` and
  `youtube:///results?search_query=…` (three slashes). The app URL is used only
  when `canOpenURL` finds the YouTube app; otherwise the website search link is
  opened. Because the website is a fallback, the item stays enabled when the app
  is not installed. `youtube` was added to `LSApplicationQueriesSchemes`.
- bilibili follows the same fallback at the maintainer's request: its web
  search (`https://search.bilibili.com/all?keyword=…`) is always the base URL,
  and `bilibili://search/?keyword=…` is used on iOS only when the app is
  installed. Without the app the menu item remains enabled and opens the web
  search in Safari. The bilibili website builder is now platform-independent.
- VidHub uses its documented `open-vidhub://` scheme to open the app. The
  launcher copies the entry's existing search title to `UIPasteboard` first and
  shows a success toast explaining where to paste it. The app switch waits 500
  ms so the toast is visible. `open-vidhub` was added to
  `LSApplicationQueriesSchemes`; the existing unavailable-item treatment
  disables VidHub when no handler is installed.
- `EntryOpenInLauncher` now owns opening for the detail menu, library context
  submenu, swipe alert, and direct swipe-destination paths. Those paths all
  share the copy-before-open behavior and successful-open recording.
- The same trimmed search title (zh-CN, then ja-JP, then display name) feeds
  Kazumi, bilibili, YouTube, and the VidHub clipboard hand-off.
- New user-facing copy: "VidHub", "YouTube" (brand names, not translated), and
  the toast "Copied the title. Paste it in VidHub to search." with ja and
  zh-Hans translations in `MyAnimeList/Resources/Localizable.xcstrings`.
- `EntryOpenInLinksTests` now covers YouTube and bilibili URLs and encoding, the extracted
  search query, the VidHub launch scheme, and the iOS-only app ordering.

Key files:

- `MyAnimeList/Sources/Views/Library/EntryOpenInMenu.swift`
- `MyAnimeList/Resources/Info.plist`
- `MyAnimeList/Resources/Localizable.xcstrings`
- `MyAnimeList/Tests/MyAnimeListTests/EntryOpenInLinksTests.swift`

## Alternatives and decisions

| Choice | Reason and alternative |
| --- | --- |
| Copy the title, then open VidHub | Guessing an undocumented search URL would be brittle and could silently do nothing. The clipboard hand-off works with the documented launch scheme; the pasted search remains a manual step. |
| YouTube app URL plus website fallback | The website search works with or without the app and links to YouTube's mobile site; opening the app directly gives the better in-app experience when available. |
| Gate the additions to iOS | Matches the maintainer's requested staging. The shared URL builders and enum cases are ready for a later Mac pass. |
| Keep the shared search-title logic | Reusing the zh-CN → ja-JP → display-name order keeps all search destinations consistent. |
| Brief delay before opening VidHub | Gives the "title copied" toast and system app-switch feedback a moment to appear; the trade-off is a 500 ms wait after the menu tap. |

## Validation

- `make test-app-sim APP_TEST_ONLY='MyAnimeListTests/EntryOpenInLinksTests'`
  passed 7 tests in 1 suite on the already-booted iPhone 17 simulator (iOS 27.3),
  both on the working branch and after rebasing the PR branch onto main at
  `625894d8`.
- A temporary XCUITest (removed after the run) verified the five app rows and
  their order (Infuse, VidHub, Kazumi, YouTube, bilibili), that VidHub is
  enabled once a temporary stub registering
  `open-vidhub` is installed, that tapping it leaves `魂环` on the simulator
  pasteboard and opens the stub, and that tapping YouTube opens Safari and
  loads a YouTube search results page for `魂环`. It also confirmed that
  bilibili stays enabled without its app and opens bilibili's web search in
  Safari. The temporary stub was uninstalled afterward.
- `xcodebuild … -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build`
  passed. Plain `make build-mac` could not complete because the Xcode account
  sign-in and Mac provisioning profiles were unavailable in this environment.
- `git diff --check` passed on the touched files.

## Open questions

- The real VidHub app was not installed in the simulator. Its `open-vidhub://`
  handler was exercised only through a stub; actual VidHub search behavior and
  the paste flow still need a manual check on a device with VidHub installed.
- The `youtube:///results` scheme path is long-standing community usage, but
  Google does not document a search URL scheme for the YouTube iOS app. The
  installed-app branch was not exercised; the Safari fallback was.
- The bilibili app-scheme branch was not exercised in this simulator; the web
  fallback was.
- Search-result quality for Chinese and Japanese titles on YouTube was not
  evaluated.
