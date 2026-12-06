//
//  AiringTimelineCache.swift
//  AniShelf
//
//  Created by Claude Code on behalf of Samuel He on 2026/12/5.
//

import DataProvider
import Foundation
import Kingfisher

/// Per-show timeline records on disk, in the Caches folder.
///
/// Kingfisher's `DiskStorage` gives one file per key and moves a file's expiry forward on each
/// read, so a record expires after `backDays` unread. The folder is separate from the image
/// cache: Settings' "Clear Cache" does not touch it. The actor keeps file access off the main
/// actor. One file holds a show whatever the language; the record names the language of its text.
actor AiringTimelineCache {
    static let shared = AiringTimelineCache()

    /// Bump when `AiringTimelineShowRecord` changes shape; old files then miss and expire.
    private static let formatVersion = 2

    private let storage: DiskStorage.Backend<AiringTimelineShowRecord>?
    private var lastSweep: Date?

    init(directory: URL? = nil) {
        var config = DiskStorage.Config(name: "AiringTimeline", sizeLimit: 50 * 1024 * 1024, directory: directory)
        config.expiration = .days(AiringTimelinePolicy.backDays)
        config.cachePathBlock = { directory, _ in
            directory.appendingPathComponent("AiringTimeline", isDirectory: true)
        }
        storage = try? DiskStorage.Backend(config: config)
        #if DEBUG
            // Starts from an empty cache, to check the first-load skeleton and animation.
            if ProcessInfo.processInfo.arguments.contains("-airing-timeline-reset-cache") {
                try? storage?.removeAll()
            }
        #endif
    }

    func records(seriesIDs: some Sequence<Int>) -> [Int: AiringTimelineShowRecord] {
        guard let storage else { return [:] }
        var result: [Int: AiringTimelineShowRecord] = [:]
        for seriesID in seriesIDs {
            // A record that no longer decodes counts as a miss.
            if let record = try? storage.value(forKey: key(seriesID), extendingExpiration: .cacheTime) {
                result[seriesID] = record
            }
        }
        return result
    }

    func save(_ record: AiringTimelineShowRecord) {
        try? storage?.store(value: record, forKey: key(record.seriesID), writeOptions: .atomic)
    }

    /// Drops a show's TVMaze part, for a replaced mapping. The TMDb part stays.
    func removeTVMaze(seriesID: Int) {
        guard var record = try? storage?.value(forKey: key(seriesID), extendingExpiration: .none),
            record.tvMaze != nil
        else { return }
        record.tvMaze = nil
        save(record)
    }

    /// Removes expired and over-limit files at most once a day.
    func sweepIfNeeded(now: Date = .now) {
        guard let storage, lastSweep.map({ now.timeIntervalSince($0) > 24 * 60 * 60 }) ?? true else { return }
        lastSweep = now
        _ = try? storage.removeExpiredValues()
        _ = try? storage.removeSizeExceededValues()
    }

    private func key(_ seriesID: Int) -> String {
        "v\(Self.formatVersion)-\(seriesID)"
    }
}

extension AiringTimelineShowRecord: DataTransformable {
    func toData() throws -> Data {
        try JSONEncoder().encode(self)
    }

    static func fromData(_ data: Data) throws -> Self {
        try JSONDecoder().decode(Self.self, from: data)
    }

    static var empty: Self {
        Self(
            seriesID: 0, fetchedAt: .distantPast,
            details: TMDbSeriesBroadcastDetails(
                schedule: TMDbSeriesBroadcastSchedule(firstAirDate: nil, nextEpisode: nil, seasonAirDates: [:]),
                externalIDs: TMDbSeriesExternalIDs(tvdbID: nil, imdbID: nil)
            ),
            seasonNumbers: [], episodes: []
        )
    }
}
