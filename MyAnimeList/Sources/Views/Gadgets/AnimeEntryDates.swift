//
//  AnimeEntryDates.swift
//  MyAnimeList
//
//  Created by Samuel He on 7/19/25.
//

import DataProvider
import SwiftUI

struct AnimeEntryDates: View {
    var snapshot: LibraryEntrySnapshot
    var labelsHidden: Bool = false
    private var maximumWidth: CGFloat?

    init(entry: AnimeEntry, labelsHidden: Bool = false, maximumWidth: CGFloat? = nil) {
        self.snapshot = LibraryEntrySnapshot(entry: entry)
        self.labelsHidden = labelsHidden
        self.maximumWidth = maximumWidth
    }

    init(snapshot: LibraryEntrySnapshot, labelsHidden: Bool = false) {
        self.snapshot = snapshot
        self.labelsHidden = labelsHidden
    }

    var body: some View {
        // Narrow shelf cards, such as on iPhone Duo's short inner landscape display, would wrap the
        // long dates in Japanese and Chinese; numeric dates keep each date on one line there.
        let numericFormat = Date.FormatStyle.dateTime.year().month(.defaultDigits).day()
        ViewThatFits(in: .horizontal) {
            pill(dateFormat: .dateTime.year().month().day())
            pill(dateFormat: numericFormat)
            if maximumWidth != nil {
                pill(dateFormat: numericFormat, compact: true)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: maximumWidth)
    }

    private func pill(dateFormat: Date.FormatStyle, compact: Bool = false) -> some View {
        HStack(spacing: compact ? 6 : 18) {
            dateColumn(label: dateStartedResource, value: snapshot.dateStarted, format: dateFormat)

            Image(systemName: "ellipsis")
                .font(.footnote.weight(.bold))
                .foregroundStyle(.secondary.opacity(0.72))
                .alignmentGuide(VerticalAlignment.center) { d in
                    labelsHidden ? d[VerticalAlignment.center] : -7
                }

            dateColumn(label: dateFinishedResource, value: snapshot.dateFinished, format: dateFormat)
        }
        .padding(.horizontal, compact ? 8 : 18)
        .padding(.vertical, 12)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(.ultraThinMaterial)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(.white.opacity(0.25), lineWidth: 1)
        }
    }

    @ViewBuilder
    private func dateColumn(
        label: LocalizedStringResource,
        value: Date?,
        format: Date.FormatStyle
    ) -> some View {
        VStack(spacing: 4) {
            if !labelsHidden {
                Text(label)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            if let value {
                Text(value, format: format)
                    .font(.system(size: 16, weight: .semibold))
                    .monospacedDigit()
            } else {
                Text(notAvailableResource)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var dateStartedResource: LocalizedStringResource {
        "Date Started"
    }

    private var dateFinishedResource: LocalizedStringResource {
        "Date Finished"
    }

    private var notAvailableResource: LocalizedStringResource {
        "N/A"
    }
}
