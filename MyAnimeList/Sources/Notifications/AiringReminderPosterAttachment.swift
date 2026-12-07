//
//  AiringReminderPosterAttachment.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/4.
//

import Foundation
import ImageIO
import Kingfisher
import UniformTypeIdentifiers
import UserNotifications

enum AiringReminderPosterAttachment {
    private static let variants: [TMDbImageVariant] = [.posterThumbnail, .posterFull]

    static func isCached(posterPath: String) -> Bool {
        variants.contains { cachedFileURL(posterPath: posterPath, variant: $0) != nil }
    }

    static func make(posterPath: String) -> (attachment: UNNotificationAttachment, temporaryURL: URL)? {
        for variant in variants {
            if let sourceURL = cachedFileURL(posterPath: posterPath, variant: variant),
                let attachment = makeCopy(from: sourceURL)
            {
                return attachment
            }
        }
        return nil
    }

    private static func cachedFileURL(posterPath: String, variant: TMDbImageVariant) -> URL? {
        guard let image = TMDbImage(path: posterPath, variant: variant) else { return nil }
        return KingfisherManager.shared.cache.cacheFileURLIfOnDisk(
            forKey: image.url.cacheKey,
            processorIdentifier: image.processor.identifier
        )
    }

    private static func makeCopy(from sourceURL: URL) -> (UNNotificationAttachment, URL)? {
        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(
                source, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 540
                ] as CFDictionary
            )
        else { return nil }

        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("jpg")
        guard
            let destination = CGImageDestinationCreateWithURL(
                fileURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil
            )
        else { return nil }
        CGImageDestinationAddImage(
            destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary
        )
        guard CGImageDestinationFinalize(destination),
            let attachment = try? UNNotificationAttachment(identifier: "airing-poster", url: fileURL)
        else {
            try? FileManager.default.removeItem(at: fileURL)
            return nil
        }
        return (attachment, fileURL)
    }
}
