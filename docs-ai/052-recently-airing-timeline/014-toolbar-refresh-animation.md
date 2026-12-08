# 052.014 — Toolbar refresh animation

The Timeline refresh button changed availability without animating its appearance. Keep the arrow’s layout when the spinner replaces it, animate the enabled-state transition, and keep the actual disabled state tied to the refresh.

Inspect direct toolbar refresh, network error and banner retry, and native pull-to-refresh in the dedicated iPhone simulator. Check the encoded frames around the start and end of each animation because a 30 fps conversion missed a list flash in an earlier pass.

## Implementation

The arrow keeps its layout while toolbar progress fades in and out. The button is disabled while the store is busy, a pull refresh is running, or history is loading. The last two also hide the toolbar spinner, since the list shows its own progress.

Before the fix, the December 11 heading briefly jumped from y=305 pt to its resting y=244 pt, returned toward y=305 pt, then settled at y=244 pt. The toolbar arrow partially brightened and dimmed again. A standalone SwiftUI refresh control returned smoothly on the same simulator. Disabling SwiftUI's automatic content offset adjustments on the iOS schedule removed the snap in the probe. Limiting that change to the active refresh state let the snap recur as the refresh ended. The schedule now leaves the native inset to retract and still uses explicit `ScrollPosition` changes for history and date jumps.

## Validation

- Entered the Timeline through the library's display style menu. Across two pulls the native spinner remained visible until the requests completed, and the toolbar arrow dimmed and brightened once each. The heading returned from y=305 pt to y=244 pt in one direction over about 0.3 seconds. One pull received an injected TVMaze 503 followed by live HTTP 200 on the same URL. Both TVMaze requests in the other pull returned live HTTP 200.
- Direct toolbar refresh kept a 37×36 pt accessibility frame and the December 11 heading at y=244 pt. Frame inspection showed the arrow and toolbar progress fading through the same position. The button was disabled while busy and enabled after completion.
- Two injected HTTP 503 responses for TVMaze show 94436 exhausted the retry and brought in the footer. Tapping the footer after removing the fault returned live HTTP 200 and faded the notice out. The heading stayed at y=244 pt. Show Earlier Days and the footer occupied separate accessibility frames. A separate tap on Show Earlier Days opened December 5 with the footer still visible.
- The simulator used TMDb snapshots containing the same three-entry fixture documented in [010](010-release-reload.md). The injected 503 responses exercised the failure UI. The live successes did not reproduce the original iPhone transport error. The app's 19 focused simulator tests, both 73-test package runs, and the macOS build passed. The physical iPhone and Mac UI were outside this validation.

The local recording is `.build/release-timeline-20261208/timeline-toolbar-animation-audit.mp4`. The raw clips, frame measurements, accessibility snapshots, and provider log use the `toolbar-final-` prefix in the same folder.
