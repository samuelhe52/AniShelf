//
//  KFImageView.swift
//  MyAnimeList
//
//  Created by Samuel He on 2025/5/11.
//

import Kingfisher
import SwiftUI
import os

fileprivate let logger = Logger(subsystem: .bundleIdentifier, category: "PosterView")

struct KFImageView: View {
    private enum LoadState {
        case loading
        case loaded(PlatformImage)
        case fallback
    }

    let url: URL?
    let diskCacheExpiration: StorageExpiration
    private let processor: (any ImageProcessor)?
    let cacheOriginalImage: Bool
    /// Loads through `SourceImageCache` instead of the display cache.
    private let isSource: Bool
    private var cachedPreview: TMDbImage?
    let animation: Animation?
    @Binding var imageLoaded: Bool
    @State private var loadState: LoadState = .loading

    /// Disk entries this launch has already given a long-term expiry, by cache key and processor.
    private static var renewedDiskEntries = Set<String>()

    private var requestID: String {
        "\(url?.absoluteString ?? "nil")|\(processor?.identifier ?? "nil")|\(cacheOriginalImage)|\(isSource)"
    }

    /// Shows a library image at its catalog variant, so it shares cache entries with prefetch.
    init(
        image: TMDbImage?,
        cacheOriginalImage: Bool = false,
        animation: Animation? = .default,
        diskCacheExpiration: StorageExpiration,
        imageLoaded: Binding<Bool> = .constant(false)
    ) {
        self.init(
            url: image?.url,
            processor: image?.processor,
            cacheOriginalImage: cacheOriginalImage,
            isSource: false,
            animation: animation,
            diskCacheExpiration: diskCacheExpiration,
            imageLoaded: imageLoaded
        )
        cachedPreview = image?.cachedPreviewCandidate
    }

    /// Shows a full-size original from `SourceImageCache`, the entry sharing exports read.
    init(
        sourceURL: URL?,
        animation: Animation? = .default,
        imageLoaded: Binding<Bool> = .constant(false)
    ) {
        self.init(
            url: sourceURL,
            processor: nil,
            cacheOriginalImage: false,
            isSource: true,
            animation: animation,
            diskCacheExpiration: .shortTerm,
            imageLoaded: imageLoaded
        )
    }

    /// Shows an image outside the variant catalog, such as a poster picker grid cell.
    ///
    /// These are not prefetched or removed with library entries. The decoded bitmap's longest edge
    /// is capped at `maxPixelDimension`; `nil` decodes at full size.
    init(
        url: URL?,
        maxPixelDimension: CGFloat? = nil,
        cacheOriginalImage: Bool = false,
        animation: Animation? = .default,
        diskCacheExpiration: StorageExpiration,
        imageLoaded: Binding<Bool> = .constant(false)
    ) {
        self.init(
            url: url,
            processor: url.flatMap { url in
                maxPixelDimension.map {
                    LibraryImageProcessorFactory.processor(for: url, maxPixelDimension: $0)
                } ?? LibraryImageProcessorFactory.unsizedProcessor(for: url)
            },
            cacheOriginalImage: cacheOriginalImage,
            isSource: false,
            animation: animation,
            diskCacheExpiration: diskCacheExpiration,
            imageLoaded: imageLoaded
        )
    }

    private init(
        url: URL?,
        processor: (any ImageProcessor)?,
        cacheOriginalImage: Bool,
        isSource: Bool,
        animation: Animation?,
        diskCacheExpiration: StorageExpiration,
        imageLoaded: Binding<Bool>
    ) {
        self.url = url
        self.processor = processor
        self.animation = animation
        self.diskCacheExpiration = diskCacheExpiration
        self.cacheOriginalImage = cacheOriginalImage
        self.isSource = isSource
        self._imageLoaded = imageLoaded
        // Lazy grids and lists recreate their cells, for example when a window resize changes the
        // column count. Starting from the memory cache keeps those cells from flashing a spinner.
        if let cachedImage = Self.memoryCachedImage(url: url, processor: processor, isSource: isSource) {
            self._loadState = State(initialValue: .loaded(cachedImage))
        }
    }

    private static func memoryCachedImage(
        url: URL?,
        processor: (any ImageProcessor)?,
        isSource: Bool
    ) -> PlatformImage? {
        guard let url else { return nil }
        var options = KingfisherParsedOptionsInfo(nil)
        if let processor {
            options.processor = processor
        }
        return KingfisherManager.shared.cache.retrieveImageInMemoryCache(
            forKey: isSource ? SourceImageCache.cacheKey(for: url) : url.cacheKey,
            options: options
        )
    }

