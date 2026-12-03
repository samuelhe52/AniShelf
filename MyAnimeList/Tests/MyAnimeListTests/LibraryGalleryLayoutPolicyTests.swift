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

        #expect(layout.visibleNeighbors == 1)
        #expect(layout.cardSize.width == size.width * 0.68)
        #expect(layout.slotWidth > 0 && layout.slotWidth < layout.cardSize.width)
        #expect(layout.pose(at: 0).angle == 0)
        #expect(layout.pose(at: 0).scale == 1)
        #expect(layout.pose(at: 1).opacity == 1)
        #expect(layout.pose(at: 2).opacity == 0)
    }

    @Test func landscapeShowsFiveNeighborsAndFitsTheReflection() {
        let size = CGSize(width: 746, height: 235)
        let layout = policy.layout(for: .init(availableSize: size))

        #expect(layout.visibleNeighbors == 5)
        #expect(layout.renderedHeight <= size.height + 0.001)
        #expect(layout.pose(at: 5).opacity == 1)
        #expect(layout.pose(at: 6).opacity == 0)
        #expect(layout.pose(at: 5).scale < layout.pose(at: 1).scale)
    }

    @Test func accessibilityCaptionLeavesRoomForPosterAndReflection() {
        let size = CGSize(width: 402, height: 420)
        let layout = policy.layout(for: .init(availableSize: size, dynamicTypeSize: .accessibility2))

        #expect(layout.visibleNeighbors == 1)
        #expect(layout.cardSize.width > 0)
        #expect(layout.renderedHeight <= size.height + 0.001)
    }

    @Test func watchDatesHeaderNeedsRoomForBadgeSizedPosters() {
        let portrait = policy.layout(for: .init(availableSize: CGSize(width: 402, height: 650), headerHeight: 72))
        #expect(portrait.headerHeight == 72)
        #expect(portrait.visibleNeighbors == 1)
        #expect(portrait.renderedHeight + portrait.headerHeight <= 650 + 0.001)

        let landscape = policy.layout(for: .init(availableSize: CGSize(width: 746, height: 235), headerHeight: 72))
        #expect(!landscape.showsHeader)
        #expect(landscape == policy.layout(for: .init(availableSize: CGSize(width: 746, height: 235))))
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
