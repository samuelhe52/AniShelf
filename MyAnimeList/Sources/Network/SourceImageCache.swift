//
//  SourceImageCache.swift
//  AniShelf
//
//  Created by Claude Code on behalf of Samuel He on 2026/12/6.
//

import Foundation
import Kingfisher

/// Full-quality source images: sharing exports and the poster picker's full-size pages.
///
/// They live in `ImageCache.default` with the display images, so Settings' size and Clear Cache
/// cover them, but under a prefixed cache key. A display variant is therefore never derived from
/// a source, and a source never holds bytes re-encoded by the display serializer. On disk a
/// source is the downloaded file, unchanged, kept for a day.
enum SourceImageCache {
    static func cacheKey(for url: URL) -> String {
        "source:" + url.cacheKey
    }

    static func resource(for url: URL) -> KF.ImageResource {
        KF.ImageResource(downloadURL: url, cacheKey: cacheKey(for: url))
    }

    /// Options for loading a source, either full size or downsampled by `processor`.
    ///
    /// Full size writes the downloaded bytes as they are. A downsampled load writes its resized
    /// bitmap at full JPEG quality, so a repeat export works offline. It doesn't also write the
    /// downloaded bytes: `.cacheOriginalImage` would add a second, larger file per export.
    static func options(processor: (any ImageProcessor)? = nil) -> KingfisherOptionsInfo {
        var options: KingfisherOptionsInfo = [.diskCacheExpiration(.shortTerm)]
        if let processor {
            options += [.processor(processor), .cacheSerializer(ResizedSourceSerializer())]
        } else {
            options += [.cacheSerializer(originalDataSerializer)]
        }
        return options
    }

    private static let originalDataSerializer: DefaultCacheSerializer = {
        var serializer = DefaultCacheSerializer()
        serializer.preferCacheOriginalData = true
        return serializer
    }()
}

/// Writes a resized source at full quality, as JPEG unless the download was another format.
///
/// When Kingfisher derives a resized image from a full-size source already on disk, it passes no
/// original data, and `DefaultCacheSerializer` would then write PNG. Sources are posters, which
/// are opaque JPEGs.
fileprivate struct ResizedSourceSerializer: CacheSerializer {
    func data(with image: KFCrossPlatformImage, original: Data?) -> Data? {
        image.kf.data(format: original?.kf.imageFormat ?? .JPEG, compressionQuality: 1)
    }

    func image(with data: Data, options: KingfisherParsedOptionsInfo) -> KFCrossPlatformImage? {
        DefaultCacheSerializer.default.image(with: data, options: options)
    }
}
