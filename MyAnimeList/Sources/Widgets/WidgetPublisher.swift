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
        func filename(for url: URL) -> String {
            let key = Data("\(url.absoluteString)\n\(rawValue)".utf8)
            let hash = SHA256.hash(data: key).map { String(format: "%02x", $0) }.joined()
            return "\(hash).jpg"
        }

        func encode(_ image: CGImage) -> Data? {
            let scale = min(1, CGFloat(rawValue) / CGFloat(max(image.width, image.height)))
            for factor in [1.0, 0.8, 0.65] {
                let width = max(1, Int(CGFloat(image.width) * scale * factor))
                let height = max(1, Int(CGFloat(image.height) * scale * factor))
                guard
                    let context = CGContext(
                        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
                    )
                else { return nil }
                context.interpolationQuality = .high
                context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
                guard let thumbnail = context.makeImage() else { return nil }

                for quality in [0.7, 0.55, 0.4] {
                    let data = NSMutableData()
                    guard
                        let destination = CGImageDestinationCreateWithData(
                            data, UTType.jpeg.identifier as CFString, 1, nil)
                    else { return nil }
                    CGImageDestinationAddImage(
                        destination, thumbnail, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
                    )
                    if CGImageDestinationFinalize(destination), data.length <= byteLimit {
                        return data as Data
                    }
                }
            }
            return nil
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
                widgets.lazy.filter { $0.kind == WidgetSnapshotKind.fromYourShelf.rawValue }.map {
                    $0.widgetConfigurationIntent(of: FromYourShelfConfiguration.self)?.filter ?? .all
                })
        }
    }

    actor WidgetPublisher {
        static let shared = WidgetPublisher()
        private static let shelfArtworkRetryWindow: TimeInterval = 6 * 3_600

        struct PreparedArtwork: Sendable {
            var images: [String: Data] = [:]
            var permanentlyUnavailable: Set<String> = []
        }

        typealias ArtworkPreparation = @Sendable (Set<TMDbImage>, [String: WidgetPosterSize]) async -> PreparedArtwork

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
        private let now: @Sendable () -> Date
        private var installedKinds = Set<WidgetSnapshotKind>()
        private var scheduleKinds = Set<WidgetSnapshotKind>()
        private var installedShelfFilters = Set<ShelfWidgetFilter>()
        private var latestPublications: [WidgetSnapshotKind: UUID] = [:]
        private var writtenRevisions: [WidgetSnapshotKind: LibraryRevision] = [:]

        init(
            prepareArtwork: @escaping ArtworkPreparation = WidgetPublisher.prepareImages,
            reload: @escaping @Sendable (WidgetSnapshotKind) -> Void = {
                WidgetCenter.shared.reloadTimelines(ofKind: $0.rawValue)
            },
            now: @escaping @Sendable () -> Date = { .now }
        ) {
            self.prepareArtwork = prepareArtwork
            self.reload = reload
            self.now = now
        }

        func updateInstallations(_ installations: WidgetInstallations, files: WidgetSnapshotFiles? = .shared) {
            guard !Task.isCancelled else { return }
            if installedShelfFilters != installations.shelfFilters {
                writtenRevisions[.fromYourShelf] = nil
                latestPublications[.fromYourShelf] = nil
            }
            // Both schedule configurations read UpNext.json. Track the actual recipients separately.
            let schedule = installations.scheduleKinds
            if scheduleKinds != schedule { latestPublications[.upNext] = nil }
            scheduleKinds = schedule
            installedKinds = Set(installations.kinds.lazy.map(\.snapshotKind))
            installedShelfFilters = installations.shelfFilters
            latestPublications = latestPublications.filter { installedKinds.contains($0.key) }
            writtenRevisions = writtenRevisions.filter { installedKinds.contains($0.key) }
            guard let files else { return }
            do {
                try WidgetSnapshotWriter(files: files).removeSnapshots(except: installedKinds)
            } catch {
                logger.error("Could not remove uninstalled widget data: \(error, privacy: .public)")
            }
        }

        private func reloadReaders(of kind: WidgetSnapshotKind) {
            if kind == .upNext {
                scheduleKinds.forEach(reload)
            } else {
                reload(kind)
            }
        }

        func hasUnpublishedLibraryRevision(_ revision: LibraryRevision) -> Bool {
            installedKinds.contains { kind in
                kind != .upNext && canPublish(revision, for: kind, onlyIfUnpublished: true)
            }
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
            let writableKinds = installedKinds.filter { kind in
                guard let library else { return true }
                return canPublish(library.revision, for: kind, onlyIfUnpublished: library.onlyIfUnpublished)
            }

            var updates = snapshots.keepingKinds(writableKinds)
            var artwork = sources
            var heldShelf: FromYourShelfSnapshot?
            var rollovers = Set<ShelfWidgetFilter>()
            if let library, let shelf = library.shelf, writableKinds.contains(.fromYourShelf) {
                let previous = FromYourShelfSnapshot.read(from: files)
                let filters = installedShelfFilters.union([.all])
                let now = now()
                let (snapshot, sources) = shelf.snapshot(
                    filters: filters, previous: previous, now: now, preparesArtwork: library.preparesArtwork
                )
                updates.shelf = snapshot
                artwork.formUnion(sources)
                if let previous {
                    rollovers = snapshot.rollingFilters(from: previous)
                    if !rollovers.isEmpty {
                        // Publish current metadata without advancing the cursor or dropping the page's artwork.
                        heldShelf =
                            shelf.snapshot(filters: filters, previous: previous, now: now, preparesArtwork: false).0
                    }
                }
            }
            guard !updates.kinds.isEmpty else { return }
            let publication = UUID()
            for kind in updates.kinds { latestPublications[kind] = publication }
            do {
                let writer = WidgetSnapshotWriter(files: files)
                var residentUpdates = updates
                if let heldShelf {
                    residentUpdates.shelf = updates.shelf?.keepingPools(from: heldShelf, for: rollovers)
                }
                let residentPlan = try writer.plan(residentUpdates, installedShelfFilters: installedShelfFilters)
                try writer.write(residentPlan) { kind in
                    if let library, residentUpdates.kinds.contains(kind) { writtenRevisions[kind] = library.revision }
                    reloadReaders(of: kind)
                }
                if let library {
                    for kind in residentUpdates.kinds { writtenRevisions[kind] = library.revision }
                }
                guard !artwork.isEmpty || !rollovers.isEmpty else { return }
                let candidates = Set(
                    artwork.flatMap { source in
                        WidgetPosterSize.allCases.map { $0.filename(for: source.url) }
                    })
                let plan = try writer.plan(
                    updates, installedShelfFilters: installedShelfFilters, availableArtwork: candidates
                )
                let prepared =
                    plan.artworkToPrepare.isEmpty
                    ? PreparedArtwork() : await prepareArtwork(artwork, plan.artworkToPrepare)
                let images = prepared.images
                guard !Task.isCancelled else { return }
                let currentKinds = updates.kinds.filter { latestPublications[$0] == publication }
                guard !currentKinds.isEmpty else { return }

                // Reallocate against the latest data after the download. Only this publication's
                // still-current kinds can supply updates.
                var currentUpdates = updates.keepingKinds(currentKinds)
                var shelfChanged = false
                if let nextShelf = currentUpdates.shelf, let heldShelf {
                    let expected = try writer.plan(
                        currentUpdates, installedShelfFilters: installedShelfFilters, availableArtwork: candidates
                    )
                    let unready = expected.unreadyShelfPages(
                        rollovers, replacing: FromYourShelfSnapshot.read(from: files), with: nextShelf, images: images,
                        permanentlyUnavailable: prepared.permanentlyUnavailable
                    )
                    let retryDate = now()
                    let waiting = Set(
                        heldShelf.pools.compactMap { pool -> ShelfWidgetFilter? in
                            guard unready.contains(pool.filter) else { return nil }
                            let elapsed = pool.rolloverRetryStartedAt.map { retryDate.timeIntervalSince($0) } ?? 0
                            return elapsed < Self.shelfArtworkRetryWindow ? pool.filter : nil
                        })
                    let savedRetries = heldShelf.startingRolloverRetries(for: waiting, at: retryDate)
                    currentUpdates.shelf =
                        nextShelf
                        .startingRotations(for: rollovers.subtracting(waiting), at: retryDate)
                        .keepingPools(from: savedRetries, for: waiting)
                    shelfChanged = currentUpdates.shelf != residentUpdates.shelf
                }
                guard shelfChanged || !images.isEmpty else { return }
                let updatedPlan = try writer.plan(
                    currentUpdates, installedShelfFilters: installedShelfFilters, availableArtwork: Set(images.keys)
                )
                try writer.write(updatedPlan, images: images, onChange: reloadReaders)
            } catch {
                logger.error("Could not publish widget snapshots: \(error, privacy: .public)")
            }
        }

        private static func prepareImages(
            _ sources: Set<TMDbImage>, _ needed: [String: WidgetPosterSize]
        ) async -> PreparedArtwork {
            await withTaskGroup(of: PreparedArtwork.self) { group in
                var requests = sources.lazy.compactMap { source -> (TMDbImage, [WidgetPosterSize])? in
                    let sizes = WidgetPosterSize.allCases.filter { needed[$0.filename(for: source.url)] == $0 }
                    return sizes.isEmpty ? nil : (source, sizes)
                }.makeIterator()
                func addNext() {
                    guard !Task.isCancelled, let (source, sizes) = requests.next() else { return }
                    group.addTask {
                        do {
                            let result = try await KingfisherManager.shared.retrieveImage(
                                with: source.url, options: [.processor(source.processor), .scaleFactor(1)]
                            )
                            guard !Task.isCancelled, let image = result.image.cgImage else { return .init() }
                            var images: [String: Data] = [:]
                            for size in sizes { images[size.filename(for: source.url)] = size.encode(image) }
                            return .init(images: images)
                        } catch let error as KingfisherError
                            where error.isInvalidResponseStatusCode(404) || error.isInvalidResponseStatusCode(410)
                        {
                            return .init(permanentlyUnavailable: Set(sizes.map { $0.filename(for: source.url) }))
                        } catch {
                            return .init()
                        }
                    }
                }
                for _ in 0..<4 { addNext() }
                var prepared = PreparedArtwork()
                for await result in group {
                    prepared.images.merge(result.images) { first, _ in first }
                    prepared.permanentlyUnavailable.formUnion(result.permanentlyUnavailable)
                    addNext()
                }
                return prepared
            }
        }
    }
#endif
