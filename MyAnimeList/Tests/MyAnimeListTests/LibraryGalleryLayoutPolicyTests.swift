//
//  LibraryGalleryLayoutPolicyTests.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/7/14.
//

import SwiftUI
import Testing

@testable import MyAnimeList

struct LibraryGalleryLayoutPolicyTests {
    private let policy = LibraryGalleryLayoutPolicy()

    @Test func portraitShowsOneNeighborOnEachSide() {
        let size = CGSize(width: 402, height: 650)
        let layout = policy.layout(for: .init(availableSize: size))

        #expect(layout.cardSize.width == size.width * 0.68)
        #expect(layout.slotWidth > 0 && layout.slotWidth < layout.cardSize.width)
        #expect(layout.pose(at: 0).angle == 0)
        #expect(layout.pose(at: 0).scale == 1)
        #expect(layout.pose(at: 1).opacity == 1)
        #expect(layout.pose(at: 2).opacity == 0)
        let spare = size.height - layout.renderedHeight
        #expect(abs(layout.posterOffset(in: size.height) - spare * 0.32) < 0.001)
    }

    @Test func landscapeShowsFiveNeighborsAndFitsTheReflection() {
        let size = CGSize(width: 746, height: 235)
        let layout = policy.layout(for: .init(availableSize: size))

        #expect(layout.renderedHeight <= size.height + 0.001)
        #expect(layout.pose(at: 5).opacity == 1)
        #expect(layout.pose(at: 6).opacity == 0)
        #expect(layout.pose(at: 5).scale < layout.pose(at: 1).scale)
    }

    @Test func phoneRotationKeepsScrollTargetsWhileNeighborsFadeIn() {
        let portrait = policy.layout(
            for: .init(availableSize: CGSize(width: 402, height: 591), phonePagingWidth: 874))
        // Landscape insets narrow the shelf, but the scroll targets still span the long edge.
        let landscape = policy.layout(
            for: .init(availableSize: CGSize(width: 750, height: 197), phonePagingWidth: 874))

        #expect(portrait.viewportWidth == landscape.viewportWidth)
        #expect(portrait.slotWidth == landscape.slotWidth)
        #expect(abs(portrait.slotWidth * portrait.pagingScale - portrait.cardSize.width * 0.46) < 0.001)
        #expect(landscape.pagingScale == 1)
        #expect(portrait.artworkRadius == 2.5)
        #expect(landscape.artworkRadius > 5.5)
        #expect(portrait.cardSize.width > landscape.cardSize.width)
        let halfway = midpoint(portrait, landscape)
        #expect(halfway.pose(at: 0).offset == 0)
        #expect(halfway.pose(at: 1).opacity == 1)
        #expect(halfway.pose(at: 2).opacity == 0.5)
        #expect(halfway.pose(at: 5).opacity == 0.5)
        #expect(halfway.pose(at: 5).offset < LibraryGalleryLayoutPolicy.Layout.hiddenCardOffset)
    }

    @Test func immersionFillsHeightWithoutMovingScrollTargets() {
        let standard = policy.layout(for: .init(availableSize: CGSize(width: 746, height: 235), phonePagingWidth: 746))
        let expanded = policy.layout(
            for: .init(
                availableSize: CGSize(width: 746, height: 355), phonePagingWidth: 746, headerHeight: 84,
                isImmersive: true))

        #expect(expanded.slotWidth == standard.slotWidth)
        #expect(expanded.pagingScale == 1)
        #expect(expanded.artworkRadius == 4.5)
        #expect(expanded.cardSize.width > standard.cardSize.width * 1.4)
        #expect(abs(expanded.renderedHeight - 355) < 0.001)
        #expect(!expanded.showsHeader)
        #expect(expanded.pose(at: 3).opacity == 1)
        #expect(expanded.pose(at: 4).opacity == 0)
        #expect(expanded.pose(at: 4).offset == LibraryGalleryLayoutPolicy.Layout.hiddenCardOffset)

        let halfway = midpoint(standard, expanded)
        #expect(halfway.slotWidth == standard.slotWidth)
        #expect(standard.cardSize.width < halfway.cardSize.width && halfway.cardSize.width < expanded.cardSize.width)
        #expect(halfway.pose(at: 0).offset == 0)
        #expect(halfway.pose(at: 5).opacity == 0.5)
        #expect(halfway.pose(at: 5).offset < LibraryGalleryLayoutPolicy.Layout.hiddenCardOffset)
    }

    private func midpoint(
        _ start: LibraryGalleryLayoutPolicy.Layout, _ end: LibraryGalleryLayoutPolicy.Layout
    ) -> LibraryGalleryLayoutPolicy.Layout {
        var layout = end
        var delta = start.animatableData - end.animatableData
        delta.scale(by: 0.5)
        layout.animatableData += delta
        return layout
    }

    @Test func accessibilityCaptionLeavesRoomForPosterAndReflection() {
        let size = CGSize(width: 402, height: 420)
        let layout = policy.layout(for: .init(availableSize: size, dynamicTypeSize: .accessibility2))

        #expect(layout.pose(at: 1).opacity == 1)
        #expect(layout.pose(at: 2).opacity == 0)
        #expect(layout.cardSize.width > 0)
        #expect(layout.renderedHeight <= size.height + 0.001)
    }

    @Test func watchDatesHeaderNeedsRoomForBadgeSizedPosters() {
        let portrait = policy.layout(for: .init(availableSize: CGSize(width: 402, height: 650), headerHeight: 84))
        #expect(portrait.headerHeight == 84)
        #expect(portrait.pose(at: 1).opacity == 1)
        #expect(portrait.pose(at: 2).opacity == 0)
        #expect(portrait.renderedHeight + portrait.headerHeight <= 650 + 0.001)

        let landscape = policy.layout(for: .init(availableSize: CGSize(width: 746, height: 235), headerHeight: 84))
        #expect(!landscape.showsHeader)
        #expect(landscape == policy.layout(for: .init(availableSize: CGSize(width: 746, height: 235))))
    }

    @Test(arguments: [CGFloat(0), 84])
    func roomyLayoutsLimitPosterBiasAndKeepTheHeaderAligned(headerHeight: CGFloat) {
        for size in [CGSize(width: 1032, height: 1160), CGSize(width: 1376, height: 860)] {
            let layout = policy.layout(
                for: .init(availableSize: size, headerHeight: headerHeight, limitsPosterBias: true)
            )
            let posterTop = (size.height - layout.renderedHeight) / 2 + layout.posterOffset(in: size.height)
            let spare = size.height - layout.renderedHeight - headerHeight

            #expect(layout.headerHeight == headerHeight)
            #expect(abs(posterTop - (spare / 2 + 24 + headerHeight)) < 0.001)
            #expect(
                abs(
                    layout.headerTop(in: size.height) + headerHeight + LibraryGalleryLayoutPolicy.Layout.roomyHeaderLift
                        - posterTop)
                    < 0.001
            )
        }
    }

    @Test func sidePostersTurnAndMoveSymmetricallyAtFractionalPositions() {
        let layout = policy.layout(for: .init(availableSize: CGSize(width: 746, height: 235)))
        let left = layout.pose(at: -1.25)
        let right = layout.pose(at: 1.25)

        #expect(left.angle == -right.angle)
        #expect(left.offset == -right.offset)
        #expect(left.scale == right.scale)
        #expect(right.angle < 0)
        #expect(right.offset > 0)
    }
}
