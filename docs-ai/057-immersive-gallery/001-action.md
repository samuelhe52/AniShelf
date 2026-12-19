# 057 — Immersive Gallery

## Outcome on 2026-12-14

`LibraryView` applies `LibraryGalleryImmersive` only to the carousel on a
compact-height phone without a vertical toolbar. The vertical edge check
follows [Duo toolbar adaptation](../031-iphone-duo-adaptation/004-vertical-library-toolbar.md).
Search, selection and Settings suspend the preference. The buttons, caption’s VoiceOver
action and two-finger gesture share one toggle. The key stays out of
`cloudSyncedPreferenceKeys`. Gallery already excludes the category strip.

## Why the animation needs two changes

- `LibraryGalleryLayoutPolicy` uses the normal wide shelf’s width limit to
  set a constant paging stride on landscape phones. The painted posters can
  grow independently. The scroll view’s stride-based identity still restores
  the selected entry on rotation. The trade-off is the same swipe distance
  for both sizes.
- Keeping the scroll view alive alone still produced a jump. The navigation
  bars changed the viewport’s origin and height in one layout pass.
  `AnimatedShelf` originally compensated for the new origin and interpolated
  the remaining height after the caption. [050.007](../050-gallery-cover-carousel/007-phone-rotation.md)
  extended interpolation to the whole `Layout`. [050.008](../050-gallery-cover-carousel/008-repeated-rotation.md)
  tracks the midpoint instead and animates the bars only on an explicit
  toggle. Rotation already moves the bars with the window. Letting SwiftUI
  animate the compensation again briefly clipped the row. At each step the policy
  packs the projected edges and fades neighbors four and five before
  [parking hidden cards](../050-gallery-cover-carousel/002-visualeffect-transforms.md)
  outside the hit region. Ordinary swipes still use render-only transforms.

The poster viewport originally ignored horizontal safe areas on landscape phones.
Clipping it to the safe width cut through the third neighbors and left blank
strips on both sides. [050.008](../050-gallery-cover-carousel/008-repeated-rotation.md)
keeps the shelf inset and extends drawing and hit testing to the edges.
The caption and exit control stay inset. The expanded
poster has 18 pt of top clearance, interpolated with the viewport.

On exit the glass button used to drop by the navigation inset (78 pt on the
test phone) before fading. It now sits on the outside of the navigation stack.
The returning bars also blurred the still-expanded posters, and the two-line
caption overlapped the reflection. The landscape carousel suppresses the bar
background and vertical scroll edge effect and delays the returning title.

`AnimeEntryCard` keeps the centered decorations mounted when the poster crosses
the 180 pt badge threshold. The opacity animation is scoped to that modifier.
Animating the whole overlay made the score pill lag behind the shrinking
poster and drift into its reflection. Hidden badges cannot take taps or focus.

A simultaneous magnification gesture allowed a short spread to tap a side
poster. The high-priority gesture recognizes movement early, then switches
only on release beyond a 10% change in the applicable direction. Spread to
enter and pinch to exit. One-finger taps and swipes remain available.

## Evidence

On the iOS 27.2 iPhone 18 Pro simulator with the simulator library, the centered
poster measured 107 × 160 pt with controls and 184 × 276 pt without. A recording
of both directions showed intermediate sizes and the same interior entry.
Tapping a side poster beyond the horizontal safe area centered it. Both
landscape orientations showed artwork out to the screen edges. Pinching and
spreading preserved the center, including a 35% spread that previously moved
one card. A 6% spread did nothing. Portrait restored the bars, and landscape
restored immersion with the same poster centered. The saved choice
also survived relaunch. Classic retained both bars with the preference enabled.
Search kept its controls across rotation and dismissal restored immersion.
The fixture's TMDb key could not fetch live results. VoiceOver operation,
iPad and Duo runtime behavior remain unverified.

`immersionFillsHeightWithoutMovingScrollTargets`
checks intermediate packing, stride and hidden-card placement.

For interactive checks, omit the `-LibraryGalleryImmersive` launch argument.
It overrides the saved preference and reproduced a stuck toggle. Relaunching
without it restored repeated entry and exit.

## Follow-up

The latest What’s New entry belongs to the already tagged 1.108.0. Suggested
copy for the next release and the Gallery page in the website repository:

> Turn your iPhone sideways in CoverFlow and spread two fingers or tap the
> expand button beside Settings to enter Immersive Mode. Pinch to exit.
