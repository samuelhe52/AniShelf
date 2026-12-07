# 052.009 — Leading Timeline title

PR #35 brought both the leading title from `a3c1c6f0` and the later shared
principal item from `8cb1271f` into `main`. The shared item made Timeline
settle centered again on iPhone.

Timeline now uses its leading toolbar item. Grid, List, and Gallery use the
principal item, which keeps the category menu and count transitions from
[008](008-ios-title-transitions.md). SwiftUI handles the title swap across
the two placements when switching to or from Timeline.

The generic iOS build passed. Runtime placement for this follow-up remains
unverified.
