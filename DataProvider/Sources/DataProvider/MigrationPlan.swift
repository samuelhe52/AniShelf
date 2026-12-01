//
//  MigrationPlan.swift
//  MyAnimeList
//
//  Created by Samuel He on 2025/5/10.
//

import Foundation
import SwiftData

enum MigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [
            SchemaV1.self,
            SchemaV2.self,
            SchemaV2_0_1.self,
            SchemaV2_1_0.self,
            SchemaV2_1_1.self,
            SchemaV2_2_0.self,
            SchemaV2_2_1.self,
            SchemaV2_3_0.self,
            SchemaV2_3_1.self,
            SchemaV2_3_2.self,
            SchemaV2_4_0.self,
            SchemaV2_4_1.self,
            SchemaV2_5_0.self,
            SchemaV2_6_0.self,
            SchemaV2_7_0.self,
            SchemaV2_7_1.self,
            SchemaV2_7_2.self,
            SchemaV2_7_3.self,
            SchemaV2_7_4.self,
            SchemaV2_7_5.self,
            SchemaV2_7_6.self,
            SchemaV2_7_7.self,
            SchemaV2_7_8.self,
            SchemaV2_7_9.self,
            SchemaV2_8_0.self,
            SchemaV2_8_1.self,
            SchemaV2_8_2.self,
            SchemaV2_8_3.self,
            SchemaV2_8_4.self,
            SchemaV2_8_5.self,
            SchemaV2_8_6.self
        ]
    }

    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self),
            .lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV2_0_1.self),
            .migrateV201ToV210(),
            .lightweight(fromVersion: SchemaV2_1_0.self, toVersion: SchemaV2_1_1.self),
            .lightweight(fromVersion: SchemaV2_1_1.self, toVersion: SchemaV2_2_0.self),
            .lightweight(fromVersion: SchemaV2_2_0.self, toVersion: SchemaV2_2_1.self),
            .lightweight(fromVersion: SchemaV2_2_1.self, toVersion: SchemaV2_3_0.self),
            .lightweight(fromVersion: SchemaV2_3_0.self, toVersion: SchemaV2_3_1.self),
            .lightweight(fromVersion: SchemaV2_3_1.self, toVersion: SchemaV2_3_2.self),
            .lightweight(fromVersion: SchemaV2_3_2.self, toVersion: SchemaV2_4_0.self),
            .lightweight(fromVersion: SchemaV2_4_0.self, toVersion: SchemaV2_4_1.self),
            .lightweight(fromVersion: SchemaV2_4_1.self, toVersion: SchemaV2_5_0.self),
            .lightweight(fromVersion: SchemaV2_5_0.self, toVersion: SchemaV2_6_0.self),
            .migrateV260ToV270(),
            .migrateV270ToV271(),
            .lightweight(fromVersion: SchemaV2_7_1.self, toVersion: SchemaV2_7_2.self),
            .lightweight(fromVersion: SchemaV2_7_2.self, toVersion: SchemaV2_7_3.self),
            .migrateV273ToV274(),
            .lightweight(fromVersion: SchemaV2_7_4.self, toVersion: SchemaV2_7_5.self),
            .lightweight(fromVersion: SchemaV2_7_5.self, toVersion: SchemaV2_7_6.self),
            .lightweight(fromVersion: SchemaV2_7_6.self, toVersion: SchemaV2_7_7.self),
            .lightweight(fromVersion: SchemaV2_7_7.self, toVersion: SchemaV2_7_8.self),
            .lightweight(fromVersion: SchemaV2_7_8.self, toVersion: SchemaV2_7_9.self),
            .migrateV279ToV280(),
            .lightweight(fromVersion: SchemaV2_8_0.self, toVersion: SchemaV2_8_1.self),
            .lightweight(fromVersion: SchemaV2_8_1.self, toVersion: SchemaV2_8_2.self),
            .lightweight(fromVersion: SchemaV2_8_2.self, toVersion: SchemaV2_8_3.self),
            .lightweight(fromVersion: SchemaV2_8_3.self, toVersion: SchemaV2_8_4.self),
            .lightweight(fromVersion: SchemaV2_8_4.self, toVersion: SchemaV2_8_5.self),
            .lightweight(fromVersion: SchemaV2_8_5.self, toVersion: SchemaV2_8_6.self)
        ]
    }
}

extension MigrationStage {
    private struct ParentSeriesCleanupPlan: Sendable {
        let canonicalParentOldIDByTMDbID: [Int: PersistentIdentifier]
        let discardedParentOldIDs: Set<PersistentIdentifier>
    }

