//
//  WidgetArtworkSaliency.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/12.
//

#if os(iOS)
    import Foundation
    import Vision

    extension WidgetArtworkFocus {
        static func detect(in image: CGImage) -> Self? {
            let objects = VNGenerateObjectnessBasedSaliencyImageRequest()
            objects.revision = VNGenerateObjectnessBasedSaliencyImageRequestRevision1
            let attention = VNGenerateAttentionBasedSaliencyImageRequest()
            do {
                try VNImageRequestHandler(cgImage: image).perform([objects, attention])
            } catch {
                // A failed analysis must never prevent the JPEG from being exported.
                return nil
            }
            let regions = objects.results?.first?.salientObjects ?? []
            return select(
                from: regions.lazy.map { (bounds: $0.boundingBox, confidence: $0.confidence) },
                attention: attention.results?.first.flatMap { Attention(map: $0.pixelBuffer) }
            )
        }

        static func select(
            from regions: some Sequence<(bounds: CGRect, confidence: Float)>, attention: Attention?
        ) -> Self? {
            var bounds = CGRect.null
            var count = 0
            for (box, confidence) in regions where confidence >= 0.5 && box.width * box.height >= 0.02 {
                bounds = bounds.union(box)
                count += 1
            }
            // A single box can be a whole pose. Let attention frame it, even at low confidence.
            guard count > 1 else {
                return attention.map { Self(group: nil, attention: $0) }
            }
            // Vision boxes start at the bottom left. Bitmap rows and crops start at the top.
            bounds.origin.y = 1 - bounds.maxY
            return Self(group: bounds, attention: attention)
        }

        var exifComment: String? {
            guard let data = try? JSONEncoder().encode(self) else { return nil }
            return String(decoding: data, as: UTF8.self)
        }
    }

    extension WidgetArtworkFocus.Attention {
        init?(map: CVPixelBuffer) {
            guard CVPixelBufferGetPixelFormatType(map) == kCVPixelFormatType_OneComponent32Float,
                CVPixelBufferLockBaseAddress(map, .readOnly) == kCVReturnSuccess
            else { return nil }
            defer { CVPixelBufferUnlockBaseAddress(map, .readOnly) }
            guard let base = CVPixelBufferGetBaseAddress(map) else { return nil }
            let width = CVPixelBufferGetWidth(map)
            let height = CVPixelBufferGetHeight(map)
            let stride = CVPixelBufferGetBytesPerRow(map)
            var columns = [Float](repeating: 0, count: width)
            var rows = [Float](repeating: 0, count: height)
            for row in 0..<height {
                let values = base.advanced(by: row * stride).assumingMemoryBound(to: Float.self)
                for column in 0..<width {
                    let value = values[column]
                    guard value.isFinite, value > 0 else { continue }
                    let weight = value * value
                    columns[column] += weight
                    rows[row] += weight
                }
            }
            guard let x = Self.quantize(columns), let y = Self.quantize(rows) else { return nil }
            self.init(columns: x, rows: y)
        }

        private static func quantize(_ profile: [Float]) -> Data? {
            // The 68-pixel map contributes two samples per bin. Handle other map sizes too.
            var bins = [Double](repeating: 0, count: binCount)
            for (index, weight) in profile.enumerated() {
                bins[index * binCount / profile.count] += Double(weight)
            }
            guard let peak = bins.max(), peak.isFinite, peak > 0 else { return nil }
            return Data(bins.map { UInt8(($0 / peak * 255).rounded(.toNearestOrEven)) })
        }
    }
#endif
