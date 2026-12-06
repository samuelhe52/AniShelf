# 050.006 — Stable scroll viewport during inspector transitions

## Context

On iPad, opening detail can send the posters briefly in the wrong direction before they slide left. The caption does not make that detour. The inspector changes the pane width and the scroll view’s centering margins just as the Gallery applies its compensating offset. The scroll view can adjust its content position separately, so that offset no longer holds the posters in place.

## Change

Give the carousel’s scroll view the full window width. Center it in the visible pane and clip it there. Only the visible frame moves with the inspector; the scroll view’s centering margins and target positions stay fixed. Real window resizes still reflow the carousel.

## Verification

In a landscape iPad Pro simulator recording, the poster jumped 200 pt to the right of the caption on opening. After the fix, they tracked within one pixel in the capture across two open/close cycles. In portrait, the poster moved in the right direction throughout both transitions. With the inspector open, swiping still centers a new poster. `LibraryGalleryLayoutPolicyTests` passed.
