//
//  WidgetSnapshotWriter.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

import Foundation

struct WidgetSnapshots: Sendable {
    var upNext: UpNextWidgetSnapshot?
    var continueWatching: ContinueWatchingSnapshot?
    var shelf: FromYourShelfSnapshot?

    init(
        upNext: UpNextWidgetSnapshot? = nil, continueWatching: ContinueWatchingSnapshot? = nil,
        shelf: FromYourShelfSnapshot? = nil
    ) {
        self.upNext = upNext
        self.continueWatching = continueWatching
        self.shelf = shelf
    }

    init(reading files: WidgetSnapshotFiles, updates: Self = .init()) {
        self.init(
            upNext: updates.upNext ?? UpNextWidgetSnapshot.read(from: files),
            continueWatching: updates.continueWatching ?? ContinueWatchingSnapshot.read(from: files),
            shelf: updates.shelf ?? FromYourShelfSnapshot.read(from: files)
        )
    }

    var kinds: Set<WidgetSnapshotKind> {
        Set(
            [
                upNext == nil ? nil : .upNext,
                continueWatching == nil ? nil : .continueWatching,
                shelf == nil ? nil : .fromYourShelf
            ].compactMap { $0 })
    }

    func keepingKinds(_ kinds: Set<WidgetSnapshotKind>) -> Self {
        Self(
            upNext: kinds.contains(.upNext) ? upNext : nil,
            continueWatching: kinds.contains(.continueWatching) ? continueWatching : nil,
            shelf: kinds.contains(.fromYourShelf) ? shelf : nil
        )
    }

    var imageFilenames: Set<String> {
        Set(
            [upNext?.imageFilenames, continueWatching?.imageFilenames, shelf?.imageFilenames].compactMap { $0 }.joined()
        )
    }

    mutating func mapImages(_ transform: (String?, WidgetPosterSize) -> String?) {
        upNext?.mapImages(transform)
        continueWatching?.mapImages(transform)
        shelf?.mapImages(transform)
    }

    func keepingImages(_ filenames: Set<String>) -> Self {
        var snapshots = self
        snapshots.mapImages { filename, _ in filename.flatMap { filenames.contains($0) ? $0 : nil } }
        return snapshots
    }
}

struct WidgetSnapshotWriter {
    let files: WidgetSnapshotFiles
    var imageBudget = 5_000_000
    var imageCharge: (WidgetPosterSize) -> Int = { $0.byteLimit }
    var legacyArtwork: [String: String] = [:]

    struct Plan {
        let snapshots: WidgetSnapshots
        let artworkToPrepare: [String: WidgetPosterSize]
    }

    func plan(
        _ updates: WidgetSnapshots, availableArtwork: Set<String> = [], resident: Set<String>? = nil
    ) throws -> Plan {
        var snapshots = WidgetSnapshots(reading: files, updates: updates)
        let resident = try resident ?? imageNames()
        if !legacyArtwork.isEmpty {
            // Resolve aliases before admission so widgets sharing a JPEG pay for it only once.
            var aliases: [String: String] = [:]
            for (name, old) in legacyArtwork {
                if resident.contains(name) || availableArtwork.contains(name) {
                    aliases[old] = name
                } else if resident.contains(old) {
                    aliases[name] = old
                }
            }
            snapshots.mapImages { filename, _ in filename.flatMap { aliases[$0] ?? $0 } }
        }
        var admitted = Set<String>()
        var missing: [String: WidgetPosterSize] = [:]
        var remaining = imageBudget

        func admit(
            _ filename: String?, size: WidgetPosterSize, within budget: inout Int, charged: inout Set<String>
        ) throws -> String? {
            guard let filename else { return nil }
            let cached = resident.contains(filename)
            guard cached || availableArtwork.contains(filename) else { return nil }
            if charged.contains(filename) { return filename }
            // Charge the same ceiling for new and cached artwork. Older files above the ceiling
            // count at their actual size, so they can stay without exceeding the physical cap.
            var cost = imageCharge(size)
            if cached {
                let sizeOnDisk = try files.image(filename).resourceValues(forKeys: [.fileSizeKey]).fileSize
                cost = max(cost, sizeOnDisk ?? 0)
            }
            guard cost <= budget else { return nil }
            budget -= cost
            charged.insert(filename)
            if !cached { missing[filename] = size }
            return filename
        }

        // Admit the thumbnails and poster fallbacks before optional landscape artwork.
        for backdrops in [false, true] {
            func admitPriority(_ filename: String?, size: WidgetPosterSize) throws -> String? {
                guard (size == .backdrop) == backdrops else { return filename }
                return try admit(filename, size: size, within: &remaining, charged: &admitted)
            }
            try snapshots.upNext?.mapImages(admitPriority)
            try snapshots.continueWatching?.mapImages(admitPriority)
        }

        // The shelf exports one image per matching title, independently of the
        // schedule/progress budget. A failed or unavailable backdrop falls back to a poster.
        snapshots.shelf?.selectArtwork { filename, size in
            if resident.contains(filename) { return true }
            guard availableArtwork.contains(filename) else { return false }
            missing[filename] = size
            return true
        }
        return Plan(snapshots: snapshots, artworkToPrepare: missing)
    }

