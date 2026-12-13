# 054.019 — Full-color artwork in Clear and Tinted

**Always Show in Full Color** is off by default. Each widget instance can opt in without changing the artwork exported for other widgets, even when two copies show the same title.

[WidgetKit supports full color for media images](https://developer.apple.com/documentation/widgetkit/optimizing-your-widget-for-accented-rendering-mode-and-liquid-glass). Set it on `WidgetArtwork`, not on the whole widget. The system still tints text and gradients, so captions need the [same fade](017-artwork-fade.md) even when the poster keeps its colors.

Keep posters outside `widgetAccentable()` groups. In Tinted on the iOS 27.2 simulator, accenting the entire Week Ahead column turned today’s full-color poster solid white. Only the date and count labels need the accent.
