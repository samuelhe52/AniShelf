//
//  WidgetPublisher.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

#if os(iOS)
    import CryptoKit
    import ImageIO
    import Kingfisher
    import OSLog
    import UniformTypeIdentifiers
    import WidgetKit

    extension WidgetPosterSize {
        private static let hexBytes = (0...255).map { String(format: "%02x", $0) }

        func filename(for url: URL) -> String {
            let variant = self == .thumbnail ? "" : "\nfocus-v3"
            let key = Data("\(url.absoluteString)\n\(rawValue)\(variant)".utf8)
            let hash = SHA256.hash(data: key).map { Self.hexBytes[Int($0)] }.joined()
            return "\(hash).jpg"
        }

        func encode(
            _ image: CGImage, detectFocus: (CGImage) -> WidgetArtworkFocus? = WidgetArtworkFocus.detect
        ) -> Data? {
            let scale = min(1, CGFloat(rawValue) / CGFloat(max(image.width, image.height)))
            var properties: [CFString: Any] = [:]
            for factor in [1.0, 0.8, 0.65] {
                guard let thumbnail = Self.resized(image, scale: scale * factor) else { return nil }

                // Analyze only the first bitmap, not every attempt to meet the JPEG budget.
                if factor == 1, self != .thumbnail {
                    let longest = max(thumbnail.width, thumbnail.height)
                    let limit = WidgetPosterSize.poster.rawValue
                    let sample =
                        longest <= limit ? thumbnail : Self.resized(thumbnail, scale: CGFloat(limit) / CGFloat(longest))
                    if let sample, let comment = detectFocus(sample)?.exifComment {
                        properties[kCGImagePropertyExifDictionary] = [kCGImagePropertyExifUserComment: comment]
                    }
                }

                for quality in [0.7, 0.55, 0.4] {
                    let data = NSMutableData()
                    guard
                        let destination = CGImageDestinationCreateWithData(
                            data, UTType.jpeg.identifier as CFString, 1, nil)
                    else { return nil }
                    properties[kCGImageDestinationLossyCompressionQuality] = quality
                    CGImageDestinationAddImage(destination, thumbnail, properties as CFDictionary)
                    if CGImageDestinationFinalize(destination), data.length <= byteLimit {
                        return data as Data
                    }
                }
            }
            return nil
        }

        private static func resized(_ image: CGImage, scale: CGFloat) -> CGImage? {
            let width = max(1, Int(CGFloat(image.width) * scale))
            let height = max(1, Int(CGFloat(image.height) * scale))
            guard
                let context = CGContext(
                    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
                )
            else { return nil }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return context.makeImage()
        }
    }

    struct WidgetInstallations {
        let kinds: Set<WidgetSnapshotKind>
        let shelfFilters: Set<ShelfWidgetFilter>

        var scheduleKinds: Set<WidgetSnapshotKind> { kinds.intersection([.upNext, .weekAhead]) }

        init(kinds: Set<WidgetSnapshotKind>, shelfFilters: Set<ShelfWidgetFilter> = []) {
            self.kinds = kinds
            self.shelfFilters = shelfFilters
        }

        init(_ widgets: [WidgetInfo]) {
            kinds = Set(widgets.compactMap { WidgetSnapshotKind(rawValue: $0.kind) })
            shelfFilters = Set(
                widgets.compactMap { widget -> ShelfWidgetFilter? in
                    switch WidgetSnapshotKind(rawValue: widget.kind) {
                    case .fromYourShelf:
                        widget.widgetConfigurationIntent(of: FromYourShelfConfiguration.self)?.filter ?? .all
                    case .threePicks:
                        widget.widgetConfigurationIntent(of: ThreePicksConfiguration.self)?.filter ?? .all
                    default: nil
                    }
                })
        }
    }

    actor WidgetPublisher {
        static let shared = WidgetPublisher()

        typealias ArtworkPreparation = @Sendable (Set<TMDbImage>, [String: WidgetPosterSize]) async -> [String: Data]

        struct LibraryRevision: Equatable, Sendable {
            let store: ObjectIdentifier
            let number: Int
        }

        struct LibraryPublication: Sendable {
            let revision: LibraryRevision
            let shelf: ShelfWidgetProjection?
            let preparesArtwork: Bool
            let onlyIfUnpublished: Bool
        }

        private let logger = Logger(subsystem: .bundleIdentifier, category: "WidgetSnapshot")
        private let prepareArtwork: ArtworkPreparation
        private let reload: @Sendable (WidgetSnapshotKind) -> Void
        private var installedKinds: Set<WidgetSnapshotKind>?
        private var readers = Set<WidgetSnapshotKind>()
        private var changedBeforeDiscovery = Set<WidgetSnapshotKind>()
        private var installedShelfFilters = Set<ShelfWidgetFilter>()
        private var latestPublications: [WidgetSnapshotKind: UUID] = [:]
        private var writtenRevisions: [WidgetSnapshotKind: LibraryRevision] = [:]

        init(
            prepareArtwork: @escaping ArtworkPreparation = WidgetPublisher.prepareImages,
            reload: @escaping @Sendable (WidgetSnapshotKind) -> Void = {
                WidgetCenter.shared.reloadTimelines(ofKind: $0.rawValue)
            }
        ) {
            self.prepareArtwork = prepareArtwork
            self.reload = reload
        }

        func updateInstallations(_ installations: WidgetInstallations, files: WidgetSnapshotFiles? = .shared) {
            guard !Task.isCancelled else { return }
            let kinds = Set(installations.kinds.map(\.snapshotKind))
            let changed = (installedKinds ?? []).symmetricDifference(kinds)
            for kind in changed {
                writtenRevisions[kind] = nil
                latestPublications[kind] = nil
            }
            if installedShelfFilters != installations.shelfFilters {
                writtenRevisions[.fromYourShelf] = nil
                latestPublications[.fromYourShelf] = nil
            }
            if readers.intersection([.upNext, .weekAhead]) != installations.scheduleKinds {
                latestPublications[.upNext] = nil
            }
            let addedReaders = installations.kinds.subtracting(readers)
            readers = installations.kinds
            installedShelfFilters = installations.shelfFilters
            let firstDiscovery = installedKinds == nil
            installedKinds = kinds
            guard let files else { return }
            // A sibling may already have received the write. The next write can be identical.
            // On cold launch, only catch up writes that raced the initial discovery.
            for reader in addedReaders {
                if firstDiscovery && !changedBeforeDiscovery.contains(reader.snapshotKind) { continue }
                if FileManager.default.fileExists(atPath: files.snapshot(reader).path) { reload(reader) }
            }
            changedBeforeDiscovery.removeAll()
            guard firstDiscovery || !changed.isEmpty else { return }
            do {
                try WidgetSnapshotWriter(files: files).removeArtwork(except: kinds)
            } catch {
                logger.error("Could not retire unused widget artwork: \(error, privacy: .public)")
            }
        }

        private func reloadReaders(of kind: WidgetSnapshotKind) {
            if installedKinds == nil { changedBeforeDiscovery.insert(kind) }
            for reader in readers where reader.snapshotKind == kind { reload(reader) }
        }

        func hasUnpublishedLibraryRevision(_ revision: LibraryRevision, files: WidgetSnapshotFiles? = nil) -> Bool {
            let kinds: [WidgetSnapshotKind] = [.continueWatching, .fromYourShelf]
            if let files {
                for kind in kinds where !FileManager.default.fileExists(atPath: files.snapshot(kind).path) {
                    writtenRevisions[kind] = nil
                }
            }
            return kinds.contains { canPublish(revision, for: $0, onlyIfUnpublished: true) }
        }

        private func canPublish(_ revision: LibraryRevision, for kind: WidgetSnapshotKind, onlyIfUnpublished: Bool)
            -> Bool
        {
            guard let written = writtenRevisions[kind], written.store == revision.store else { return true }
            return onlyIfUnpublished ? revision.number > written.number : revision.number >= written.number
        }

        func publish(
            _ snapshots: WidgetSnapshots, sources: Set<TMDbImage>, files: WidgetSnapshotFiles,
            library: LibraryPublication? = nil
        ) async {
            guard !Task.isCancelled else { return }
            // Metadata can precede installation. Only confirmed readers can request new artwork.
            var requested = snapshots.kinds
            if library?.shelf != nil { requested.insert(.fromYourShelf) }
            let writableKinds = requested.filter { kind in
                guard let library else { return true }
                return canPublish(library.revision, for: kind, onlyIfUnpublished: library.onlyIfUnpublished)
            }

            var updates = snapshots.keepingKinds(writableKinds)
            let active = installedKinds ?? []
            var artwork: Set<TMDbImage> = writableKinds.isDisjoint(with: active) ? [] : sources
            if let library, let shelf = library.shelf, writableKinds.contains(.fromYourShelf) {
                let start =
                    FromYourShelfSnapshot.read(from: files)?.rotationStart
                    ?? Date(timeIntervalSince1970: floor(Date.now.timeIntervalSince1970 / 300) * 300)
                let (snapshot, sources) = shelf.snapshot(
                    filters: installedShelfFilters, rotationStart: start,
                    preparesArtwork: library.preparesArtwork && active.contains(.fromYourShelf)
                )
                updates.shelf = snapshot
                artwork.formUnion(sources)
            }
            guard !updates.kinds.isEmpty else { return }
            let publication = UUID()
            for kind in updates.kinds { latestPublications[kind] = publication }
            do {
                let writer = WidgetSnapshotWriter(files: files)
                // Publish edits immediately, including on data-only syncs. Reuse any exported
                // artwork before asking Kingfisher for the missing variants.
                try writer.write(writer.plan(updates), onChange: reloadReaders)
                if let library {
                    for kind in updates.kinds { writtenRevisions[kind] = library.revision }
                }
                guard !artwork.isEmpty else { return }
                var candidates: [String: TMDbImage] = [:]
                for source in artwork {
                    let sizes: [WidgetPosterSize] = source.variant == .backdrop ? [.backdrop] : [.thumbnail, .poster]
                    for size in sizes { candidates[size.filename(for: source.url)] = source }
                }

                // Bound both decoded work and encoded bytes in flight. Each completed batch
                // survives cancellation; a failed backdrop makes its poster eligible next.
                var pendingReloads = Set<WidgetSnapshotKind>()
                defer { pendingReloads.forEach(reloadReaders) }
                var firstBatch = true
                while !candidates.isEmpty && !Task.isCancelled {
                    let plan = try writer.plan(updates, availableArtwork: Set(candidates.keys))
                    if plan.artworkToPrepare.isEmpty { break }
                    var sources = Set<TMDbImage>()
                    var requests: [String: WidgetPosterSize] = [:]
                    for (name, size) in plan.artworkToPrepare {
                        guard let source = candidates.removeValue(forKey: name) else { continue }
                        sources.insert(source)
                        requests[name] = size
                        if requests.count == 64 { break }
                    }
                    let images = await prepareArtwork(sources, requests)
                    guard !Task.isCancelled else { return }
                    let currentKinds = updates.kinds.filter { latestPublications[$0] == publication }
                    guard !currentKinds.isEmpty else { return }
                    updates = updates.keepingKinds(currentKinds)
                    guard !images.isEmpty else { continue }
                    // Recheck admission after the await; another kind may have published.
                    let ready = try writer.plan(updates, availableArtwork: Set(images.keys))
                    try writer.write(ready, images: images) { pendingReloads.insert($0) }
                    if firstBatch {
                        pendingReloads.forEach(reloadReaders)
                        pendingReloads.removeAll()
                        firstBatch = false
                    }
                }
            } catch {
                logger.error("Could not publish widget snapshots: \(error, privacy: .public)")
            }
        }

        // Vision waits synchronously for work it dispatches. Concurrent schedule and shelf
        // exports can otherwise block every cooperative worker before Vision gets a turn.
        private static let encodingQueue = DispatchQueue(label: "WidgetPublisher.encode", qos: .utility)

        private static func encode(_ image: CGImage, for url: URL, sizes: [WidgetPosterSize]) async -> [String: Data] {
            await withCheckedContinuation { continuation in
                encodingQueue.async {
                    var images: [String: Data] = [:]
                    for size in sizes { images[size.filename(for: url)] = size.encode(image) }
                    continuation.resume(returning: images)
                }
            }
        }

        static func imageOptions(for source: TMDbImage) -> KingfisherOptionsInfo {
            // Reuse the app's cache without filling it with decoded images from an entire shelf.
            [.processor(source.processor), .scaleFactor(1), .memoryCacheExpiration(.expired)]
        }

        private static func prepareImages(
            _ sources: Set<TMDbImage>, _ needed: [String: WidgetPosterSize]
        ) async -> [String: Data] {
            await withTaskGroup(of: [String: Data].self) { group in
                var requests = sources.lazy.compactMap { source -> (TMDbImage, [WidgetPosterSize])? in
                    let sizes = WidgetPosterSize.allCases.filter { needed[$0.filename(for: source.url)] == $0 }
                    return sizes.isEmpty ? nil : (source, sizes)
                }.makeIterator()
                func addNext() {
                    guard !Task.isCancelled, let (source, sizes) = requests.next() else { return }
                    group.addTask {
                        do {
                            let result = try await KingfisherManager.shared.retrieveImage(
                                with: source.url, options: imageOptions(for: source)
                            )
                            guard !Task.isCancelled, let image = result.image.cgImage else { return .init() }
                            return await encode(image, for: source.url, sizes: sizes)
                        } catch {
                            return .init()
                        }
                    }
                }
                for _ in 0..<4 { addNext() }
                var prepared: [String: Data] = [:]
                for await result in group {
                    prepared.merge(result) { first, _ in first }
                    addNext()
                }
                return prepared
            }
        }
    }
#endif
