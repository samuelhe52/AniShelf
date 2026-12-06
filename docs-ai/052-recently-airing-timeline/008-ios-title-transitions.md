# 052.008 — iOS title transitions

## Context

Gallery can show a category menu where List shows a count. Timeline replaces
the count with a two-line title. Replacing the entire toolbar item during a
style switch can leave the title area blank until the new item fades in.

## Change

One principal toolbar item holds the library and Timeline titles. The
navigation bar moves the existing container while the outgoing and incoming
labels fade. The View Style picker supplies the animation transaction.
Inactive titles leave the layout after the fade, so their widths cannot shift
the settled title.

The principal placement applies to Timeline as well as the other styles.
This supersedes the separate leading Timeline item introduced by `a3c1c6f0`.
An experiment with a persistent item at each placement shifted the List title
because the empty leading item still reserved space.

The Timeline placement was superseded by [009](009-leading-timeline-title.md).

## Validation

On the iPhone 18 Pro simulator running iOS 27.2, recordings showed the title
moving as its label changed in both directions between List and Timeline and
between Grid and Timeline. Timeline settled in the center of the principal
slot. iPad runtime behavior remains unverified.
