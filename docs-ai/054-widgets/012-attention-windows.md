# 054.012 — Choosing the visible artwork window

## Context

[011](011-artwork-framing.md) switched between single-subject framing, an attention
centroid and a centered crop. Small changes to the analysis resolution could trip
the single-object cutoff. One backdrop scored 0.6494 at 540 pixels and 0.6519 at
480 pixels, moving its square frame by 64 points. A centroid also loses the
distinction between one peak and two separated peaks.

## Decision

The iOS app submits objectness and attention requests together to Apple Vision
on the existing serial encoding queue. It still analyzes a maximum 540-pixel edge
once per poster or backdrop. List thumbnails skip analysis. The widget does no
inference and needs neither a model download nor network access.

- `WidgetArtworkSaliency.swift` saves the union of two or more object boxes with
  confidence at least 0.50 and area at least 2% each. A single box has no special
  cutoff. The app sums squared attention by column and row, reducing each axis
  to 34 bytes normalized to its peak. The JPEG EXIF comment holds both profiles
  and the optional group bounds. The 68 raw bytes exclude JSON and EXIF overhead.
  The `focus-v3` filename variant refreshes the affected artwork.
- `WidgetArtworkFocus.swift` shares the geometry between app and extension.
  Aspect fill trims only one axis. If the group fits, keep it with up to 4% padding
  and minimal displacement. Otherwise score 51 positions including both edges and
  center. Sum the attention inside each window, tapering the outer 18% on each
  side to zero. Subtract 0.4 times the squared displacement in normalized image
  coordinates from the retained fraction. Favoring center discourages marginal moves.
- In vertical crops with a bottom caption, reduce the reward gradually from 100%
  at 40% frame height to 75% at 85% height. This is a soft preference. It does
  not try to predict line breaks. Full-bleed small artwork, overlaid medium shelf
  cards and full-color Three Picks use it. Separate labels and the large
  caption-measured band use the plain score. A missing usable profile leaves
  an unfittable scene centered. Missing metadata or a failed request still
  permits a centered JPEG.

## Evidence and limits

An exploratory comparison used 144 distinct backdrops from one simulator library,
458 approximate head marks and four representative frames per image. A crop counted
as affected if more than 5% of any marked diameter fell outside the frame on the
cropped axis. The 576 crops include different views of the same images.

| Method | Square | Large band | Medium | Three Picks | Affected |
| --- | ---: | ---: | ---: | ---: | ---: |
| Previous policy | 61 | 32 | 18 | 59 | 170 |
| Lower lone-object cutoff to 0.60 | 61 | 33 | 18 | 57 | 169 |
| Centroid fallback for rejected objects | 60 | 31 | 17 | 49 | 157 |
| Compact window without caption adjustment | 55 | 26 | 10 | 37 | 128 |
| Compact window with caption adjustment | 55 | 26 | 13 | 40 | 134 |

The caption adjustment traded some geometric coverage for less overlap. In an
approximate Japanese Three Picks preview, 104 marks were clipped or had their
centers behind a caption line, versus 108 without the adjustment and 134 under
the previous policy. Across all frames 69 crops lost fewer heads and 19 lost
more than before. The proxy misses composition, relative importance and
localization differences. A separate face detector gave little extra benefit.

In four order-balanced passes on prepared macOS bitmaps, median analysis time
for 144 images was 1.80 seconds for combined requests and 2.14 seconds for the
previous selective sequence. These exclude decoding, resizing and JPEG encoding.
The Swift implementation matched all 576 study positions after JPEG round trips.
The simulator exported the shelf with centered fallback. A separate simulator
SwiftUI render used JPEGs analyzed on macOS. Physical iPhone inference quality,
latency, and performance on independent libraries remain unverified.
