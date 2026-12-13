//
//  BackdropPlacement.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/11/22.
//

import Foundation
import SubjectFrame

/// All layer frames are y-up. Only the selector's inputs and output are y-down.
package struct BackdropPlacement {
    package enum Side: String {
        case left, right
    }

    package private(set) var side: Side
    package let leftFrame: CGRect
    package let rightFrame: CGRect
    let imageFrame: CGRect
    private let screen: CGRect
    private let subjects: [ArtworkAnalysis.Subject]

    init(
        analysis: ArtworkAnalysis?, legacy: @autoclosure () -> ArtworkAnalysis? = nil,
        imageSize: CGSize, screen: CGRect, leftFrame: CGRect,
        subjectAwareText: Bool = ScreenSaverManifest.Settings.defaultBackdropSubjectAwareText
    ) {
        self.screen = screen
        self.leftFrame = leftFrame
        let artwork = analysis ?? legacy() ?? ArtworkAnalysis()
        subjects = artwork.subjects

        func normalized(_ frame: CGRect) -> CGRect {
            CGRect(
                x: (frame.minX - screen.minX) / screen.width, y: (screen.maxY - frame.maxY) / screen.height,
                width: frame.width / screen.width, height: frame.height / screen.height)
        }
        let captions: [CGRect]
        if leftFrame.isEmpty {
            rightFrame = .null
            captions = []
        } else {
            rightFrame = CGRect(
                x: screen.minX + screen.maxX - leftFrame.maxX, y: leftFrame.minY,
                width: leftFrame.width, height: leftFrame.height)
            // Turning off Smart Text Placement pins the text, not the artwork.
            captions = subjectAwareText ? [normalized(leftFrame), normalized(rightFrame)] : [normalized(leftFrame)]
        }
        let crop = artwork.crop(imageSize: imageSize, frameSize: screen.size, captions: captions)
        side = crop.captionIndex == 1 ? .right : .left
        let image = crop.imageFrame(in: screen.size)
        imageFrame = CGRect(
            x: screen.minX + image.minX, y: screen.maxY - image.maxY, width: image.width, height: image.height)

        // Vision can return boxes without a usable grid, just like older snapshots.
        if subjectAwareText, !subjects.isEmpty, !leftFrame.isEmpty,
            artwork.attention?.count != ArtworkAnalysis.gridSize * ArtworkAnalysis.gridSize
                || artwork.attention?.contains(where: { $0 != 0 }) != true
        {
            let (left, right) = coverage(by: regions)
            side = left >= 0.32 && right <= 0.18 && left - right >= 0.22 ? .right : .left
        }
    }

    package struct Region {
        package let frame: CGRect
        package let confidence: Float
    }

    /// The demo reports the original overlap metrics even when attention made the decision.
    package func coverage(by regions: [Region]) -> (left: CGFloat, right: CGFloat) {
        func overlap(_ frame: CGRect, _ region: CGRect) -> CGFloat {
            let intersection = frame.intersection(region)
            guard !intersection.isEmpty else { return 0 }
            return intersection.width * intersection.height / (frame.width * frame.height)
        }
        let left = regions.lazy.filter { $0.confidence >= 0.65 }.map { overlap(leftFrame, $0.frame) }.max() ?? 0
        let right = min(1, regions.reduce(0) { $0 + overlap(rightFrame, $1.frame) })
        return (left, right)
    }

    /// Project onto the opening frame for the box fallback and demo overlay.
    package var regions: [Region] {
        subjects.compactMap { subject in
            let box = subject.bounds.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            guard !box.isEmpty, (0...1).contains(subject.confidence) else { return nil }
            let frame = CGRect(
                x: imageFrame.minX + box.minX * imageFrame.width, y: imageFrame.maxY - box.maxY * imageFrame.height,
                width: box.width * imageFrame.width, height: box.height * imageFrame.height
            ).intersection(screen)
            return frame.isEmpty ? nil : Region(frame: frame, confidence: subject.confidence)
        }
    }
}
