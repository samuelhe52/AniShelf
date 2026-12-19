//
//  WidgetSamples.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

import CoreGraphics
import Foundation

enum WidgetSampleArtwork: String, CaseIterable {
    case lighthouse = "sample-lighthouse"
    case train = "sample-train"
    case forest = "sample-forest"

    var title: String {
        switch self {
        case .lighthouse: String(localized: "The Glass Lighthouse")
        case .train: String(localized: "The Comet Railway")
        case .forest: String(localized: "A Forest of Lanterns")
        }
    }

    var image: CGImage? {
        switch self {
        case .lighthouse: Self.lighthouseImage
        case .train: Self.trainImage
        case .forest: Self.forestImage
        }
    }

    private static let lighthouseImage = draw(top: 0x18365b, bottom: 0xef9c82) { context in
        ellipse(context, CGRect(x: 114, y: 44, width: 96, height: 96), 0xffd099)
        polygon(context, [(0, 175), (68, 150), (125, 182), (240, 151), (240, 360), (0, 360)], 0x234967)
        polygon(context, [(0, 271), (82, 213), (143, 219), (179, 276), (240, 291), (240, 360), (0, 360)], 0x182e43)
        polygon(context, [(90, 236), (99, 134), (123, 134), (135, 236)], 0xffe2ba)
        polygon(context, [(96, 135), (110, 113), (127, 135)], 0x642f47)
        polygon(context, [(98, 147), (124, 147), (125, 162), (97, 162)], 0xb54e59)
        polygon(context, [(94, 183), (129, 183), (131, 199), (93, 199)], 0xb54e59)
        ellipse(context, CGRect(x: 107, y: 134, width: 9, height: 11), 0xf7b04e)
        for (x, y, width) in [(15, 193, 50), (145, 213, 68), (193, 247, 36), (17, 239, 28)] {
            context.setFillColor(color(0x81b5b2))
            context.fill(CGRect(x: x, y: y, width: width, height: 2))
        }
    }

    private static let trainImage = draw(top: 0x23245b, bottom: 0xbd5b66) { context in
        for (x, y) in [(29, 52), (58, 109), (130, 73), (173, 36), (218, 91), (193, 162), (86, 153), (217, 14)] {
            ellipse(context, CGRect(x: x, y: y, width: 4, height: 4), 0xffd7aa)
        }
        polygon(context, [(30, 138), (172, 80), (147, 106)], 0xf48765)
        ellipse(context, CGRect(x: 146, y: 79, width: 26, height: 26), 0xffd7aa)
        polygon(context, [(0, 267), (114, 174), (185, 210), (240, 171), (240, 360), (0, 360)], 0x363655)
        polygon(context, [(0, 324), (139, 253), (240, 251), (240, 360), (0, 360)], 0x222541)
        polygon(context, [(0, 314), (146, 248), (240, 248), (240, 254), (147, 257), (0, 331)], 0xa77384)
        polygon(context, [(54, 255), (154, 211), (196, 214), (213, 230), (211, 243), (57, 288)], 0xeba44f)
        polygon(context, [(55, 270), (203, 224), (212, 235), (212, 243), (57, 288)], 0xa63e53)
        for (x, y) in [(69, 253), (94, 244), (119, 234), (144, 224), (169, 218)] {
            polygon(context, [(x, y), (x + 12, y - 4), (x + 12, y + 5), (x, y + 9)], 0xffe3a7)
        }
    }

    private static let forestImage = draw(top: 0x143a44, bottom: 0x71a78e) { context in
        ellipse(context, CGRect(x: 73, y: 54, width: 99, height: 99), 0xb6d6a3)
        polygon(context, [(0, 179), (78, 159), (168, 186), (240, 159), (240, 360), (0, 360)], 0x285c55)
        for (x, y, scale) in [(16, 157, 1.5), (62, 203, 0.9), (185, 192, 1.1), (224, 140, 1.7)] {
            let breadth = Int(scale * 32)
            let height = Int(scale * 102)
            polygon(context, [(x, y), (x - breadth, y + height), (x + breadth, y + height)], 0x163e3d)
            polygon(
                context, [(x, y + 38), (x - breadth - 8, y + height + 29), (x + breadth + 8, y + height + 29)], 0x163e3d
            )
        }
        polygon(context, [(0, 290), (93, 252), (137, 263), (240, 297), (240, 360), (0, 360)], 0x173f42)
        for (x, y, size) in [(47, 237, 17), (88, 213, 10), (115, 274, 27), (153, 230, 13), (194, 249, 20)] {
            ellipse(context, CGRect(x: x - 5, y: y - 5, width: size + 10, height: size + 10), 0x769676)
            ellipse(context, CGRect(x: x, y: y, width: size, height: size), 0xfbd58a)
        }
    }

    private static func draw(top: UInt32, bottom: UInt32, scene: (CGContext) -> Void) -> CGImage? {
        let space = CGColorSpaceCreateDeviceRGB()
        guard
            let context = CGContext(
                data: nil, width: 240, height: 360, bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ),
            let gradient = CGGradient(
                colorsSpace: space, colors: [color(top), color(bottom)] as CFArray, locations: [0, 1]
            )
        else { return nil }

        // The illustrations use a top-left origin, unlike a Quartz bitmap context.
        let height = CGFloat(context.height)
        context.translateBy(x: 0, y: height)
        context.scaleBy(x: 1, y: -1)
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: height), options: [])
        scene(context)
        return context.makeImage()
    }

    private static func color(_ hex: UInt32) -> CGColor {
        CGColor(
            red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1
        )
    }

    private static func polygon(_ context: CGContext, _ points: [(Int, Int)], _ hex: UInt32) {
        context.setFillColor(color(hex))
        context.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
        context.closePath()
        context.fillPath()
    }

    private static func ellipse(_ context: CGContext, _ rect: CGRect, _ hex: UInt32) {
        context.setFillColor(color(hex))
        context.fillEllipse(in: rect)
    }
}
