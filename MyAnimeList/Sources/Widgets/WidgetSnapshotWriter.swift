//
//  WidgetSnapshotWriter.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

import Foundation

/// Publishes one snapshot and its images.
///
/// Write new images before the snapshot that refers to them and
/// keep the old snapshot's images alive until the atomic replacement has succeeded.
struct WidgetSnapshotWriter {
    let files: WidgetSnapshotFiles
    var imageBudget = 5_000_000

    func write(_ snapshot: UpNextWidgetSnapshot, images: [String: Data] = [:]) throws -> Bool {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: files.images, withIntermediateDirectories: true)
        let previousImages = Set(
            WidgetSnapshotKind.allCases.flatMap { kind in
                switch kind {
                case .upNext:
                    (UpNextWidgetSnapshot.read(from: files)?.rows ?? []).flatMap {
                        [$0.thumbnail, $0.poster].compactMap { $0 }
                    }
                }
            })
        var remaining = imageBudget - (try sweep(keeping: previousImages))
        var retained: Set<String> = []
        var rows: [UpNextWidgetRow] = []

        func keep(_ filename: String?) throws -> String? {
            guard let filename else { return nil }
            let url = files.image(filename)
            if fileManager.fileExists(atPath: url.path) {
                retained.insert(filename)
                return filename
            }
            guard let data = images[filename], data.count <= remaining else { return nil }
            try data.write(to: url, options: .atomic)
            remaining -= data.count
            retained.insert(filename)
            return filename
        }

        do {
            for var row in snapshot.rows {
                row.thumbnail = try keep(row.thumbnail)
                row.poster = try keep(row.poster)
                rows.append(row)
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            let data = try encoder.encode(UpNextWidgetSnapshot(hasTrackedShows: snapshot.hasTrackedShows, rows: rows))
            let url = files.snapshot(.upNext)
            let changed = data != (try? Data(contentsOf: url))
            if changed { try data.write(to: url, options: .atomic) }
            // Sweep after the swap. A widget holding an earlier timeline can fall back to
            // its poster placeholder if it reads an image that is no longer referenced.
            _ = try? sweep(keeping: retained)
            return changed
        } catch {
            _ = try? sweep(keeping: previousImages)
            throw error
        }
    }

    @discardableResult
    private func sweep(keeping filenames: Set<String>) throws -> Int {
        let keys: Set<URLResourceKey> = [.fileSizeKey]
        let contents = try FileManager.default.contentsOfDirectory(
            at: files.images, includingPropertiesForKeys: Array(keys)
        )
        var bytes = 0
        for url in contents {
            if filenames.contains(url.lastPathComponent) {
                bytes += try url.resourceValues(forKeys: keys).fileSize ?? 0
            } else {
                try FileManager.default.removeItem(at: url)
            }
        }
        return bytes
    }
}
