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

    /// Dimensions inside the scaled scroll view.
    ///
    /// Draw the poster and badges in screen points, then fit them to these
    /// bounds before the menu lifts them.
    struct ScrollMetrics {
        let slotHeight: CGFloat
        let posterScale: CGFloat
        let posterSize: CGSize
        let cornerRadius: CGFloat
        let reflectionGap: CGFloat
        let reflectionHeight: CGFloat
        let posterOffset: CGFloat

        var renderedHeight: CGFloat { posterSize.height + reflectionGap + reflectionHeight }
    }

    struct Layout: Equatable, Animatable {
        static let reflectionGap: CGFloat = 1
        static let reflectionFraction: CGFloat = 0.22

        var cardSize: CGSize
        var outerOpacity: CGFloat
        let viewportWidth: CGFloat
        let slotWidth: CGFloat
        /// Swipe distance in screen points per entry, independent of the fixed scroll targets.
        var pagingDistance: CGFloat
        var wideFraction: CGFloat
        let limitsPosterBias: Bool
        /// Space held above the centered poster for the watch dates; 0 when there is no room.
        var headerHeight: CGFloat = 0

        var animatableData: AnimatableValues<CGSize.AnimatableData, CGFloat, CGFloat, CGFloat, CGFloat> {
            get { .init(cardSize.animatableData, outerOpacity, headerHeight, wideFraction, pagingDistance) }
            set { (cardSize.animatableData, outerOpacity, headerHeight, wideFraction, pagingDistance) = newValue.value }
        }

        /// Below this card width, such as on the landscape shelf, the badges crowd the poster.
        static let minimumBadgeCardWidth: CGFloat = 180
        static let hiddenCardOffset: CGFloat = 10_000
        static let roomyHeaderLift: CGFloat = 16

        var reflectionHeight: CGFloat { cardSize.height * Self.reflectionFraction }
        var showsPosterBadges: Bool { cardSize.width >= Self.minimumBadgeCardWidth }
        var renderedHeight: CGFloat { cardSize.height + Self.reflectionGap + reflectionHeight }
        var cornerRadius: CGFloat { min(12, cardSize.width * 0.05) }
        var perspective: CGFloat { 0.5 - 0.24 * wideFraction }
        var pagingScale: CGFloat { pagingDistance / slotWidth }

        /// Convert once per shelf layout, including intermediate rotation frames.
        ///
        /// The viewport and slot widths are already in scroll coordinates.
        func scrollMetrics(in height: CGFloat) -> ScrollMetrics {
            let scale = 1 / pagingScale
            return ScrollMetrics(
                slotHeight: height * scale,
                posterScale: scale,
                posterSize: CGSize(width: cardSize.width * scale, height: cardSize.height * scale),
                cornerRadius: cornerRadius * scale,
                reflectionGap: Self.reflectionGap * scale,
                reflectionHeight: reflectionHeight * scale,
                posterOffset: posterOffset(in: height) * scale
            )
        }

        /// Keep one extra card ready beyond the half-slot fade at each edge.
        var artworkRadius: CGFloat {
            if outerOpacity > 0 { return 6.5 }
            return wideFraction > 0 ? 4.5 : 2.5
        }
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
            /// Horizontal displacement in scroll coordinates.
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
            let opacity = max(
                visibility(through: 1),
                wideFraction * visibility(through: 3),
                outerOpacity * visibility(through: 5)
            )
            guard opacity > 0 else {
                // A hidden card's layout slot lies under the visible neighbors, and a
                // render-only transform cannot turn off its hit testing. Park it far
                // outside the viewport so it never takes a touch.
                return Pose(angle: 0, scale: 1, offset: side * Self.hiddenCardOffset / pagingScale, opacity: 0)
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
                offset: (side * center - distance * pagingDistance) / pagingScale,
                opacity: Double(opacity)
            )
        }

        private func projection(at magnitude: CGFloat) -> (
            angle: CGFloat, scale: CGFloat, inner: CGFloat, outer: CGFloat
        ) {
            let turn = min(magnitude, 1)
            let angle = sin(turn * .pi / 2) * (45 - 3 * wideFraction) * .pi / 180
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
        /// Use the phone window's long edge for paging in either orientation.
        var phonePagingWidth: CGFloat?
        var dynamicTypeSize: DynamicTypeSize = .large
        /// Height the watch dates header asks for; 0 when it is turned off.
        var headerHeight: CGFloat = 0
        var limitsPosterBias = false
        var isImmersive = false
    }

    func layout(for input: Input) -> Layout {
        let width = max(0, input.availableSize.width)
        let height = max(0, input.availableSize.height)
        // Decide the arrangement from the full height, so the header never flips it.
        let isWide = width > height * 1.45
        let full = layout(width: width, posterHeight: height, isWide: isWide, input: input)
        guard !input.isImmersive, input.headerHeight > 0 else { return full }

        // Keep the header only while the posters stay large enough to carry badges.
        var withHeader = layout(
            width: width, posterHeight: height - input.headerHeight, isWide: isWide, input: input
        )
        guard withHeader.showsPosterBadges else { return full }
        withHeader.headerHeight = input.headerHeight
        return withHeader
    }

    private func layout(width: CGFloat, posterHeight: CGFloat, isWide: Bool, input: Input) -> Layout {
        func shelfWidth(for width: CGFloat) -> CGFloat { max(0, width - 24) / 5.1 }
        let widthLimit =
            isWide
            ? shelfWidth(for: width)
            : width * (input.dynamicTypeSize.isAccessibilitySize ? 0.74 : 0.68)
        let heightLimit =
            max(0, posterHeight - Layout.reflectionGap) / (1.5 * (1 + Layout.reflectionFraction))
        let cardWidth = min(input.isImmersive ? width : widthLimit, heightLimit, 420)
        func stride(for width: CGFloat) -> CGFloat { max(1, width * 0.46) }
        let slotWidth = stride(for: input.phonePagingWidth.map(shelfWidth) ?? cardWidth)
        return Layout(
            cardSize: CGSize(width: cardWidth, height: cardWidth * 1.5),
            outerOpacity: isWide && !input.isImmersive ? 1 : 0,
            viewportWidth: input.phonePagingWidth ?? width,
            slotWidth: slotWidth,
            pagingDistance: isWide || input.isImmersive ? slotWidth : stride(for: cardWidth),
            wideFraction: isWide || input.isImmersive ? 1 : 0,
            limitsPosterBias: input.limitsPosterBias
        )
    }
}