    private struct V210MigrationEntryData: Sendable {
        let name: String
        let overview: String?
        let onAirDate: Date?
        let type: AnimeType
        let linkToDetails: URL?
        let posterURL: URL?
        let backdropURL: URL?
        let tmdbID: Int
        let useSeriesPoster: Bool
        let dateSaved: Date
        let dateStarted: Date?
        let dateFinished: Date?
    }

    final class MigrationState<Value: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var value: Value

        init(_ value: Value) {
            self.value = value
        }

        func set(_ newValue: Value) {
            lock.withLock {
                value = newValue
            }
        }

        func get() -> Value {
            lock.withLock {
                value
            }
        }
    }

    static func migrateV201ToV210() -> MigrationStage {
        let newEntries = MigrationState<[V210MigrationEntryData]>([])

        return MigrationStage.custom(
            fromVersion: SchemaV2_0_1.self,
            toVersion: SchemaV2_1_0.self,
            willMigrate: { context in
                let descriptor = FetchDescriptor<SchemaV2_0_1.AnimeEntry>()
                let oldEntries = try context.fetch(descriptor)
                newEntries.set(
                    oldEntries.map { old in
                        let type: AnimeType
                        switch old.entryType {
                        case .movie: type = .movie
                        case .tvSeries: type = .series
                        case .tvSeason(let seasonNumber, let parentSeriesID):
                            type = .season(seasonNumber: seasonNumber, parentSeriesID: parentSeriesID)
                        }

                        let newEntry = V210MigrationEntryData(
                            name: old.name,
                            overview: old.overview,
                            onAirDate: old.onAirDate,
                            type: type,
                            linkToDetails: old.linkToDetails,
                            posterURL: old.posterURL,
                            backdropURL: old.backdropURL,
                            tmdbID: old.tmdbID,
                            useSeriesPoster: old.useSeriesPoster,
                            dateSaved: old.dateSaved,
                            dateStarted: old.dateStarted,
                            dateFinished: old.dateFinished
                        )
                        context.delete(old)
                        return newEntry
                    })
                try context.save()
            },
            didMigrate: { context in
                for entryData in newEntries.get() {
                    context.insert(
                        SchemaV2_1_0.AnimeEntry(
                            name: entryData.name,
                            overview: entryData.overview,
                            onAirDate: entryData.onAirDate,
                            type: entryData.type,
                            linkToDetails: entryData.linkToDetails,
                            posterURL: entryData.posterURL,
                            backdropURL: entryData.backdropURL,
                            tmdbID: entryData.tmdbID,
                            useSeriesPoster: entryData.useSeriesPoster,
                            dateSaved: entryData.dateSaved,
                            dateStarted: entryData.dateStarted,
                            dateFinished: entryData.dateFinished
                        )
                    )
                }
                try context.save()
            }
        )
    }

    static func migrateV260ToV270() -> MigrationStage {
        let snapshots = MigrationState<[AnimeEntryMigrationDTO]>([])

        return MigrationStage.custom(
            fromVersion: SchemaV2_6_0.self,
            toVersion: SchemaV2_7_0.self,
            willMigrate: { context in
                snapshots.set(
                    try Self.captureAndDeleteEntries(in: context) {
                        (index: Int, entry: SchemaV2_6_0.AnimeEntry) in
                        entry.migrationDTO(index: index)
                    })
            },
            didMigrate: { context in
                try Self.rebuildEntries(
                    from: snapshots.get(),
                    in: context,
                    makeEntry: { snapshot in
                        SchemaV2_7_0.AnimeEntry(
                            migrationDTO: snapshot,
                            detail: snapshot.detail.map(SchemaV2_7_0.AnimeEntryDetail.init(from:)),
                            watchStatus: .init(snapshot.watchStatus)
                        )
                    },
                    setParent: { entry, parentEntry in
                        entry.parentSeriesEntry = parentEntry
                    }
                )
            }
        )
    }

    static func migrateV270ToV271() -> MigrationStage {
        let snapshots = MigrationState<[AnimeEntryMigrationDTO]>([])

        return MigrationStage.custom(
            fromVersion: SchemaV2_7_0.self,
            toVersion: SchemaV2_7_1.self,
            willMigrate: { context in
                snapshots.set(
                    try Self.captureAndDeleteEntries(in: context) {
                        (index: Int, entry: SchemaV2_7_0.AnimeEntry) in
                        entry.migrationDTO(index: index)
                    })
            },
            didMigrate: { context in
                try Self.rebuildEntries(
                    from: snapshots.get(),
                    in: context,
                    makeEntry: { snapshot in
                        SchemaV2_7_1.AnimeEntry(
                            migrationDTO: snapshot,
                            detail: snapshot.detail.map(SchemaV2_7_1.AnimeEntryDetail.init(from:)),
                            watchStatus: .init(snapshot.watchStatus)
                        )
                    },
                    setParent: { entry, parentEntry in
                        entry.parentSeriesEntry = parentEntry
                    }
                )
            }
        )
    }

    static func migrateV273ToV274() -> MigrationStage {
        MigrationStage.custom(
            fromVersion: SchemaV2_7_3.self,
            toVersion: SchemaV2_7_4.self,
            willMigrate: { context in
                let entries = try context.fetch(FetchDescriptor<SchemaV2_7_3.AnimeEntry>())
                let snapshots = entries.enumerated().map {
                    $0.element.parentSeriesCleanupSnapshot(index: $0.offset)
                }
                let cleanupPlan = Self.parentSeriesCleanupPlan(from: snapshots)
                let entriesByID = Dictionary(
                    uniqueKeysWithValues:
                        entries
                        .filter { !cleanupPlan.discardedParentOldIDs.contains($0.persistentModelID) }
                        .map { ($0.persistentModelID, $0) }
                )

                // Relink survivors before deleting parents. Keep the existing detail graph
                // and let SwiftData migrate the added optional marker normally.
                for snapshot in snapshots
                where !cleanupPlan.discardedParentOldIDs.contains(snapshot.oldID) {
                    let parentID = Self.resolvedParentOldID(for: snapshot, cleanupPlan: cleanupPlan)
                    let parent = parentID.flatMap { entriesByID[$0] }
                    if snapshot.parentSeriesOldID != parent?.persistentModelID {
                        entriesByID[snapshot.oldID]?.parentSeriesEntry = parent
                    }
                }
                for entry in entries
                where cleanupPlan.discardedParentOldIDs.contains(entry.persistentModelID) {
                    context.delete(entry)
                }
                if context.hasChanges {
                    try context.save()
                }
            },
            didMigrate: nil
        )
    }

    static func migrateV279ToV280() -> MigrationStage {
        let imagePaths = MigrationState(ImagePathMigrationSnapshotV2_7_9.empty)

        return MigrationStage.custom(
            fromVersion: SchemaV2_7_9.self,
            toVersion: SchemaV2_8_0.self,
            willMigrate: { context in
                imagePaths.set(try SchemaV2_7_9.imagePathMigrationSnapshot(in: context))
            },
            didMigrate: { context in
                try SchemaV2_8_0.applyImagePathMigrationSnapshot(
                    imagePaths.get(),
                    in: context
                )
                imagePaths.set(.empty)
            }
        )
    }

    static func captureAndDeleteEntries<Entry: PersistentModel>(
        in context: ModelContext,
        map: (Int, Entry) -> AnimeEntryMigrationDTO
    ) throws -> [AnimeEntryMigrationDTO] {
        let oldEntries = try context.fetch(FetchDescriptor<Entry>())
        let snapshots = oldEntries.enumerated().map { index, entry in
            map(index, entry)
        }

        for entry in oldEntries {
            context.delete(entry)
        }
        try context.save()

        return snapshots
    }

    static func rebuildEntries<Entry: PersistentModel>(
        from snapshots: [AnimeEntryMigrationDTO],
        in context: ModelContext,
        include: (AnimeEntryMigrationDTO) -> Bool = { _ in true },
        makeEntry: (AnimeEntryMigrationDTO) -> Entry,
        setParent: (Entry, Entry) -> Void,
        resolveParentOldID: (AnimeEntryMigrationDTO) -> PersistentIdentifier? = {
            $0.parentSeriesOldID
        }
    ) throws {
        var newEntriesByOldID: [PersistentIdentifier: Entry] = [:]

        for snapshot in snapshots where include(snapshot) {
            let entry = makeEntry(snapshot)
            context.insert(entry)
            newEntriesByOldID[snapshot.oldID] = entry
        }

        for snapshot in snapshots {
            guard
                let entry = newEntriesByOldID[snapshot.oldID],
                let parentOldID = resolveParentOldID(snapshot),
                let parentEntry = newEntriesByOldID[parentOldID]
            else {
                continue
            }
            setParent(entry, parentEntry)
        }

        try context.save()
    }

    private static func parentSeriesCleanupPlan(
        from snapshots: [ParentSeriesCleanupSnapshotV2_7_3]
    ) -> ParentSeriesCleanupPlan {
        let rootSeriesSnapshots = snapshots.filter(\.isRootSeriesEntry)
        let referencedChildCountByOldID = snapshots.reduce(into: [PersistentIdentifier: Int]()) {
            counts,
            snapshot in
            guard let parentSeriesOldID = snapshot.parentSeriesOldID else { return }
            counts[parentSeriesOldID, default: 0] += 1
        }
        let requiredSeasonCountByParentTMDbID = snapshots.reduce(into: [Int: Int]()) {
            counts,
            snapshot in
            guard let parentSeriesID = snapshot.parentSeriesID else { return }
            counts[parentSeriesID, default: 0] += 1
        }

        var canonicalParentOldIDByTMDbID: [Int: PersistentIdentifier] = [:]
        var discardedParentOldIDs = Set<PersistentIdentifier>()

        for (tmdbID, group) in Dictionary(grouping: rootSeriesSnapshots, by: \.tmdbID) {
            let visibleParents = group.filter(\.onDisplay)
            if let canonicalVisibleParent = bestParentSeriesSnapshot(
                from: visibleParents,
                referencedChildCountByOldID: referencedChildCountByOldID
            ) {
                canonicalParentOldIDByTMDbID[tmdbID] = canonicalVisibleParent.oldID
                discardedParentOldIDs.formUnion(
                    group
                        .filter { $0.onDisplay == false }
                        .map(\.oldID)
                )
                continue
            }

            guard
                requiredSeasonCountByParentTMDbID[tmdbID, default: 0] > 0,
                let canonicalHiddenParent = bestParentSeriesSnapshot(
                    from: group,
                    referencedChildCountByOldID: referencedChildCountByOldID
                )
            else {
                discardedParentOldIDs.formUnion(group.map(\.oldID))
                continue
            }

            canonicalParentOldIDByTMDbID[tmdbID] = canonicalHiddenParent.oldID
            discardedParentOldIDs.formUnion(
                group
                    .filter { $0.oldID != canonicalHiddenParent.oldID }
                    .map(\.oldID)
            )
        }

        return ParentSeriesCleanupPlan(
            canonicalParentOldIDByTMDbID: canonicalParentOldIDByTMDbID,
            discardedParentOldIDs: discardedParentOldIDs
        )
    }

    private static func bestParentSeriesSnapshot(
        from candidates: [ParentSeriesCleanupSnapshotV2_7_3],
        referencedChildCountByOldID: [PersistentIdentifier: Int]
    ) -> ParentSeriesCleanupSnapshotV2_7_3? {
        candidates.min { lhs, rhs in
            if lhs.onDisplay != rhs.onDisplay {
                return lhs.onDisplay && !rhs.onDisplay
            }

            let lhsReferencedChildCount = referencedChildCountByOldID[lhs.oldID, default: 0]
            let rhsReferencedChildCount = referencedChildCountByOldID[rhs.oldID, default: 0]
            if lhsReferencedChildCount != rhsReferencedChildCount {
                return lhsReferencedChildCount > rhsReferencedChildCount
            }

            if lhs.hasDetail != rhs.hasDetail {
                return lhs.hasDetail && !rhs.hasDetail
            }

            if lhs.usingCustomPoster != rhs.usingCustomPoster {
                return lhs.usingCustomPoster && !rhs.usingCustomPoster
            }

            if lhs.dateSaved != rhs.dateSaved {
                return lhs.dateSaved > rhs.dateSaved
            }

            return lhs.originalIndex < rhs.originalIndex
        }
    }

    private static func resolvedParentOldID(
        for snapshot: ParentSeriesCleanupSnapshotV2_7_3,
        cleanupPlan: ParentSeriesCleanupPlan
    ) -> PersistentIdentifier? {
        guard let parentSeriesID = snapshot.parentSeriesID else {
            return snapshot.parentSeriesOldID
        }

        if let canonicalParentOldID = cleanupPlan.canonicalParentOldIDByTMDbID[parentSeriesID] {
            return canonicalParentOldID
        }

        guard let parentSeriesOldID = snapshot.parentSeriesOldID else { return nil }
        guard cleanupPlan.discardedParentOldIDs.contains(parentSeriesOldID) == false else {
            return nil
        }
        return parentSeriesOldID
    }
}
