# 052.012 — Timeline reload feedback

The reload recording showed the footer disappearing abruptly. It also showed two indicators during a pull and during a history load. The native control was still visible during the rebound when the toolbar began to spin. History loading reported the same request in the row and the toolbar.

The notice fades and scales in an overlay of its own, so the animation reaches only the notice. On iOS, the list tells its window when it owns visible progress. It keeps the native pull indicator in charge through the scroll rebound and shows progress in the history row while history is loading. The toolbar yields during both states and shows progress for any refresh work still running once the pull settles.

## Validation

The updated iPhone simulator footage shows intermediate opacity frames when the footer appears and when it clears. The previous capture showed the visible notice go away in a single frame. The scroll view returns to its resting offset before the toolbar spinner becomes visible. Afterward, the December 11 heading stays at y=244 pt through the fade and network completion. The native spinner briefly crosses the moving Show Earlier Days label during the rebound.

During a separate history load, the row shows the spinner and the toolbar displays the disabled refresh icon. The accessibility tree keeps Show Earlier Days and its localized loading value. These captures used the three-entry simulator fixture, injected TVMaze 503s for the visible failure state, and live TVMaze responses during recovery.

The 19 focused simulator tests, both package test runs, and the macOS build passed.
