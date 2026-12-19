# AniShelf Overview

**AniShelf is available on the App Store: [App Store link](https://apps.apple.com/app/id6759359144). New features ship to TestFlight first and reach the App Store later. TestFlight link: [AniShelf TestFlight](https://testflight.apple.com/join/ns3sR38X).**

AniShelf helps you track, record, and manage the anime series and films you've watched. Core features:

- Fetch anime series and film data from TMDb and display it in the app.
- Add series and films to your library and track your watch status
  - Planned, Watching, Watched, Dropped
  - Start and finish dates
  - Episode-level watch progress
  - Rewatch status and rewatch count
- Write notes and give ratings, including a note for each episode
- Bookmark individual episodes
- Favorite entries, then filter or group the library by favorite status
- Batch add from search: add multiple entries at once by title or TMDb ID
- Multi-select entries in list and grid views to change watch status, rating, favorite, and date tracking in bulk, or delete them in bulk
- Open an entry in Infuse, Kazumi, or bilibili, or on its homepage
- View per-episode summaries, voice cast, and more
- View an entry's TMDb rating
- View air times for eligible series and set reminders for each new episode of currently airing shows, at a default time or a custom time for each anime
- See recent and upcoming episodes of the airing anime in your library in the Timeline
- Sync your library, settings, and watch progress across devices with iCloud Sync
- Back up and restore your AniShelf library and settings, or export the library as TXT, CSV, TSV, JSON, or XLSX
- Show anime info in English, Chinese, or Japanese
- Group anime into your own categories, or describe a category in your own words and let Smart Features find the matching anime
- Add widgets to see upcoming episodes, your watch progress, and picks from your library
- Use AniShelf on iPhone, iPad, and as a native Mac app
- On Mac, show your library as a screen saver

AniShelf also has a companion command-line tool, [anishelf-cli](https://github.com/samuelhe52/anishelf-cli). With iCloud Sync enabled, the `ani` command gives you read-only access to your AniShelf library. See the [anishelf-cli README](https://github.com/samuelhe52/anishelf-cli#readme) for installation and usage.

**What it is not:**

- **A streaming or download tool (it provides no download links or playback)**
- **A novel or manga reader**

Not yet available:

- Syncing watch data with platforms such as TMDb, AniList, or Bangumi

> AniShelf relies on the TMDb API for anime data, and direct access to TMDb can be unreliable on some networks. The app connects to TMDb directly by default. If search or metadata loading fails, you can turn on "Use TMDb Proxy" in Settings to route TMDb API requests through a self-hosted proxy server. Posters and other images do not go through this proxy, so they may still fail to load depending on your network.
> If you use a VPN or another network proxy, it's usually best to leave "Use TMDb Proxy" off; connecting to TMDb directly tends to be more reliable and faster.

## Guide

### Get an API Key

AniShelf requires a TMDb API key, which is free for personal use. To get one:

1. Go to the [TMDb website](https://www.themoviedb.org/) and create an account.
2. After signing in, open your account settings and find the API section, or go directly to the [TMDb API page](https://www.themoviedb.org/settings/api/request).
3. Choose Personal Use and fill in the form:
   1. Application Name: "AniShelf".
   2. Application URL: the TestFlight link (https://testflight.apple.com/join/ns3sR38X) or the GitHub repository (https://github.com/samuelhe52/AniShelf).
   3. Type of Use: "Mobile Application".
   4. Application Summary: we suggest "A digital bookshelf for your anime – track, organize, and revisit your favorite series with ease."
   5. Contact info can be anything you like. Accept the terms and click "Subscribe".
4. Go back to the [API page](https://www.themoviedb.org/settings/api), copy your API key at the bottom of the page, and keep it somewhere safe.

### Using the App

1. Download and install AniShelf.
   1. Search for "AniShelf" on the App Store, or use this link: [App Store link](https://apps.apple.com/app/id6759359144).
   2. You can also join the TestFlight beta to try new features early: [AniShelf TestFlight](https://testflight.apple.com/join/ns3sR38X). If you don't have TestFlight installed, install the TestFlight app first, then open the link again and tap "View in TestFlight".
2. On first launch, enter your TMDb API key when prompted.
3. Tap the search button at the bottom right, enter the name of a series or film, and add the matching entry to your library.
   1. For series, you can add the whole series or individual seasons (switch modes with the slider below). Use the button at the top right to select the series or one or more seasons, then tap "Add to Library".
   2. For films, select the entry and tap "Add to Library".
   3. Some shows air in multiple seasons, but the official release doesn't separate them into seasons (episode numbering is continuous). A typical example is *Frieren: Beyond Journey's End*, where "Season 1" contains all 38 episodes. In cases like this, add the whole series instead.
   4. To add several entries at once, tap "Batch Add" at the top right of the search page and enter multiple titles or TMDb IDs.
4. Tap the icon at the bottom left to switch between library views: grid, list, Gallery, and Timeline.
   1. Gallery uses a CoverFlow layout. To use the classic Gallery, change "Gallery Style" in Appearance & Interaction in Settings.
   2. Timeline shows recent and upcoming episodes of the airing anime you're Watching or have Planned. On Mac, choose "Recently Airing" in the sidebar.
   3. On iPhone, turn the phone sideways in Gallery and spread two fingers, or tap the expand button beside Settings, to enter Immersive Mode. Pinch to exit.
5. Use the status bar at the bottom center to filter entries, for example to show only entries you're Watching.
6. Double-tap an entry on the main screen to open its detail page, where you can view details and record watch status, start and finish dates, notes, and more.
   1. Tap the "···" button on the detail page to convert between series and season entries, mark an entry as Dropped, and more.
   2. Tap the heart button to favorite or unfavorite an entry.
   3. Tap a star to score the entry. Tap the last star in your current score again to switch between a whole-star and half-star score, or drag across the stars to adjust the score.
   4. Tap "Open In…" to open the entry in Infuse, Kazumi, or bilibili, or on its homepage. Apps that aren't installed are shown as "Not Installed".
   5. Tap the share button to generate a poster for recommending the show to friends.
   6. Scroll down to see the overview, voice cast, episode summaries, and more.
   7. Eligible series show their air times. For a currently airing show, open the "···" menu and choose "Notifications" > "Enable" to get a reminder for each new episode. To change when one show's reminders arrive, choose "Reminder Timing" in the same menu, turn off "Use Default", and set a time before or after airtime.
   8. Episode progress is off by default. Turn on "Track Episode Progress" under Library & Tracking in Settings. The progress control then appears while an entry is Watching.
   9. To rewatch an entry, change its status from Watched to Watching and tap "Start Rewatch" when asked "Are You Rewatching?". This clears episode progress, and marking the entry Watched again adds one to its rewatch count. Tap the badge next to the watch status to turn "Rewatching" on or off or to correct "Times Rewatched".
   10. Series and seasons can have a note for each episode as well as an overall note, shared between a series and its seasons. In the Notes section, tap "Overall" or an episode to write its note, or tap "Other…" to pick another episode. Touch and hold an episode chip to move or delete its note. You can also add a note from the episode list: touch and hold the episode on iPhone and iPad, or right-click it on Mac and choose "Add Note".
   11. To bookmark an episode, swipe right on it in the episode list, or right-click it on Mac.
   12. Choose "Refresh Metadata" in the "···" menu to fetch the latest info for just that entry.
   13. On iPhone, turn the phone sideways to see the entry's artwork full screen, with its details in a panel at the side. Drag the panel to expand it. Touch and hold the artwork to hide everything else until you let go.
7. Long-press an entry on the main screen for more actions. In list view, swipe right or left on an entry to quickly update its watch status or delete it. Swipe left and tap "Open", or swipe all the way, to open the entry in another app. To skip the choice, pick an app under "Swipe Action Opens" in Appearance & Interaction in Settings, or turn on "Remember Last Choice" to reuse the last app that opened each entry.
8. In list or grid view, tap "Select" at the top right to enter multi-select mode, where you can change status, rating, favorite, and date tracking in bulk, or delete entries in bulk.
9. To group anime your own way, turn on "Library Categories" under Library & Tracking in Settings.
   1. In multi-select mode, select some entries and tap "Category". Pick a category to add or remove them, or tap "New Category…" to create one with them.
   2. Tap the title at the top of the library, or use "Category" in the status bar's menu, to switch categories. "All" shows the whole library. Choose "Edit Categories…" in the title menu, or tap "Manage Categories" in Settings, to rename, delete, or reorder categories. Deleting a category keeps its anime in your library.
   3. Turn on "Sticky Category Strip" to keep category tabs below the navigation bar in list and grid views. Touch and hold a tab to rename or delete it, or choose "Reorder Tabs", drag the tabs, and tap "Done".
   4. To change one entry's categories, touch and hold it (right-click on Mac) and use "Categories", or use the detail page. On Mac, you can also drag entries onto a category in the sidebar.
   5. When adding anime from search, you can put them in one or more categories.
   6. With Smart Features turned on, choose "Describe…" from "Category" in the status bar's menu or in the category manager, and describe the category you want, such as "mecha shows I rated 4 stars or higher". AniShelf proposes a name and checks your library; tap posters to include or leave out anime, then tap "Create Category".
10. Tap the settings icon at the top right to open Settings. It shows your library statistics, followed by the settings.
   1. To sync your library, settings, and watch progress across devices, turn on iCloud Sync in Sync & Data and make sure every device is signed in to the same Apple Account.
   2. In Sync & Data, "Backup" saves your library and settings as a `.mallib` file (your TMDb API key isn't included), and "Restore" replaces the current library with a backup. Turn off iCloud Sync before restoring. "Export as..." exports the library to common file formats; these files can't be restored.
   3. In Language, turn off "Follow System" to choose English, Chinese, or Japanese for anime info. Under "Default Poster", choose "Follow Anime Info Language" to show posters in that language when TMDb has one. Both changes apply only to info fetched afterward, so tap "Refresh" when asked, or "Refresh Infos" in Metadata & Images later, to update existing entries. To refresh one entry, choose "Refresh Metadata" in the "···" menu on its detail page.
   4. In Airing & Reminders, choose the "Default Timing" for all reminders, and tap "Reminders" to review, retime, or remove each reminder.
   5. In Smart Features, choose which model to use. Apple Intelligence runs on your device when it's supported and turned on. In mainland China, Smart Features that rely on Apple Intelligence may be unavailable even if Apple Intelligence is enabled in Settings. On iOS, iPadOS, and macOS 27 or later, you can instead use your own API key for OpenAI, OpenRouter, Bailian (Qwen 3.8 Flash; the key must be from the China (Beijing) region), or DeepSeek (DeepSeek Flash). GPT-6 Luna is recommended; whichever model you use, review the results before creating a category. With those providers, AniShelf sends your description and, for the anime it checks, their titles, years, kinds, studios, genres, and the start of their overviews to that provider. Your notes, ratings, and watch dates aren't sent.
11. On Mac, AniShelf is a native app. Library scopes and categories are in the sidebar, and the selected entry's details appear in the inspector beside the library. Choose File > "New Window" to open another window; on iPad and Mac, each window keeps its own category, filters, sorting, and view mode. On iPad and an unfolded iPhone Duo, tap the expand button in the inspector to show the entry full screen, and tap the collapse button to go back.
12. On Mac, AniShelf can show your library as a screen saver. Open "Screen Saver" in Settings.
   1. Under "Show", choose Favorites, Watched, All Library Entries, or one of your categories, and under "Entry Type", choose whether to include series, films, or both. Then pick a layout, such as Cover Wall, Backdrop, or Timeline, and choose which details appear on the slides. The preview at the top shows your changes as you make them.
   2. Under "Setup", click "Install…", then click "Open Wallpaper Settings". Click "Screen Saver…" and choose AniShelf under "Other" at the bottom of the list. If AniShelf asks for access to your Pictures folder, allow it: AniShelf saves the screen saver's artwork in `~/Pictures/AniShelf Screen Saver` and keeps it updated when your library or these settings change.
   3. To remove it, click "Uninstall Screen Saver…". AniShelf stops updating the screen saver and deletes its artwork. Then, in Wallpaper settings, click "Screen Saver…", Control-click AniShelf, and choose Delete "AniShelf".
13. Add AniShelf widgets to your Home Screen on iPhone and iPad, or to the desktop on Mac.
   1. The widgets are Up Next (when the next episodes air), Week Ahead (how many episodes air each day over the next week), Now Watching (your progress on the shows you're watching), and From Your Shelf and Three Picks (one or three anime from your library, changing on a schedule).
   2. On iPhone and iPad, Up Next and Now Watching also fit on the Lock Screen, and the "Open Timeline" control can go in Control Center.
   3. To change what a widget shows, touch and hold it (right-click on Mac) and choose "Edit Widget". From Your Shelf and Three Picks can pick from one category, status, or entry type, or from your favorites only, and "Rotation" sets how often they change. Turn on "Always Show in Full Color" to keep artwork in color when the Home Screen is tinted.

## FAQ

- What is the TMDb API? What is an API key? **AniShelf fetches titles, overviews, and posters from the TMDb API. An API key is a credential you request from TMDb to authorize that access. AniShelf has no shared key, so you request your own by following the guide above.**
- My API key won't validate, loading is slow, or search returns nothing? **Try turning your VPN on or off, since some network proxy rules can interfere with access. If that doesn't help, turn on "Use TMDb Proxy" in Settings, unless you already use a VPN or another network proxy (see the note near the top).**
- How do I sync my library across devices? **Turn on iCloud Sync in Settings and make sure every device is signed in to the same Apple Account. It syncs your library, related settings, and watch progress. Syncing watch data with TMDb, AniList, Bangumi, and similar platforms isn't supported yet.**
- Why can't I find episode progress? **It's off by default. Turn on "Track Episode Progress" under Library & Tracking in Settings. The progress control appears on the detail page only while an entry is Watching.**
- Why can't I restore my library? **Turn off iCloud Sync first, then turn it on again after the restore. Only `.mallib` backup files can be restored; files made with "Export as..." (TXT, CSV, TSV, JSON, XLSX) can't.**
- AniShelf asked me to "Resolve iCloud Sync Conflict". What should I choose? **This appears when you turn on or rebuild iCloud Sync and the same anime has different data on this device and in iCloud. "Use iCloud" keeps the iCloud version of those entries; "Use This Device" keeps this device's version and uploads it. "Cancel" turns iCloud Sync off without changing your library. Anime that exist in only one place are kept either way.**
- iCloud Sync shows an error or sync issues? **In Settings, tap "Retry" next to the iCloud Sync status. If an orange sync issues line appears, tap it to see what went wrong; entries TMDb no longer lists can be discarded from iCloud there. If problems persist, tap "Rebuild iCloud Sync" in Settings to refetch your iCloud library and reconcile it with this device.**
- AniShelf takes up a lot of storage? **Since 1.108.0, images are cached at a smaller size, but images cached by earlier versions stay until they're cleared. In Settings › Metadata & Images, tap "Check Metadata Cache Size", then "Clear Cache", and then tap "Prefetch Images" to download them again.**
- Smart Features are unavailable, but Apple Intelligence is turned on? **In mainland China, Apple doesn't open its on-device Foundation Models to third-party apps, so Smart Features that rely on Apple Intelligence may be unavailable even if Apple Intelligence is enabled in Settings. Siri and other system features can still use Apple Intelligence. If Smart Features shows "Not available on this device", you can use your own API key instead, on iOS, iPadOS, or macOS 27 or later.**
- How do I report a bug or request a feature? **Please open a GitHub Issue for bug reports and feature requests.**
- Is it on the App Store? **Yes: [App Store link](https://apps.apple.com/app/id6759359144). In most cases, new features will still ship to TestFlight first and reach the App Store later.**
- Does it support OS versions earlier than 26? **Not at the moment. The app makes heavy use of Liquid Glass, which isn't available before iOS, iPadOS, and macOS 26, and I don't have a test device running an earlier version. If you'd like to help with internal testing, open a GitHub Issue and I can try adding support, though the UI probably won't look as good.**
- Is there an Android version? **There are no plans for one at the moment.**

## Roadmap

**AniShelf is a passion project, and I also have school and work, so updates won't be very frequent. I'll prioritize bugs that affect the experience and add new features where it makes sense.**

Planned updates:

- Ongoing bug fixes
- Syncing watch data with platforms such as TMDb, AniList, or Bangumi (complex, with no date yet)
