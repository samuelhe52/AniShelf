# 054.011 — Framing groups in widget artwork

## Context

[Full shelf rotation](010-full-shelf.md) introduced subject-aware artwork. The initial
crop centered ambiguous groups. That could cut off a character even when the group fit
inside the widget. Picking the largest subject could push the others farther out.
The same backdrop may fill a square, a band whose height depends on its caption, or a
shallow Three Picks strip. Each shows a different part of the source.

## Change

The following describes the original policy. [012](012-attention-windows.md)
replaces the single-object cutoff and the centroid with window scoring.

The app analyzes the first scaled bitmap once per poster or backdrop, with a maximum
edge of 540 pixels. It stores normalized, top-left coordinates in the JPEG's EXIF user
comment. The `focus-v2` filename variant refreshes these images while retaining cached
list thumbnails. The widget reads the metadata offline and decides how far to move
the image using the actual frame. Missing or unreadable metadata leaves it centered.

- Keep object boxes with confidence of at least 0.5 and area of at least 2% of the
  image. A lone box needs 0.65 confidence. A single subject covering up to 65% of the
  image keeps the existing framing that favors its upper portion above captions.
- For multiple boxes or a broader subject, save their combined bounds and request
  attention saliency. If the bounds fit, move as little as possible to keep them in
  frame with up to 4% padding on each side. Sacrifice padding before clipping a box.
- If the bounds cannot fit, consider only the axis cropped by aspect fill. Use the
  centroid of squared heatmap values when it lies at least 12.5% of the image width
  or 10% of the image height away from center on that axis. Otherwise stay centered.
  Clamp every shift to the available overflow. Failure of the second request leaves
  the combined bounds usable.

A comparison on 144 exported backdrops using macOS Vision found 50 ordinary single
subjects, 23 groups, 34 broad subjects and 37 without a reliable selection. For
*Medalist*, the attention rectangle included the extended arm. Weighting the peaks
instead moved a 164-point square about 47 points toward the face. A smaller sideways
shift lost most of a second character in an *Evangelion* scene, while comparable
vertical shifts kept faces visible in shallow strips. This informed the stricter
horizontal threshold. These are framing heuristics. Vision may miss characters.

## Export scheduling

During a cold export on the iPhone simulator, eight concurrent workers from schedule
and library publishing were waiting synchronously in Vision. Only the old thumbnails
remained. `WidgetPublisher` now runs encoding and Vision on a shared serial dispatch
queue. Image retrieval remains concurrent and callers suspend while encoding. The
simulator exported 144 distinct backdrops for 147 entries with centered fallback.
On-device Vision quality and throughput remain unverified.
