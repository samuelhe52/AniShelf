# 054.019 — Full-color artwork in Clear and Tinted

**Always Show in Full Color** is off by default. Each widget instance can opt in without changing the artwork exported for other widgets, even when two copies show the same title.

## How much artwork remains above the caption?

Judge each image separately. Three Picks is a large widget, but each of its three images has less height than a medium widget. The [original fade](017-artwork-fade.md) let the same wallpaper show through all three scenes.

| With full color on | Decision | Why |
| --- | --- | --- |
| Three Picks, small squares and medium From Your Shelf | Keep the image opaque. Reuse each layout’s normal dark gradient without increasing its strength. | The caption and fade take up much of each image. In the same-title medium comparison, the fade washed out the characters’ clothing and the stairs. Darkening the image kept those details visible behind readable text. |
| Large From Your Shelf | Keep the fade into glass behind the synopsis. | The image has enough uninterrupted space above the text. Across several titles the fade gave the synopsis a distinct background without obscuring the scene. |
| Lists and Week Ahead | Keep the system background and show the thumbnails in color. | The labels sit outside the images, so there’s no need to darken them. |

With the switch off, Clear and Tinted still recolor artwork and use the original fade. See [PR #45](https://github.com/samuelhe52/AniShelf/pull/45) for iPhone examples.

## WidgetKit constraints

[WidgetKit supports full color for media images](https://developer.apple.com/documentation/widgetkit/optimizing-your-widget-for-accented-rendering-mode-and-liquid-glass) but tints ordinary gradients white. `WidgetArtworkScrim` uses the gradient as a mask over a full-color black image so [017’s fixed framing](017-artwork-fade.md) still holds when the Mac changes appearance.

Keep posters outside `widgetAccentable()` groups. In Tinted on the iOS 27.2 simulator, accenting the entire Week Ahead column turned today’s full-color poster solid white. Only the date and count labels need the accent.