    /// Cache options for an image from the display cache.
    ///
    /// A long-term view also renews the expiry of what it reads to its own. Search results write
    /// library thumbnails for a day, and Kingfisher's default renewal keeps the expiry an entry was
    /// written with. Shorter-lived views keep that default, so they never shorten a library image.
    static func displayOptions(
        processor: (any ImageProcessor)?,
        cacheOriginalImage: Bool,
        diskCacheExpiration: StorageExpiration
    ) -> KingfisherOptionsInfo {
        var options: KingfisherOptionsInfo = [.diskCacheExpiration(diskCacheExpiration)]
        if diskCacheExpiration.isLongTerm {
            options.append(.diskCacheAccessExtendingExpiration(.expirationTime(diskCacheExpiration)))
        }
        if cacheOriginalImage {
            options.append(.cacheOriginalImage)
        }
        if let processor {
            options.append(.processor(processor))
        }
        return options
    }

    /// Renews the disk entry of an image a long-term view found in memory, once per launch.
    ///
    /// Another view may have put it there, such as a search row that wrote the library thumbnail
    /// for a day. Kingfisher renews only entries it reads from disk.
    static func renewDiskEntryAfterMemoryHit(
        url: URL,
        processor: any ImageProcessor,
        expiration: StorageExpiration,
        in cache: ImageCache = KingfisherManager.shared.cache
    ) async {
        guard renewedDiskEntries.insert(diskEntryID(url: url, processor: processor)).inserted else { return }
        await LibraryImageCacheService.promoteCachedImage(
            forKey: url.cacheKey, processor: processor, in: cache, expiration: expiration)
    }

    private static func diskEntryID(url: URL, processor: (any ImageProcessor)?) -> String {
        "\(url.cacheKey)|\((processor ?? DefaultImageProcessor.default).identifier)"
    }

    var body: some View {
        Group {
            switch loadState {
            case .loaded(let displayImage):
                Image(platformImage: displayImage)
                    .resizable()
            case .fallback:
                fallbackImage
            case .loading:
                ProgressView()
                    #if os(macOS)
                        .controlSize(.small)
                    #endif
                    .frame(minWidth: 100, minHeight: 100)
            }
        }
        .task(id: requestID) { await loadImage(requestID: requestID) }
    }

    private var fallbackImage: some View {
        ZStack {
            Rectangle()
                .fill(Color.platformSecondarySystemFill)

            Image(systemName: "photo.badge.exclamationmark")
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.secondary)
                .font(.system(size: processor == nil ? 28 : 48, weight: .regular))
        }
    }

    @MainActor
    private func loadImage(requestID: String) async {
        guard let url else {
            loadState = .fallback
            imageLoaded = false
            return
        }

        if let cachedImage = Self.memoryCachedImage(url: url, processor: processor, isSource: isSource) {
            loadState = .loaded(cachedImage)
            imageLoaded = true
            if !isSource, diskCacheExpiration.isLongTerm {
                let processor = processor ?? DefaultImageProcessor.default
                Task(priority: .utility) { [diskCacheExpiration] in
                    await Self.renewDiskEntryAfterMemoryHit(
                        url: url, processor: processor, expiration: diskCacheExpiration)
                }
            }
            return
        }

        loadState = .loading
        imageLoaded = false

        // Keep disk existence probes on Kingfisher's I/O queue after a memory miss.
        var kfRetrieveOptions: KingfisherOptionsInfo = [.asyncCacheTypeCheck]
        let resource: any Resource

        if isSource {
            resource = SourceImageCache.resource(for: url)
            kfRetrieveOptions += SourceImageCache.options()
        } else {
            resource = url
            kfRetrieveOptions += Self.displayOptions(
                processor: processor,
                cacheOriginalImage: cacheOriginalImage,
                diskCacheExpiration: diskCacheExpiration
            )
        }

        // Existing libraries may have only the old w1280 backdrop. Keep it visible on
        // a detail cache miss, including when the upgrade cannot finish offline.
        let manager = KingfisherManager.shared
        var showingPreview = false
        if let cachedPreview, let processor,
            await manager.cache.imageCachedTypeAsync(
                forKey: url.cacheKey, processorIdentifier: processor.identifier
            ) == .none,
            let preview = try? await manager.retrieveImage(
                with: cachedPreview.url,
                options: [.processor(cachedPreview.processor), .onlyFromCache, .asyncCacheTypeCheck]
            )
        {
            guard !Task.isCancelled else { return }
            loadState = .loaded(preview.image)
            imageLoaded = true
            showingPreview = true
        }
        guard !Task.isCancelled else { return }

        do {
            let result = try await manager.retrieveImage(with: resource, options: kfRetrieveOptions)
            if !isSource, diskCacheExpiration.isLongTerm {
                // A disk read renewed the entry and a download wrote it with this expiry.
                Self.renewedDiskEntries.insert(Self.diskEntryID(url: url, processor: processor))
            }
            guard !Task.isCancelled, requestID == self.requestID else { return }
            // Only animate if the image was fetched from network (not cached)
            let shouldAnimate = result.cacheType == .none
            withAnimation(shouldAnimate ? animation : nil) {
                loadState = .loaded(result.image)
                imageLoaded = true
            }
        } catch {
            guard !Task.isCancelled, requestID == self.requestID else { return }
            if showingPreview { return }
            logger.warning("Error loading image: \(error)")
            withAnimation(animation) {
                loadState = .fallback
                imageLoaded = false
            }
        }
    }
}
