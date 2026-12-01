//
//  SchemaV2_8_6.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/1.
//

import Foundation
import SwiftData

public enum SchemaV2_8_6: VersionedSchema {
    public static var versionIdentifier: Schema.Version {
        .init(2, 8, 6)
    }

    public static var models: [any PersistentModel.Type] {
        [
            AnimeEntry.self,
            AnimeEntryDetail.self,
            AnimeEntryProductionCompany.self,
            AnimeEntryCharacter.self,
            AnimeEntryStaff.self,
            AnimeEntryStaffJob.self,
            AnimeEntrySeasonSummary.self,
            AnimeEntryEpisodeSummary.self,
            AnimeEntryEpisodeProgress.self
        ]
    }
}
