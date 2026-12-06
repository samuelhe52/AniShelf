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
        private let logger = Logger(subsystem: .bundleIdentifier, category: "WidgetSnapshot")
        private var installedKinds = Set<WidgetSnapshotKind>()
        private var installedShelfFilters = Set<ShelfWidgetFilter>()

        func updateInstallations(_ installations: WidgetInstallations) {
            guard !Task.isCancelled else { return }
            installedKinds = installations.kinds
            installedShelfFilters = installations.shelfFilters
            guard let files = WidgetSnapshotFiles.shared else { return }
            do {
                try WidgetSnapshotWriter(files: files).removeSnapshots(except: installedKinds)
            } catch {
                logger.error("Could not remove uninstalled widget data: \(error, privacy: .public)")
            }
        }

        func publish(_ snapshots: WidgetSnapshots, sources: Set<TMDbImage>, files: WidgetSnapshotFiles) async {
            guard !Task.isCancelled, let updates = installedUpdates(snapshots) else { return }
            do {
                let writer = WidgetSnapshotWriter(files: files)
                let reload: (WidgetSnapshotKind) -> Void = { kind in
                    WidgetCenter.shared.reloadTimelines(ofKind: kind.rawValue)
                }
                let candidates = sources.flatMap { source in
                    WidgetPosterSize.allCases.map { $0.filename(for: source.url) }
                }
                let plan = try writer.plan(
                    updates, installedShelfFilters: installedShelfFilters, availableArtwork: Set(candidates)
                )
                // Publish the data and resident artwork promptly, even if an image download fails.
                try writer.write(plan, onChange: reload)
                guard !plan.artworkToPrepare.isEmpty else { return }
                let images = await prepareImages(sources: sources, needed: plan.artworkToPrepare)
                guard !Task.isCancelled, !images.isEmpty, let updates = installedUpdates(snapshots) else { return }

                // Another kind may have published while the images loaded. Allocate again against
                // the latest snapshots and only stage prepared images that still have a place.
                let updatedPlan = try writer.plan(
                    updates, installedShelfFilters: installedShelfFilters, availableArtwork: Set(images.keys)
                )
                try writer.write(updatedPlan, images: images, onChange: reload)
            } catch {
                logger.error("Could not publish widget snapshots: \(error, privacy: .public)")
            }
        }

        private func installedUpdates(_ snapshots: WidgetSnapshots) -> WidgetSnapshots? {
            let updates = WidgetSnapshots(
                upNext: installedKinds.contains(.upNext) ? snapshots.upNext : nil,
                continueWatching: installedKinds.contains(.continueWatching) ? snapshots.continueWatching : nil,
                shelf: installedKinds.contains(.fromYourShelf) ? snapshots.shelf : nil
            )
            return updates.upNext != nil || updates.continueWatching != nil || updates.shelf != nil ? updates : nil
        }

        private func prepareImages(
            sources: Set<TMDbImage>, needed: [String: WidgetPosterSize]
        ) async -> [String: Data] {
            await withTaskGroup(of: [String: Data].self) { group in
                var requests = sources.lazy.compactMap { source -> (TMDbImage, [WidgetPosterSize])? in
                    let sizes = WidgetPosterSize.allCases.filter { needed[$0.filename(for: source.url)] == $0 }
                    return sizes.isEmpty ? nil : (source, sizes)
                }.makeIterator()
                func addNext() {
                    guard !Task.isCancelled, let (source, sizes) = requests.next() else { return }
                    group.addTask {
                        guard
                            let result = try? await KingfisherManager.shared.retrieveImage(
                                with: source.url, options: [.processor(source.processor), .scaleFactor(1)]
                            ),
                            !Task.isCancelled, let image = result.image.cgImage
                        else { return [:] }
                        var images: [String: Data] = [:]
                        for size in sizes { images[size.filename(for: source.url)] = size.encode(image) }
                        return images
                    }
                }
                for _ in 0..<4 { addNext() }
                var prepared: [String: Data] = [:]
                for await images in group {
                    prepared.merge(images) { first, _ in first }
                    addNext()
                }
                return prepared
            }
        }
    }
#endif
