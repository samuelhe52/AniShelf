# 055 — Caption-aware artwork cropping: Outcome

## Decision

The app and `ScreenSaverKit` pin [SubjectFrame 0.3.0](https://github.com/samuelhe52/SubjectFrame/tree/0.3.0). The public package contains the supported API. Experimental selectors remain in a private archive. AniShelf analyzes artwork once; the widget and screen saver read the saved analysis without running Vision.

| Surface | Framing | Caption |
| --- | --- | --- |
| Widget artwork | Original widget composition | Fixed by the layout |
| Screen saver backdrop | Same composition policy, including on portrait displays | Bottom left, or either bottom corner with Smart Text Placement |

Optimizing the whole crop for a label could bring a poster logo back into view at the expense of the people in the picture. The new selector chooses the crop first. Caption alternatives can move the label but never the artwork. Across 272 thumbnails, three frame sizes and two caption settings, the extracted selector matched the original widget offsets in all 1,632 comparisons.

## Upgrade

Widget hero JPEGs refresh under a new filename. The screen saver reuses exported images and rebuilds their analysis. Its manifest stays at schema 3 and accepts older snapshots with subject boxes. The installed saver still needs an update because its build ID changes. After updating AniShelf, reinstall it from Settings → Screen Saver → Install.
