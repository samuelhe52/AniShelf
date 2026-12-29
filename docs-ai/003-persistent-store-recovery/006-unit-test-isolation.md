# 003.006 — Unit tests never open the real library

## Context

App tests run inside the real app, with its bundle ID, on its store. On the Mac and on a
connected iPhone, that is Samuel's own library. A test run from a branch with a newer schema
would migrate it, after which the installed app can no longer open it, and the test host
could also sync. Samuel had already had one unintended upgrade.

## Decision

When `XCTestConfigurationFilePath` is set, `MyAnimeListApp.startupEnvironment()` starts on an
empty in-memory store with its own preferences suite, as a fixture launch, so the app's own
sync, reminders and widget publishing stay off.

| Choice | Reason |
| --- | --- |
| Applies in Release too. | `make test-app` tests a Release build on the iPhone. |
| Separate preferences for the host app. | With the real ones, an enabled screen saver could be republished from the empty library. |
| Empty Keychain on the Mac only. | Reading the real TMDb key opened a Keychain prompt that hung the run. iOS keeps the key for the live-fetch tests. |
| Sync tokens default to the `LibraryStore`'s own preferences. The pending-upload queue and quarantined records use the app's files only for the app's own store (`DataProvider.isAppLibrary`), otherwise temporary ones. | Sync tests left fake accounts' tokens in Samuel's preferences, and backup tests on a temporary on-disk store emptied the real upload queue, which could have dropped unsynced edits. |
| UI template tests launch with `-library-fixture 0`. | UI tests launch the app as a separate process, which the check above can't see. The argument works only in Debug and `LIBRARY_FIXTURES` builds. |

## Evidence (2026-12-29)

- `unitTestsNeverOpenOrSyncTheRealLibrary` covers the guard.
- iPhone simulator: the full app suite passed. In an earlier run of one suite, the app's
  `mal.store` files kept their modification times.
- Mac: the full app suite passed. Comparing the live app's preferences and data files
  before and after showed only a changed window position. An earlier comparison caught two backup tests that had turned
  off iCloud sync in the real app; they now use an isolated store.

## Open issues

- A few tests still write to `UserDefaults.standard` and restore the values afterwards. On the
  Mac those are the real preferences, so a crash mid-test could leave a test value behind.
