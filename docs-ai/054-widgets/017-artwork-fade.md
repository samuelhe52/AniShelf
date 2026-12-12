# 054.017 — Keep widget artwork in place

## Context

macOS changes widget appearance as windows gain or lose focus. The separate clear and tinted layouts from [008](008-single-entry-polish.md) made the image crop and caption jump on each switch.

## Change

On Mac and iOS, Up Next, Continue Watching, From Your Shelf and Three Picks keep the same framing and captions across appearances. Full color retains the dark gradient and the large shelf’s blurred reflection. In clear and tinted modes, [WidgetKit can tint gradients white](https://developer.apple.com/documentation/widgetkit/optimizing-your-widget-for-accented-rendering-mode-and-liquid-glass), so the artwork fades to transparency behind the text instead. StandBy and accessibility sizes keep their own layouts.
