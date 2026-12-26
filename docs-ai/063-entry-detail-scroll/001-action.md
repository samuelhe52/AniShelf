# 063 — Top-align the portrait detail cards

## Decision

In `EntryDetailView.iOSPageContent`, both width frames around the cards now use `.top`. This keeps the column horizontally centered and gives it a stable top edge as lazy seasons change its height. The hero occupies its own 420 pt slot. With the existing padding, the first action should begin 404 pt below that slot's top.

## Evidence

On the iPhone 18 Pro simulator running iOS 27.3, the [two-scroll replay](000-plan.md#validation) left the artwork and title in place above a blank area. Reinstalling the original build after testing the change reproduced the gap with warm caches. This rules out a requirement for a fresh library insertion. The exact cause inside SwiftUI is unknown.

| Experiment | Observed result |
| --- | --- |
| Remove animations for episode loading and failure | A gap of about 90 pt remained. |
| Apply `geometryGroup()` to the cards | The controls still disappeared. |
| Move episodes into a separate stack | Three replays passed, but the layout needed separate spacing and width handling. |
| Top-align both existing width frames | The action row returned directly below the header. The episode list and its animations could stay intact. |

Check the rendered screen before inspecting the accessibility tree. On the broken build, the tree reported the correct button coordinates and the next screenshot showed the controls again.

Across six returns to the top with the aligned frames, the same 1,020 px crop starting at y=1,400 px showed identical pixels for the actions, statistics and tracking. These included a faster reversal and a return after jumping to Episodes, collapsing season one to reveal season two and reopening season one. This was a simulator check. The reporter's device and OS version were not verified.
