# 054.015 — Schedule freshness for widget counts

## Context

The [short-visit fallback](014-first-install.md) in `cad7da3b` can build a new
week from disk before a refresh finishes. Once the last cached episode airs,
an old record can make all seven days look empty.

## Change

`AiringTimelineBuilder` keeps cached rows for Timeline and Up Next. It publishes
coverage for Week Ahead and the circular accessory only when every tracked
series has a record within the TMDb refresh window. This applies to both the
disk fallback and Timeline updates. A language change alone leaves dates valid.

The check runs when building a schedule. It does not change the lifetime of
an already published snapshot.
