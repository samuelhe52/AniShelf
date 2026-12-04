//
//  LibraryProfileAiringTimelineSettingsSection.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/5.
//

import SwiftUI

struct LibraryProfileAiringTimelineSettingsSection: View {
    @AppStorage(.airingTimelineShowsHistory) private var showsHistory = false
    @AppStorage(.airingTimelineHistoryRange) private var historyRange: AiringTimelineHistoryRange = .threeDays

    var body: some View {
        Section("Airing Timeline") {
            Toggle("Show History", isOn: $showsHistory)
            Picker("History Range", selection: $historyRange) {
                ForEach(AiringTimelineHistoryRange.allCases, id: \.self) { range in
                    Text("\(range.rawValue) days").tag(range)
                }
            }
            .disabled(!showsHistory)
        }
    }
}
