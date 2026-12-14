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
        let outerOpacity: CGFloat
        let slotWidth: CGFloat
        let visibleNeighbors: Int
        let limitsPosterBias: Bool
        /// Space held above the centered poster for the watch dates; 0 when there is no room.
        var headerHeight: CGFloat = 0

        /// Below this card width, such as on the landscape shelf, the badges crowd the poster.
        static let minimumBadgeCardWidth: CGFloat = 180
        static let hiddenCardOffset: CGFloat = 10_000
        static let roomyHeaderLift: CGFloat = 16

        var reflectionHeight: CGFloat { cardSize.height * Self.reflectionFraction }
        var showsPosterBadges: Bool { cardSize.width >= Self.minimumBadgeCardWidth }
        var renderedHeight: CGFloat { cardSize.height + Self.reflectionGap + reflectionHeight }
        var perspective: CGFloat { visibleNeighbors == 1 ? 0.5 : 0.26 }
        var showsHeader: Bool { headerHeight > 0 }

        /// Space left over after placing the header, poster and reflection as one group.
        private func spareHeight(in slotHeight: CGFloat) -> CGFloat {
            max(0, slotHeight - headerHeight - renderedHeight)
        }

        private func posterBias(for spareHeight: CGFloat) -> CGFloat {
            let bias = spareHeight * 0.32
            // Keep the low placement in compact layouts, but cap it in roomy windows.
            return limitsPosterBias ? min(bias, 24) : bias
        }

        /// The top of the header within the slot.
        ///
        /// Roomy windows lift it up to
        /// `roomyHeaderLift` further from the poster, out of space the posters do not use.
        func headerTop(in slotHeight: CGFloat) -> CGFloat {
            let spare = spareHeight(in: slotHeight)
            let top = spare / 2 + posterBias(for: spare)
            return limitsPosterBias ? max(0, top - Self.roomyHeaderLift) : top
        }

        /// How far the poster and reflection move down from the slot's center.
        func posterOffset(in slotHeight: CGFloat) -> CGFloat {
            posterBias(for: spareHeight(in: slotHeight)) + headerHeight / 2
        }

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
            func visibility(through limit: CGFloat) -> CGFloat {
                1 - min(max((magnitude - limit) * 2, 0), 1)
            }
            let opacity =
                visibleNeighbors == 1
                ? visibility(through: 1)
                : max(visibility(through: 3), outerOpacity * visibility(through: 5))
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
        /// The Gallery's height and the library width before the inspector takes its share.
        var availableSize: CGSize
        var dynamicTypeSize: DynamicTypeSize = .large
        /// Height the watch dates header asks for; 0 when it is turned off.
        var headerHeight: CGFloat = 0
        var limitsPosterBias = false
        /// Landscape iPhone only. 0 keeps the bars, 1 fills the shelf with three neighbors.
        var immersion: CGFloat?
    }

    func layout(for input: Input) -> Layout {
        let width = max(0, input.availableSize.width)
        let height = max(0, input.availableSize.height)
        // Decide the arrangement from the full height, so the header never flips it.
        let isWide = width > height * 1.45
        let full = layout(width: width, posterHeight: height, isWide: isWide, input: input)
        guard (input.immersion ?? 0) == 0, input.headerHeight > 0 else { return full }

        // Keep the header only while the posters stay large enough to carry badges.
        var withHeader = layout(
            width: width, posterHeight: height - input.headerHeight, isWide: isWide, input: input
        )
        guard withHeader.showsPosterBadges else { return full }
        withHeader.headerHeight = input.headerHeight
        return withHeader
    }

    private func layout(width: CGFloat, posterHeight: CGFloat, isWide: Bool, input: Input) -> Layout {
        let shelfWidth = max(0, width - 24) / 5.1
        let widthLimit =
            isWide
            ? shelfWidth
            : width * (input.dynamicTypeSize.isAccessibilitySize ? 0.74 : 0.68)
        let heightLimit =
            max(0, posterHeight - Layout.reflectionGap) / (1.5 * (1 + Layout.reflectionFraction))
        let progress = min(max(input.immersion ?? 0, 0), 1)
        let cardWidth = min(widthLimit + (width - widthLimit) * progress, heightLimit, 420)
        // Keep paging independent of bar insets and caption height throughout the transition.
        let strideWidth = input.immersion == nil ? cardWidth : shelfWidth
        return Layout(
            cardSize: CGSize(width: cardWidth, height: cardWidth * 1.5),
            outerOpacity: 1 - progress,
            slotWidth: max(1, strideWidth * 0.46),
            visibleNeighbors: progress == 1 ? 3 : (isWide ? 5 : 1),
            limitsPosterBias: input.limitsPosterBias
        )
    }
}
