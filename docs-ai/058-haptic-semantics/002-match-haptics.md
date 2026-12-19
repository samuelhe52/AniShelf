# 058.002 — AI match haptics

## Context

Each poster played the tick for its own match. The first attempt timed that tick to the poster's bump. On iPhone, the maintainer felt matches on screen but missed those off screen, so scrolling changed how active the check felt. Ticking for every match across a large library could go too far the other way.

## Decision

The category draft sheet now owns the automatic ticks, so they don't depend on which posters are visible. It plays one tick per match, up to four, 90 ms apart. Batches that finish while ticks are still playing share that limit, and a batch with no matches stays silent. The ticks describe the check as a whole and no longer line up with individual poster bumps.

Manual corrections still tick immediately from the poster. A correction also cancels that poster's bump if it hasn't started, so the app doesn't celebrate a match the user just removed.

## Evidence

The maintainer tried this version on an iPhone on 2026-12-17 and was happy with how it feels.
