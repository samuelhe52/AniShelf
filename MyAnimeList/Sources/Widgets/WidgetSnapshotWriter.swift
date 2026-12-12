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

    init(reading files: WidgetSnapshotFiles) {
        self.init(
            upNext: UpNextWidgetSnapshot.read(from: files),
            continueWatching: ContinueWatchingSnapshot.read(from: files),
            shelf: FromYourShelfSnapshot.read(from: files)
        )
    }

    func merging(_ updates: Self) -> Self {
        Self(
            upNext: updates.upNext ?? upNext,
            continueWatching: updates.continueWatching ?? continueWatching,
            shelf: updates.shelf ?? shelf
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

    func keepingImages(_ filenames: Set<String>) -> Self {
        var snapshots = self
        func keep(_ filename: String?, _: WidgetPosterSize) -> String? {
            filename.flatMap { filenames.contains($0) ? $0 : nil }
        }
        snapshots.upNext?.mapImages(keep)
        snapshots.continueWatching?.mapImages(keep)
        snapshots.shelf?.mapImages(keep)
        return snapshots
    }
}

struct WidgetSnapshotWriter {
    let files: WidgetSnapshotFiles
    var imageBudget = 5_000_000
    var imageCharge: (WidgetPosterSize) -> Int = { $0.byteLimit }

    struct Plan {
        let snapshots: WidgetSnapshots
        let artworkToPrepare: [String: WidgetPosterSize]

        func unreadyShelfPages(
            _ rollovers: Set<ShelfWidgetFilter>, replacing current: FromYourShelfSnapshot?,
            with next: FromYourShelfSnapshot, images: [String: Data], permanentlyUnavailable: Set<String>
        ) -> Set<ShelfWidgetFilter> {
            rollovers.filter { filter in
                let admitted = snapshots.shelf?.pools.first { $0.filter == filter }?.picks ?? []
                if admitted.contains(where: { pick in
                    let filenames = pick.artworkFilenames
                    return filenames.allSatisfy { artworkToPrepare[$0] != nil && images[$0] == nil }
                        && filenames.contains { !permanentlyUnavailable.contains($0) }
                }) {
                    return true
                }
                // A tight budget may admit no replacement artwork. Keep an illustrated page
                // if the proposed page has artwork that could be prepared on a later publish.
                return admitted.allSatisfy { $0.artworkFilenames.isEmpty }
                    && (current?.pools.first { $0.filter == filter }?.picks.contains {
                        !$0.artworkFilenames.isEmpty
                    } == true)
                    && (next.pools.first { $0.filter == filter }?.picks.flatMap(\.artworkFilenames).contains {
                        !permanentlyUnavailable.contains($0)
                    } == true)
            }
        }
    }

    func plan(
        _ updates: WidgetSnapshots, installedShelfFilters: Set<ShelfWidgetFilter>, availableArtwork: Set<String> = []
    ) throws -> Plan {
        var snapshots = WidgetSnapshots(reading: files).merging(updates)
        let resident = try imageSizes()
        var admitted = Set<String>()
        var missing: [String: WidgetPosterSize] = [:]
        var remaining = imageBudget

        func admit(
            _ filename: String?, size: WidgetPosterSize, within budget: inout Int, charged: inout Set<String>
        ) -> String? {
            guard let filename, resident[filename] != nil || availableArtwork.contains(filename) else { return nil }
            if charged.contains(filename) { return filename }
            // Charge the same ceiling for new and cached artwork. Older files above the ceiling
            // count at their actual size, so they can stay without exceeding the physical cap.
            let cost = max(imageCharge(size), resident[filename] ?? 0)
            guard cost <= budget else { return nil }
            budget -= cost
            charged.insert(filename)
            if resident[filename] == nil { missing[filename] = size }
            return filename
        }

        // Admit the thumbnails and poster fallbacks before optional landscape artwork.
        for backdrops in [false, true] {
            func admitPriority(_ filename: String?, size: WidgetPosterSize) -> String? {
                guard (size == .backdrop) == backdrops else { return filename }
                return admit(filename, size: size, within: &remaining, charged: &admitted)
            }
            snapshots.upNext?.mapImages(admitPriority)
            snapshots.continueWatching?.mapImages(admitPriority)
        }

        if let shelf = snapshots.shelf {
            let poolCount = installedShelfFilters.count
            let share = poolCount == 0 ? 0 : remaining / poolCount
            var pools = shelf.pools.map { pool in
                guard installedShelfFilters.contains(pool.filter) else { return pool }
                var pool = pool
                var budget = share
                var charged = Set<String>()
                for index in pool.picks.indices {
                    pool.picks[index].backdrop = admit(
                        pool.picks[index].backdrop, size: .backdrop, within: &budget, charged: &charged
                    )
                    if pool.picks[index].backdrop == nil {
                        pool.picks[index].poster = admit(
                            pool.picks[index].poster, size: .poster, within: &budget, charged: &charged
                        )
                    }
                }
                // Spend the rest of this pool's share on poster alternatives.
                for index in pool.picks.indices where pool.picks[index].backdrop != nil {
                    pool.picks[index].poster = admit(
                        pool.picks[index].poster, size: .poster, within: &budget, charged: &charged
                    )
                }
                admitted.formUnion(charged)
                return pool
            }
            // A fallback pool can reuse admitted images without taking a share from installed filters.
            for index in pools.indices where !installedShelfFilters.contains(pools[index].filter) {
                pools[index].mapImages { filename, _ in
                    filename.flatMap { admitted.contains($0) ? $0 : nil }
                }
            }
            snapshots.shelf = FromYourShelfSnapshot(categories: shelf.categories, pools: pools)
        }

        return Plan(snapshots: snapshots, artworkToPrepare: missing)
    }

    /// Retire obsolete references before freeing space, then add the approved artwork before
    /// publishing any snapshot that refers to it. Both phases use atomic snapshot replacement.
    func write(
        _ plan: Plan, images: [String: Data] = [:], onChange: (WidgetSnapshotKind) -> Void = { _ in }
    ) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: files.images, withIntermediateDirectories: true)
        var changed = Set<WidgetSnapshotKind>()
        defer { changed.forEach(onChange) }

        let resident = Set(try imageSizes().keys).intersection(plan.snapshots.imageFilenames)
        let available = plan.snapshots.keepingImages(resident)
        try save(available, changed: &changed)
        try sweep(keeping: resident)

        var written = resident
        do {
            for (filename, size) in plan.artworkToPrepare {
                guard let data = images[filename], data.count <= imageCharge(size), !written.contains(filename) else {
                    continue
                }
                try data.write(to: files.image(filename), options: .atomic)
                written.insert(filename)
            }
            try save(plan.snapshots.keepingImages(written), changed: &changed)
        } catch {
            try? sweep(keeping: WidgetSnapshots(reading: files).imageFilenames)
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

    func removeSnapshots(except installedKinds: Set<WidgetSnapshotKind>) throws {
        let fileManager = FileManager.default
        let obsolete = WidgetSnapshotKind.allCases.filter { kind in
            kind == kind.snapshotKind && !installedKinds.contains { $0.snapshotKind == kind }
                && fileManager.fileExists(atPath: files.snapshot(kind).path)
        }
        guard !obsolete.isEmpty else { return }
        for kind in obsolete {
            try fileManager.removeItem(at: files.snapshot(kind))
        }
        try sweep(keeping: WidgetSnapshots(reading: files).imageFilenames)
    }

    private func imageSizes() throws -> [String: Int] {
        let keys: [URLResourceKey] = [.fileSizeKey]
        return try imageFiles(prefetching: keys).reduce(into: [:]) { sizes, url in
            sizes[url.lastPathComponent] = try url.resourceValues(forKeys: Set(keys)).fileSize ?? 0
        }
    }

    private func sweep(keeping filenames: Set<String>) throws {
        for url in try imageFiles() where !filenames.contains(url.lastPathComponent) {
            try FileManager.default.removeItem(at: url)
        }
    }

    private func imageFiles(prefetching keys: [URLResourceKey] = []) throws -> [URL] {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: files.images.path) else { return [] }
        return try fileManager.contentsOfDirectory(at: files.images, includingPropertiesForKeys: keys)
    }
}
