//
//  AnimeEntryTrackingControls.swift
//  MyAnimeList
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/4/4.
//

import DataProvider
import SwiftUI

struct AnimeEntryWatchedStatusPicker: View {
    @Binding var selection: AnimeEntry.WatchStatus
    var isDisabled = false
    var isRewatching = false

    var body: some View {
        #if os(macOS)
            MacWatchStatusPicker(selection: $selection, isRewatching: isRewatching)
                .disabled(isDisabled)
                .fixedSize()
        #else
            VStack(alignment: .leading, spacing: 12) {
                Picker(selection: $selection) {
                    Text(EntryDetailL10n.planned).tag(AnimeEntry.WatchStatus.planToWatch)
                    Text(isRewatching ? EntryDetailL10n.rewatching : EntryDetailL10n.watching).tag(
                        AnimeEntry.WatchStatus.watching)
                    Text(EntryDetailL10n.watched).tag(AnimeEntry.WatchStatus.watched)
                } label: {
                }
                .disabled(isDisabled)
                .lineLimit(1)
                .transaction { transaction in
                    transaction.animation = nil
                }
            }
        #endif
    }
}

struct AnimeEntryDatePickers: View {
    @Binding var dateStarted: Date?
    @Binding var dateFinished: Date?
    let isLocked: Bool
    var labelsHidden: Bool = false

    private var dateStartedPickerBinding: Binding<Date> {
        Binding(
            get: {
                dateStarted ?? .now
            },
            set: {
                dateStarted = $0
            }
        )
    }

    private var dateFinishedPickerBinding: Binding<Date> {
        Binding(
            get: {
                dateFinished ?? .now
            },
            set: {
                dateFinished = $0
            }
        )
    }

    private var dateStartedRange: ClosedRange<Date> {
        Date.distantPast...(dateFinished ?? .now)
    }

    private var dateFinishedRange: ClosedRange<Date> {
        (dateStarted ?? .now)...Date.distantFuture
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            let start = DatePicker(
                selection: dateStartedPickerBinding, in: dateStartedRange, displayedComponents: [.date]
            ) {
                Text(EntryDetailL10n.dateStarted)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .opacity(dateStarted == nil ? 0.5 : 1)

            let end = DatePicker(
                selection: dateFinishedPickerBinding, in: dateFinishedRange, displayedComponents: [.date]
            ) {
                Text(EntryDetailL10n.dateFinished)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .opacity(dateFinished == nil ? 0.5 : 1)

            // Two compact dates at large text sizes can widen the whole
            // landscape panel and change the lazy episode list's row heights.
            ViewThatFits(in: .horizontal) {
                HStack {
                    start
                    Image(systemName: "ellipsis")
                        .alignmentGuide(VerticalAlignment.center) { d in
                            labelsHidden ? d[VerticalAlignment.center] : -6
                        }
                        .foregroundStyle(.secondary)
                    end
                }

                VStack(spacing: 12) {
                    start
                    end
                }
            }
            .frame(maxWidth: .infinity)
            .datePickerStyle(.vertical(labelsHidden: labelsHidden))
            .disabled(isLocked)
            .animation(.default, value: isLocked)

            if isLocked {
                Label(EntryDetailL10n.droppedDatesLocked, systemImage: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
