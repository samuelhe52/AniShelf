//
//  WidgetArtworkFocus.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/12.
//

import Foundation

/// Normalized top-left coordinates. Aspect fill only trims one axis, so two
/// projections of the heatmap suffice for every widget size.
struct WidgetArtworkFocus: Codable, Equatable, Sendable {
    struct Attention: Codable, Equatable, Sendable {
        static let binCount = 34
        let columns: Data
        let rows: Data
    }

    let group: CGRect?
    let attention: Attention?

    func offset(for image: CGSize, in frame: CGSize, hasBottomCaption: Bool) -> CGSize {
        guard image.width > 0, image.height > 0, frame.width > 0, frame.height > 0 else { return .zero }
        let scaleX = frame.width / image.width
        let scaleY = frame.height / image.height
        if scaleY > scaleX {
            let x = shift(
                length: image.width * scaleY, visible: frame.width, bounds: group.map { $0.minX...$0.maxX },
                profile: attention?.columns, hasBottomCaption: false
            )
            return CGSize(width: x, height: 0)
        }
        let y = shift(
            length: image.height * scaleX, visible: frame.height, bounds: group.map { $0.minY...$0.maxY },
            profile: attention?.rows, hasBottomCaption: hasBottomCaption
        )
        return CGSize(width: 0, height: y)
    }

    private func shift(
        length: CGFloat, visible: CGFloat, bounds: ClosedRange<CGFloat>?, profile: Data?, hasBottomCaption: Bool
    ) -> CGFloat {
        guard length > visible else { return 0 }
        let fraction = visible / length
        let overflow = (1 - fraction) / 2
        if let bounds {
            let spare = fraction - (bounds.upperBound - bounds.lowerBound)
            if spare >= 0 {
                // Make the smallest move that keeps everyone, yielding padding at the image edges.
                let margin = min(fraction * 0.04, spare / 2)
                let lower = overflow + margin - bounds.lowerBound
                let upper = 1 - overflow - margin - bounds.upperBound
                let shift = min(upper, max(lower, 0))
                return min(overflow, max(-overflow, shift)) * length
            }
        }
        guard let profile, profile.count == Attention.binCount else { return 0 }
        let weights = [UInt8](profile)
        let mass = CGFloat(weights.reduce(0) { $0 + Int($1) })
        guard mass > 0 else { return 0 }

        // Sample 51 legal positions including center and both edges. Score retained
        // attention, discounting the outer 18% where a subject risks being cut off.
        let halfSteps = 25
        var bestShift: CGFloat = 0
        var bestScore = -CGFloat.infinity
        for step in -halfSteps...halfSteps {
            let shift = overflow * (CGFloat(step) / CGFloat(halfSteps))
            var score: CGFloat = 0
            for (index, weight) in weights.enumerated() where weight > 0 {
                let position = (CGFloat(index) + 0.5) / CGFloat(Attention.binCount)
                let relative = (position - 0.5 - shift) / fraction + 0.5
                guard relative > 0, relative < 1 else { continue }
                var value = min(1, min(relative, 1 - relative) / 0.18)
                if hasBottomCaption {
                    // Fade the reward down to 75% between 40% and 85% of the frame height.
                    value *= 1 - 0.25 * min(1, max(0, (relative - 0.4) / 0.45))
                }
                score += CGFloat(weight) * value
            }
            score -= mass * 0.4 * shift * shift
            if score > bestScore {
                bestScore = score
                bestShift = shift
            }
        }
        // Moving the visible window to the right moves the artwork to the left.
        return -bestShift * length
    }
}
