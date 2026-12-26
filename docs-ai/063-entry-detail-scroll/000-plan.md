# 063 — Keep detail cards attached to the portrait header

| | |
| --- | --- |
| **Status** | Implemented ([action](001-action.md)) |
| **Anchor date** | 2026-12-26 |

## Failure

After scrolling into an expanded season and back, the header can return to its normal position while the rest of the sheet stays blank. On the iPhone 18 Pro simulator running iOS 27.3, reading the accessibility tree restored the missing controls. The tree reported the expected action row at y=466. Capture screenshots before querying accessibility.

## Approach

Isolate the animated change from a spinner to episode rows, then the layout of the lazy season list and its parent if needed. Keep manual disclosure animations, lazy episode loading and the stretchy header where possible.

## Validation

Open Attack on Titan in portrait with staff expanded, scoring off and status Watched. Scroll into the episodes and back twice, reversing the first swipe early. Verify in screenshots that the actions and cards return with the header, then check that episode loading and navigation still work.

On a 402 × 874 pt screen, open the sheet from the grid and wait 0.75 s. Use these swipes in sequence. Exact timing can vary with episode loading.

| From → to (pt) | Duration | Wait after |
| --- | --- | --- |
| (213, 790) → (213, 170) | 0.25 s | 0.58 s |
| (211, 180) → (211, 774) | 0.17 s | 1.05 s |
| (212, 780) → (212, 160) | 0.18 s | 1.30 s |
| (209, 165) → (209, 792) | 0.12 s | 1.55 s |
