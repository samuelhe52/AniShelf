# 052.011 — Shared TVMaze gateway retry

The release investigation found gateway failures on the combined episode request and on other TVMaze requests (see [010](010-release-reload.md)).

The client retries an HTTP 502, 503, or 504 once, after 500 ms, with the same URL. Rate-limit retries are counted separately.

An earlier version of this fix retried a 502 on the combined request with the embed values reversed, because one probe returned 502 in one order and 200 in the other. Later probes returned 200 in both orders, so the plain retry replaced it.

Timeline retries take a slot from the same pacer as first requests. Without that, fast gateway failures could send retries alongside the next show's request, exceed TVMaze's 20-requests-per-10-seconds budget, and draw 429s during recovery. The client takes a `beforeRetry` hook, and the Timeline passes its pacer through it.
