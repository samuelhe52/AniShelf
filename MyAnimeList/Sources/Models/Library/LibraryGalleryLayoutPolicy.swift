//
//  LibraryGalleryLayoutPolicy.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/7/14.
//

import SwiftUI

/// Sizes the posters within the space remaining above the Gallery caption.
struct LibraryGalleryLayoutPolicy {
    static let viewportSpace = "gallery-viewport"

    struct Layout: Equatable {
        static let reflectionGap: CGFloat = 1
        static let reflectionFraction: CGFloat = 0.22

        let cardSize: CGSize
        let slotWidth: CGFloat
        let visibleNeighbors: Int

        /// Below this card width, such as on the landscape shelf, the badges crowd the poster.
        static let minimumBadgeCardWidth: CGFloat = 180
        static let hiddenCardOffset: CGFloat = 10_000

        var reflectionHeight: CGFloat { cardSize.height * Self.reflectionFraction }
        var showsPosterBadges: Bool { cardSize.width >= Self.minimumBadgeCardWidth }
        var renderedHeight: CGFloat { cardSize.height + Self.reflectionGap + reflectionHeight }
        var perspective: CGFloat { visibleNeighbors == 1 ? 0.5 : 0.26 }

        struct Pose {
            let angle: CGFloat
            let scale: CGFloat
            let offset: CGFloat
            let opacity: Double
        }

        func pose(at distance: CGFloat) -> Pose {
            let magnitude = abs(distance)
            let side: CGFloat = distance < 0 ? -1 : 1
            let current = projection(at: magnitude)
            let limit = CGFloat(visibleNeighbors)
            let opacity = 1 - min(max((magnitude - limit) * 2, 0), 1)
            guard opacity > 0 else {
                // A hidden card's layout slot lies under the visible neighbors, and a
                // render-only transform cannot turn off its hit testing. Park it far
                // outside the viewport so it never takes a touch.
                return Pose(angle: 0, scale: 1, offset: side * Self.hiddenCardOffset, opacity: 0)
            }

            // At any scroll phase the innermost pair straddles the viewport center.
            // Interpolate between their positions, then pack the rest outwards from
            // the two projected edges. Every neighboring pair uses the same gap.
            let steps = Int(magnitude.rounded(.down))
            let phase = magnitude - CGFloat(steps)
            var previous = projection(at: phase)
            let opposite = projection(at: 1 - phase)
            var center = phase * (previous.inner + opposite.inner + 2)
            for step in 0..<steps {
                let next = projection(at: phase + CGFloat(step + 1))
                center += previous.outer + next.inner + 2
                previous = next
            }

            return Pose(
                angle: -side * current.angle,
                scale: current.scale,
                offset: side * center - distance * slotWidth,
                opacity: Double(opacity)
            )
        }

        private func projection(at magnitude: CGFloat) -> (
            angle: CGFloat, scale: CGFloat, inner: CGFloat, outer: CGFloat
        ) {
            let turn = min(magnitude, 1)
            let angle = sin(turn * .pi / 2) * (visibleNeighbors == 1 ? 45 : 42) * .pi / 180
            let scale = 1 - 0.12 * turn - 0.04 * min(max(magnitude - 1, 0), 4)
            let halfWidth = cardSize.width / 2
            let projectedHalf = halfWidth * cos(angle) * scale
            let depth = halfWidth * sin(angle) * perspective / max(renderedHeight, 1)
            return (angle, scale, projectedHalf / (1 + depth), projectedHalf / (1 - depth))
        }
    }

    struct Input {
        var availableSize: CGSize
        var dynamicTypeSize: DynamicTypeSize = .large
    }

    func layout(for input: Input) -> Layout {
        let width = max(0, input.availableSize.width)
        let height = max(0, input.availableSize.height)
        let isWide = width > height * 1.45
        let widthLimit =
            isWide
            ? max(0, width - 24) / 5.1
            : width * (input.dynamicTypeSize.isAccessibilitySize ? 0.74 : 0.68)
        let heightLimit = max(0, height - Layout.reflectionGap) / (1.5 * (1 + Layout.reflectionFraction))
        let cardWidth = min(widthLimit, heightLimit, 420)
        return Layout(
            cardSize: CGSize(width: cardWidth, height: cardWidth * 1.5),
            slotWidth: max(1, cardWidth * 0.46),
            visibleNeighbors: isWide ? 5 : 1
        )
    }
}
