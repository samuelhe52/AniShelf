//
//  UpNextWidgetPublisher.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

#if os(iOS)
    import CryptoKit
    import DataProvider
    import ImageIO
    import Kingfisher
    import Observation
    import OSLog
    import UniformTypeIdentifiers
    import WidgetKit

    @MainActor
    final class UpNextWidgetPublisher {
        static let shared = UpNextWidgetPublisher()

        private struct Projection: Equatable {
            let snapshot: UpNextWidgetSnapshot
            let sources: Set<TMDbImage>
        }

        private let writer = UpNextWidgetWriter()
        private var pending: Projection?
        private var task: Task<Void, Never>?
        private var foregroundObservation: Task<Void, Never>?
        private var foregroundTask: Task<Void, Never>?
        private var isForeground = false
        private var hasInstalledWidget = false

        func setForeground(_ active: Bool, library: LibraryStore) {
            guard isForeground != active else { return }
            isForeground = active
            foregroundObservation?.cancel()
            foregroundTask?.cancel()
            // Home Screen edits can change the installed widgets before the app becomes active again.
            updateInstallation(false)
            guard active else { return }
            foregroundObservation = Task {
                guard await refreshInstallation() else { return }
                let queries = Observations {
                    // Background saves can merge status changes without notifying the individual models.
                    _ = library.backgroundWriteRevision
                    return library.airingTimelineQuery(entries: library.airingTimelineEntries)
                }
                var previous: AiringTimelineQuery?
                for await query in queries where query != previous {
                    guard !Task.isCancelled else { return }
                    scheduleRefresh(query: query, fetcher: library.infoFetcher, recheckInstallation: previous != nil)
                    previous = query
                }
            }
        }

        private func refreshInstallation() async -> Bool {
            let widgets = try? await WidgetCenter.shared.currentConfigurations()
            guard isForeground, !Task.isCancelled else { return false }
            let installed = widgets?.contains { $0.kind == WidgetSnapshotKind.upNext.rawValue } == true
            updateInstallation(installed)
            return installed
        }

        private func updateInstallation(_ installed: Bool) {
            hasInstalledWidget = installed
            if !installed {
                task?.cancel()
                pending = nil
            }
        }

        private func scheduleRefresh(query: AiringTimelineQuery, fetcher: InfoFetcher, recheckInstallation: Bool) {
            foregroundTask?.cancel()
            foregroundTask = Task {
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled else { return }
                if recheckInstallation {
                    guard await refreshInstallation() else { return }
                }
                guard hasInstalledWidget,
                    let last = query.calendar.date(byAdding: .day, value: 7, to: query.today)
                else { return }
                await AiringTimelineStore.shared.open(query: query, fetcher: fetcher, loadingDays: query.today...last)
            }
        }

        func publish(content: AiringTimelineContent, query: AiringTimelineQuery, library: LibraryStore) {
            guard hasInstalledWidget, let files = WidgetSnapshotFiles.shared else { return }
            let now = Date.now
            guard let end = query.calendar.date(byAdding: .day, value: 14, to: query.today) else { return }

            let entries = library.airingTimelineEntries
            var sources: Set<TMDbImage> = []
            var rows: [UpNextWidgetRow] = []
            for day in content.days where day.date >= query.today && day.date < end {
                for row in day.rows where !row.kind.isAired(at: now) {
                    guard let entry = entries[row.entryID] else { continue }
                    let source = TMDbImage(path: entry.selectedPosterPath, variant: .posterThumbnail)
                    if let source { sources.insert(source) }
                    rows.append(
                        UpNextWidgetRow(
                            episode: .init(
                                entryID: row.entryID.rawID, seriesID: row.seriesID,
                                seasonNumber: row.id.seasonNumber, episodeNumber: row.id.episodeNumber
                            ),
                            title: entry.displayName,
                            episodeTitle: row.episode?.meaningfulName,
                            day: query.calendar.dateComponents([.year, .month, .day], from: row.day),
                            airtime: row.kind.exactTime,
                            thumbnail: source.map { WidgetPosterSize.thumbnail.filename(for: $0.url) },
                            poster: source.map { WidgetPosterSize.poster.filename(for: $0.url) }
                        )
                    )
                    if rows.count == 40 { break }
                }
                if rows.count == 40 { break }
            }

            let projection = Projection(
                snapshot: .init(hasTrackedShows: !query.candidates.isEmpty, rows: rows), sources: sources
            )
            guard projection != pending else { return }
            task?.cancel()
            pending = projection
            task = Task(priority: .utility) {
                await writer.publish(projection.snapshot, sources: sources, files: files)
                guard !Task.isCancelled else { return }
                pending = nil
            }
        }
    }

    fileprivate enum WidgetPosterSize: Int, CaseIterable {
        case thumbnail = 240
        case poster = 540

        func filename(for url: URL) -> String {
            let key = Data("\(url.absoluteString)\n\(rawValue)".utf8)
            let hash = SHA256.hash(data: key).map { String(format: "%02x", $0) }.joined()
            return "\(hash).jpg"
        }

        func encode(_ image: CGImage) -> Data? {
            let scale = min(1, CGFloat(rawValue) / CGFloat(max(image.width, image.height)))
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
            guard let thumbnail = context.makeImage() else { return nil }

            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
            else { return nil }
            CGImageDestinationAddImage(
                destination, thumbnail, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary
            )
            return CGImageDestinationFinalize(destination) ? data as Data : nil
        }
    }

    private actor UpNextWidgetWriter {
        private let logger = Logger(subsystem: .bundleIdentifier, category: "WidgetSnapshot")

        func publish(_ snapshot: UpNextWidgetSnapshot, sources: Set<TMDbImage>, files: WidgetSnapshotFiles) async {
            guard !Task.isCancelled else { return }
            do {
                // Write the schedule immediately using posters we already have. Image downloads
                // can be slow or unavailable, and must not hold back fresher episode data.
                let writer = WidgetSnapshotWriter(files: files)
                if try writer.write(snapshot) {
                    WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshotKind.upNext.rawValue)
                }
                let images = await prepareImages(sources: sources, files: files)
                guard !Task.isCancelled, !images.isEmpty else { return }
                if try writer.write(snapshot, images: images) {
                    WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshotKind.upNext.rawValue)
                }
            } catch {
                logger.error("Could not publish Up Next: \(error, privacy: .public)")
            }
        }

        private func prepareImages(sources: Set<TMDbImage>, files: WidgetSnapshotFiles) async -> [String: Data] {
            await withTaskGroup(of: [String: Data].self) { group in
                var sources = sources.makeIterator()
                func addNext() {
                    guard !Task.isCancelled, let source = sources.next() else { return }
                    let missing = WidgetPosterSize.allCases.filter {
                        !FileManager.default.fileExists(atPath: files.image($0.filename(for: source.url)).path)
                    }
                    group.addTask {
                        guard !missing.isEmpty,
                            let result = try? await KingfisherManager.shared.retrieveImage(
                                with: source.url, options: [.processor(source.processor), .scaleFactor(1)]
                            ),
                            !Task.isCancelled, let image = result.image.cgImage
                        else { return [:] }
                        var images: [String: Data] = [:]
                        for size in missing { images[size.filename(for: source.url)] = size.encode(image) }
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
