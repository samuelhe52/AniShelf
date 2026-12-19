# 050.008 — Repeated iPhone rotation

## What the earlier check missed

[007](007-phone-rotation.md) (`0b206251`) kept the same entry selected. In a
later iOS 27.3 Release recording, the next poster swept across it on both returns to
portrait. Tracking the center artwork gave a width change from about 107 to 223 pt
at 2.53 s and 107 to 215 pt at 4.55 s, before the window had turned one degree.
The second turn into landscape also skipped most of the resize.

Select an interior entry and turn the phone back and forth roughly once a second.
Pausing between turns can hide the issue. On the iPhone 18 Pro simulator the
0.35 s smooth spring was still updating `AnimatedShelf` near the next turn.
A trace showed its first changed width already at 256 pt on one return.
Removing the animation exposed intermediate layout proposals as narrow as
66 pt. Two Release runs without that logging reproduced the jump on all six
returns to portrait.

## Decision

- Give the phone shelf a 0.3 s ease-in-out resize. The finite duration avoids
  retargeting a lingering spring. Compare the interpolated `wideFraction`
  with its target so the first rotation frame skips the offset used for
  immersive mode's bar change.
- Keep the geometry reader inside the safe area in both orientations. With
  the landscape override the center could shift sideways by about 58 pt on
  return. The shelf draws and receives taps over the full paging width.
  Narrowing the hit area to the safe width left the outermost posters
  unresponsive near the edges.
- Center the shelf as a group in the space above the caption. The window
  and poster resize can advance on different frames. Aligning their top
  edges let the growing poster cross the caption. Immersive mode now uses
  the corresponding midpoint for its offset.
- In `AnimeEntryCard`, keep the projected artwork together with
  `geometryGroup()`. Without the group a neighboring poster
  could still overlap the center by 36–46 pt during the resize. Only the
  phone's mounted posters get this group. The original inverse horizontal
  scale outside the group was superseded by [009](009-context-menu.md).
- Animate the bars when the immersive preference changes. Observing the
  effective mode also started a spring on rotation and shifted the whole
  shelf sideways in immersive mode. See [057](../057-immersive-gallery/001-action.md).

The fixed scroll targets, swipe distance, image loading and projection math
stay in place. There is no second carousel or snapshot to keep in sync.

## Verification on 2026-12-19

On the iOS 27.3 iPhone 18 Pro simulator, a temporary driver requested a turn
every second in Release. Across 15 returns to portrait from both landscape
orientations (12 with an interior poster and three with the first poster),
the center grew from about 107 pt without the jump or overlap. On six more
returns from immersive mode the center stayed within 0.4 pt horizontally.
One showed a brief wider gap to the next poster. A few turns into landscape
still skipped intermediate sizes under the driver.

After removing the driver, simulator controls produced turns about 1.5 s
apart. On six standard returns the first measured growth was 2–5 pt. Three
immersive returns also kept the posters aligned. A portrait swipe moved one
entry and tapping its neighbor moved back. In immersive landscape, taps
outside both horizontal safe area insets still centered the tapped posters.

The layout test uses a 750 pt safe width in an 874 pt landscape window.
It checks scroll targets and poses. Detecting the timing failure still
requires watching a sequence of turns. Only the original recording is
from a physical phone.