    /// Atomically replace each snapshot when its artwork is available.
    ///
    /// Retire obsolete references before deleting files, then write new images before publishing their names.
    func write(
        _ plan: Plan, images: [String: Data] = [:], onChange: (WidgetSnapshotKind) -> Void = { _ in }
    ) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: files.images, withIntermediateDirectories: true)
        var changed = Set<WidgetSnapshotKind>()
        defer { changed.forEach(onChange) }

        let current = try imageNames()
        var written = current.intersection(plan.snapshots.imageFilenames)
        let addingImages = !images.isEmpty && !plan.artworkToPrepare.isEmpty
        let retired = current.subtracting(written)
        // During an upgrade, keep the old snapshot and JPEGs live until the new files are on disk.
        let replacingLegacy = addingImages && plan.artworkToPrepare.keys.contains { legacyArtwork[$0] != nil }
        if !addingImages || (!retired.isEmpty && !replacingLegacy) {
            try save(plan.snapshots.keepingImages(written), changed: &changed)
            try removeImages(retired)
        }
        guard addingImages else { return }

        do {
            for (filename, size) in plan.artworkToPrepare {
                guard let data = images[filename], data.count <= imageCharge(size), !written.contains(filename) else {
                    continue
                }
                try data.write(to: files.image(filename), options: .atomic)
                written.insert(filename)
            }
            try save(plan.snapshots.keepingImages(written), changed: &changed)
            if replacingLegacy { try removeImages(retired) }
        } catch {
            try? removeImages(imageNames().subtracting(WidgetSnapshots(reading: files).imageFilenames))
            throw error
        }
    }

    private func save(_ snapshots: WidgetSnapshots, changed: inout Set<WidgetSnapshotKind>) throws {
        func save<Snapshot: WidgetSnapshot>(_ snapshot: Snapshot?) throws {
            guard let snapshot else { return }
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            let data = try encoder.encode(snapshot)
            let url = files.snapshot(Snapshot.kind)
            guard data != (try? Data(contentsOf: url)) else { return }
            try data.write(to: url, options: .atomic)
            changed.insert(Snapshot.kind)
        }
        try save(snapshots.upNext)
        try save(snapshots.continueWatching)
        try save(snapshots.shelf)
    }

    /// A removed widget releases its artwork, but a later installation can still read its metadata.
    func removeArtwork(except installedKinds: Set<WidgetSnapshotKind>) throws {
        let installed = Set(installedKinds.map(\.snapshotKind))
        let snapshots = WidgetSnapshots(reading: files)
        let retired = snapshots.keepingKinds(snapshots.kinds.subtracting(installed))
        guard !retired.imageFilenames.isEmpty else { return }
        var changed = Set<WidgetSnapshotKind>()
        try save(retired.keepingImages([]), changed: &changed)
        try removeImages(imageNames().subtracting(snapshots.keepingKinds(installed).imageFilenames))
    }

    // Only budgeted artwork needs file sizes. The shelf can contain thousands of files.
    func imageNames() throws -> Set<String> {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: files.images.path) else { return [] }
        return Set(try fileManager.contentsOfDirectory(atPath: files.images.path))
    }

    private func removeImages(_ names: Set<String>) throws {
        for name in names {
            try FileManager.default.removeItem(at: files.image(name))
        }
    }
}
