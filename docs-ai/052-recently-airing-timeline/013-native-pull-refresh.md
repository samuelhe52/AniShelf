# 052.013 — Native pull-to-refresh lifetime

A refresh started by a pull stays with the native pull control until the request completes. The toolbar shows its disabled refresh icon throughout that operation. This supersedes the handoff to the toolbar described in [012](012-reload-feedback.md) and the early dismissal of the pull control described in [010](010-release-reload.md).

SwiftUI’s refresh action awaits the Timeline refresh again. The window tracks the lifetime of that work separately from the scroll gesture so the toolbar yields even after the scroll phase becomes idle. The system retracts the pull control at completion.

## Validation

Both simulator pulls retained the system spinner after release. The accessibility tree showed a disabled toolbar arrow during the requests and an enabled arrow after completion. Each injected TVMaze 503 retried to a live 200.

The raw footage still shows one frame at the list’s resting position immediately before the native return animation. In both pulls the December 11 heading goes from y=305 pt to y=244 pt for one frame, returns near y=304 pt, then settles. A 30 fps conversion missed the flash. Inspecting every encoded frame confirmed it. The underlying cause was not isolated.

All 19 focused simulator tests, both package test runs, and the macOS build passed.
