//
//  LibraryProfileAiringTimelineSettingsSection.swift
//  AniShelf
//
//  Created by DeepSeek Harness on behalf of Samuel He on 2026/12/2.
//

import SwiftUI

/// The single home for the timeline's history preference, inside Settings › Airing & Reminders.
struct LibraryProfileAiringTimelineSettingsSection: View {
    @AppStorage(.airingTimelineHistoryDays) private var historyDays = 0

    private var showHistory: Binding<Bool> {
        Binding(
            get: { historyDays > 0 },
            set: { historyDays = $0 ? 3 : 0 }
        )
    }

    var body: some View {
        LibraryProfileSettingsGroup(
            "Airing Timeline",
            subtitle: "Choose how much already-aired history appears above today's schedule.",
            systemImage: "calendar.badge.clock",
            tint: LibraryProfileSettingsDestination.reminders.tint
        ) {
            LibraryProfileSettingsToggleRow(
                title: "Show History",
                subtitle: "Past episodes stay above today; the timeline still opens at today.",
                isOn: showHistory,
                tint: LibraryProfileSettingsDestination.reminders.tint
            )

            if historyDays > 0 {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("History Range")
                        .settingsRowTitleFont()
                    Spacer(minLength: 12)
                    Picker("History Range", selection: $historyDays) {
                        Text("3 Days").tag(3)
                        Text("7 Days").tag(7)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 180)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.snappy(duration: 0.24), value: historyDays)
    }
}

#Preview {
    Form {
        LibraryProfileAiringTimelineSettingsSection()
    }
}
