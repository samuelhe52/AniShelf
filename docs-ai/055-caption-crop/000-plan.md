# 055 — Caption-aware artwork cropping: Plan

| | |
| --- | --- |
| **Status** | Implemented |
| **Anchor date** | 2026-12-13 |
| **Related** | [Widget study](../054-widgets/012-attention-windows.md), [Screen saver](../042-mac-screen-saver/000-plan.md) |

## Background

A 16:9 backdrop on a 9:16 display keeps less than a third of its width. A centered crop can discard the subject before the screen saver decides where to place the title. Widgets already reposition the image, but their bottom-caption preference does nothing for a horizontal crop.

## Goals

- Analyze an upright bitmap once on device. Let clients cache the result and ask for aspect-fill crops with or without a measured caption.
- Preserve groups that fit. Prefer the first caption location unless moving it buys useful clearance. Give callers normalized, top-left geometry, not rendered pixels.
- Use the same selector for widgets and screen saver backdrops. Compare both with centered crops and the previous widget policy using real artwork.

## Design and decisions

Use the public [SubjectFrame](https://github.com/samuelhe52/SubjectFrame) Swift package. Separate Vision from selection so neither extension needs inference. The app owns file formats, invalidation, text layout and failure recovery. Keep old snapshots readable.

Two diagonal highlights and two on the opposite diagonal can have identical row and column sums, yet opposite corners are safe for a caption. Keep compact projections for framing. Save the two-dimensional map only when the client can move text. The comparison must separate moving the image from moving the text, and must not mistake an attention score for a human judgment.

No extra zoom, external models, public distribution of research code or changes to library data.

## Amendments

- Updated 2026-12-13: Moved the package to a private repository and restored the original widget composition after a larger library comparison.
- Updated 2026-12-13: Limited the production package to framing and caption placement on a fixed crop. See [Outcome](001-action.md).
