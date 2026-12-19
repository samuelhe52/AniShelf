# Detail backdrops and small previews

The 1,200 px backdrop looked soft when enlarged for immersive detail. All detail
layouts share `detailBackdrop` so rotation and expansion keep the same image.
TMDb's next rendition above `w1280` is `original`. The 3,840 px limit bounds
the decoded long edge, while transfer size depends on the original file.

Library prefetch warms that same processed image with the existing 90-day
expiration. A 3,840 × 2,160 bitmap at four bytes per pixel costs about 32 MiB
before encoding. Each prefetch batch allows one detail backdrop at a time
and leaves the other slots available for smaller artwork. The downloader
applies the processor on first decode and prefetch serializes that result.

Widgets and the Mac screen saver settings preview keep `backdrop` at 1,200 px.
On a miss, `TMDbImage.loadPreview` reads the compressed detail cache entry
with its own key and a preview decoder. This avoids loading a full bitmap
into memory or writing a second cache entry. If both caches miss, only
`w1280` is requested. The actual screen saver export is independent.

Earlier releases cached `w1280`. Detail can show that file while fetching
the larger image and keep it if the fetch fails. Entry deletion covers both
keys. No cache reset is required.
