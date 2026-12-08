# 052.010 — Release 1.108.0 Timeline reload

## Recording and fixture

The December 8 iPhone recording shows two titles. The library fixture carries three entries.

| Library entry | TMDb version | TVMaze show | Fixture watch status |
| --- | --- | --- | --- |
| The Apothecary Diaries (薬屋のひとりごと) | 220542, season 1 (329141), episodes 59–60. Broadcast season 3, episodes 11–12. | 67017 | Watching |
| Even the Student Council Has Its Holes! (生徒会にも穴はある！) | 283938, season 1 (441906), episodes 10–12. Fall 2026 TV series. | 94436 | Watching |
| Cyberpunk: Edgerunners 2 | 105248, season 2 (547653). All ten episodes dated October 20. | 48945 | Plan to Watch |

The fixture watch statuses and initial lack of confirmed mappings were inferred because those fields are outside the recording. The first two fixture entries use series identities. Cyberpunk uses the season identity. TMDb reported `Returning Series` for all three. The in-memory simulator library disables CloudKit sync and reminders. Its isolated build uses the release-base Timeline before the fix and the same fixture after it.

## Live provider results

- TMDb returned HTTP 200 for the series and season data. The two visible shows furnished the December rows in the recording. Cyberpunk appeared in October history.
- The unmodified Timeline surfaced genuine TVMaze transport errors. URLSession reported `NSURLErrorDomain -1001` twice for `/lookup/shows?thetvdb=431162` (Apothecary) and once for `/shows/48945?embed=nextepisode` (Cyberpunk). These attempts timed out before the combined episode request.
- The same baseline app later logged an actual 502 for Cyberpunk. Direct probes to TVMaze reproduced HTTP 502 on `/shows/48945?embed[]=nextepisode&embed[]=episodes` while reversing the parameters returned HTTP 200 with 20 episodes. Its TVDB and IMDb lookup and the separate episode endpoint also returned 200. The 502 is an HTTP gateway response for one request. The transport timeouts are a separate observed failure. The source iPhone error cannot be attributed to either with certainty from video alone.
- Two live pulls in December on the baseline left the banner up after the visible shows completed. Cyberpunk had failed in October and was outside the refresh range. In a separate fixture launch with confirmed mappings, two more live baseline reloads at October 20 succeeded. Two fixed-build reloads at October 20 also succeeded. The fixed app received HTTP 200 on the primary request during both reloads, and again after clearing only its simulator HTTP cache. Later direct probes returned HTTP 200 for both query orders. The successful live fixed runs did not traverse the 502 retry.

## Changes

- Retry a TVMaze gateway error once (see [011](011-tvmaze-gateway-retry.md)). A second failure or a transport error still reaches the store.
- Track failures by provider for each show and add those shows to a manual retry. A successful TMDb response cannot clear a TVMaze error. Offscreen shows with a schedule can retry without navigating back to their date.
- Float the error notice as a glass capsule over the bottom of the schedule, clear of the top controls. An earlier version gave it layout space below the schedule, which cut the list off above the bottom bar and made the bar look opaque. The history control keeps its action label while its accessibility value reports loading.
- Let the native pull control settle after release while the toolbar shows network activity. In the baseline simulator video the Dec 11 heading held at about y=305 pt during the request and returned to y=244 pt when it completed. The date strip and row content were unchanged. In the fixed two-pull capture the heading settled at y=244 pt while the toolbar still showed progress and stayed there through completion.

## Validation

- With an injected Cyberpunk 502 on both embed orders, the footer stayed visible through two pulls in December. The history button was visible and reachable at y=200–228 pt, separate from the banner at y=744–788 pt. A direct tap opened December 5. The screenshot shows the history and toolbar spinners with the banner. The accessibility tree retains the history button’s name, marks it disabled during the load, and reports the localized loading value. The banner remains a separate button.
- After the injected error was removed, tapping the banner in December fetched Cyberpunk offscreen and returned a live HTTP 200. The banner cleared and the Dec 11 heading remained at y=244 pt.
- `make test-sim` passed on the dedicated iPhone 18 Pro simulator (iOS 27.2). The app ran 18 focused tests, including both arguments of the parameterized response test. The package tests passed in two 73-test runs. `make build-mac` passed. The native Mac UI and physical iPhone were not exercised.

The code changes are in `AiringTimelineStore.swift`, `TVMazeClient.swift`, and `AiringTimelineList.swift`. The targeted cases in `TVMazeClientTests.swift` cover the normal response, reordered recovery after a 502, a persistent 502, and a transport timeout.
