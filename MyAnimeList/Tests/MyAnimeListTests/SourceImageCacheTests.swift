//
//  SourceImageCacheTests.swift
//  AniShelf
//
//  Created by Claude Code on behalf of Samuel He on 2026/12/6.
//

import CoreGraphics
import Foundation
import ImageIO
import Kingfisher
import Testing
import UniformTypeIdentifiers

@testable import MyAnimeList

struct SourceImageCacheTests {
    @Test func testFullSizeSourceKeepsDownloadedBytes() async throws {
        let (cache, downloader) = Self.makeCacheAndDownloader()
        defer { cache.clearDiskCache() }
        let url = try #require(URL(string: "https://source-image.invalid/full.jpg"))

        _ = try await KingfisherManager.shared.retrieveImage(
            with: SourceImageCache.resource(for: url),
            options: SourceImageCache.options() + [.downloader(downloader), .targetCache(cache), .waitForCache]
        )

        let stored = try Data(
            contentsOf: URL(fileURLWithPath: cache.cachePath(forKey: SourceImageCache.cacheKey(for: url))))
        #expect(stored == TestImageData.jpeg)
        #expect(!cache.isCached(forKey: url.cacheKey))
    }

    @Test func testDownsampledSourceKeepsResizedJPEGOnDisk() async throws {
        let (cache, downloader) = Self.makeCacheAndDownloader()
        defer { cache.clearDiskCache() }
        let url = try #require(URL(string: "https://source-image.invalid/sized.jpg"))
        let processor = DownsamplingImageProcessor(size: CGSize(width: 10, height: 10))
        let key = SourceImageCache.cacheKey(for: url)

        _ = try await KingfisherManager.shared.retrieveImage(
            with: SourceImageCache.resource(for: url),
            options: SourceImageCache.options(processor: processor)
                + [.downloader(downloader), .targetCache(cache), .waitForCache]
        )
        cache.clearMemoryCache()

        #expect(cache.imageCachedType(forKey: key, processorIdentifier: processor.identifier) == .disk)
        #expect(try Self.isJPEG(cache, key: key, processor: processor))
        #expect(!cache.isCached(forKey: key))
        #expect(!cache.isCached(forKey: url.cacheKey))
    }

    /// Kingfisher derives a resized image from a cached full-size source without original data,
    /// which `DefaultCacheSerializer` writes as PNG.
    @Test func testDownsampledSourceFromFullSizeSourceStaysJPEG() async throws {
        let (cache, downloader) = Self.makeCacheAndDownloader()
        defer { cache.clearDiskCache() }
        let url = try #require(URL(string: "https://source-image.invalid/derived.jpg"))
        let processor = DownsamplingImageProcessor(size: CGSize(width: 10, height: 10))

        _ = try await KingfisherManager.shared.retrieveImage(
            with: SourceImageCache.resource(for: url),
            options: SourceImageCache.options() + [.downloader(downloader), .targetCache(cache), .waitForCache]
        )
        cache.clearMemoryCache()
        // No stub: `source-image.invalid` doesn't resolve, so only the cached source can serve it.
        let offlineDownloader = ImageDownloader(name: "source-image-tests-offline")
        offlineDownloader.sessionConfiguration = .ephemeral
        _ = try await KingfisherManager.shared.retrieveImage(
            with: SourceImageCache.resource(for: url),
            options: SourceImageCache.options(processor: processor)
                + [.downloader(offlineDownloader), .targetCache(cache), .waitForCache]
        )

        #expect(try Self.isJPEG(cache, key: SourceImageCache.cacheKey(for: url), processor: processor))
    }

    private static func isJPEG(_ cache: ImageCache, key: String, processor: any ImageProcessor) throws -> Bool {
        let path = cache.cachePath(forKey: key, processorIdentifier: processor.identifier)
        return try Data(contentsOf: URL(fileURLWithPath: path)).prefix(2) == Data([0xFF, 0xD8])
    }

    private static func makeCacheAndDownloader() -> (ImageCache, ImageDownloader) {
        let cache = ImageCache(name: "source-image-tests-\(UUID().uuidString)")
        let downloader = ImageDownloader(name: "source-image-tests")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SourceImageStubProtocol.self]
        downloader.sessionConfiguration = configuration
        return (cache, downloader)
    }
}

/// A small opaque JPEG for image cache tests.
enum TestImageData {
    static let jpeg: Data = {
        let context = CGContext(
            data: nil, width: 40, height: 60, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        context.setFillColor(red: 0.8, green: 0.2, blue: 0.4, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 60))
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        CGImageDestinationFinalize(destination)
        return data as Data
    }()
}

/// Serves `TestImageData.jpeg` for every request to `source-image.invalid`.
fileprivate final class SourceImageStubProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "source-image.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let response = HTTPURLResponse(
            url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "image/jpeg"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: TestImageData.jpeg)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
