# 054.007 — Remove the "+1" widget button; fix a cancelled-sync failure record

## Context

Samuel removed the iOS 27 "+1 episode" button from Continue Watching after the run: it
did not work well enough yet (SpringBoard showed the new count only on a later render,
so a tap looked missed). The Open Timeline control stays. The same pass fixed slice 5's
remaining sync follow-up ([006](006-design.md)).

## Change

- Removed `AddWidgetEpisodeIntent`, its app-side handler (`LibraryStore.recordWidgetEpisode`
  and the startup wiring), the progress-only publish that kept rows in place after a tap,
  the button views, their tests, and their strings. Continue Watching rows still open
  the entry. The per-kind snapshot revisions stay; they also stop an older artwork pass
  from overwriting a newer snapshot.
- Sync: when an apply/export failure is followed by a cancellation while widgets publish
  (an expired background task, a cancelled bootstrap), the pass now rechecks cancellation
  before rethrowing, so the cancellation wins and a bootstrap the canceller reset is no
  longer recorded as failed. Covered by
  `cancellationDuringWidgetPublishAfterExportFailureIsNotRecordedAsFailure`.

Interactive widget actions remain a could-have for later; the app-process intent route
(`allowedExecutionTargets = .main`) is the design to revisit, since the store is not in
the App Group.
