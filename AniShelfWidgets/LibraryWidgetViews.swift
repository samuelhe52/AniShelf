//
//  LibraryWidgetViews.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

import SwiftUI
import WidgetKit

struct ContinueWatchingView: View {
    let entry: ContinueWatchingEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let rows = entry.snapshot?.rows ?? []
        if let first = rows.first {
            switch family {
            case .accessoryRectangular:
                WatchingRow(row: first, behind: entry.behindCount(for: first), posterHeight: nil)
                    .widgetURL(WidgetRoute.entry(first.id).url)
                    .privacySensitive()
            case .systemSmall:
                VStack(alignment: .leading, spacing: 6) {
                    LibraryWidgetHeading(title: "Continue Watching", icon: "play.circle.fill")
                    WidgetPoster(filename: first.poster ?? first.thumbnail, width: 42, height: 60)
                    WatchingRow(row: first, behind: entry.behindCount(for: first), posterHeight: nil)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .widgetURL(WidgetRoute.entry(first.id).url)
                .privacySensitive()
            default:
                let large = family == .systemLarge
                VStack(alignment: .leading, spacing: large ? 7 : 4) {
                    LibraryWidgetHeading(title: "Continue Watching", icon: "play.circle.fill")
                    ForEach(rows.prefix(ContinueWatchingEntry.rowLimit(for: family))) { row in
                        Link(destination: WidgetRoute.entry(row.id).url) {
                            WatchingRow(row: row, behind: entry.behindCount(for: row), posterHeight: large ? 36 : 27)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .privacySensitive()
            }
        } else {
            LibraryWidgetEmpty(
                title: "Continue Watching", icon: "play.circle.fill",
                message: entry.snapshot == nil ? "Open AniShelf to load your library." : "No shows in progress."
            )
        }
    }
}

fileprivate struct WatchingRow: View {
    let row: ContinueWatchingSnapshot.Row
    let behind: Int?
    let posterHeight: CGFloat?

    var body: some View {
        HStack(spacing: 8) {
            if let posterHeight {
                WidgetPoster(filename: row.thumbnail, width: posterHeight * 2 / 3, height: posterHeight)
            }
            VStack(alignment: .leading, spacing: 1) {
                LibraryWidgetTitle(title: row.title, seasonNumber: row.seasonNumber)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(posterHeight == nil ? 2 : 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let progress = row.progress {
                    WatchingProgress(progress: progress, behind: behind)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

fileprivate struct WatchingProgress: View {
    let progress: ContinueWatchingSnapshot.Progress
    let behind: Int?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            if let behind {
                HStack(spacing: 4) {
                    episodeLabel
                    Text("·").accessibilityHidden(true)
                    Text("\(behind) behind")
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            episodeLabel
                .minimumScaleFactor(0.8)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    private var episodeLabel: Text {
        let watched = progress.watched
        return switch (progress.seasonNumber, progress.total) {
        case (let season?, let total?): Text("Season \(season) · EP \(watched) / \(total)")
        case (let season?, nil): Text("Season \(season) · EP \(watched)")
        case (nil, let total?): Text("EP \(watched) / \(total)")
        case (nil, nil): Text("EP \(watched)")
        }
    }
}

struct FromYourShelfView: View {
    let entry: FromYourShelfEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let pick = entry.pick {
            VStack(alignment: .leading, spacing: family == .systemLarge ? 12 : 6) {
                LibraryWidgetHeading(title: "From Your Shelf", icon: "books.vertical.fill")
                if family == .systemSmall {
                    WidgetPoster(filename: pick.poster, width: 45, height: 67)
                    LibraryWidgetTitle(title: pick.title, seasonNumber: pick.seasonNumber)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    let large = family == .systemLarge
                    HStack(spacing: large ? 16 : 12) {
                        WidgetPoster(filename: pick.poster, width: large ? 145 : 70, height: large ? 217 : 105)
                        LibraryWidgetTitle(title: pick.title, seasonNumber: pick.seasonNumber)
                            .font(large ? .title3.weight(.semibold) : .headline)
                            .lineLimit(large ? 6 : 4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .widgetURL(WidgetRoute.entry(pick.id).url)
            .privacySensitive()
        } else {
            LibraryWidgetEmpty(
                title: "From Your Shelf", icon: "books.vertical.fill",
                message: entry.pool == nil ? "Open AniShelf to load your library." : "No titles match your filters."
            )
        }
    }
}

fileprivate struct LibraryWidgetTitle: View {
    let title: String
    let seasonNumber: Int?

    var body: some View {
        let label = seasonNumber.map { Text("\(title) · Season \($0)") } ?? Text(title)
        label.fixedSize(horizontal: false, vertical: true)
    }
}

fileprivate struct LibraryWidgetHeading: View {
    let title: LocalizedStringResource
    let icon: String

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: icon).widgetAccentable()
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

fileprivate struct LibraryWidgetEmpty: View {
    let title: LocalizedStringResource
    let icon: String
    let message: LocalizedStringResource
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if family != .accessoryRectangular {
                LibraryWidgetHeading(title: title, icon: icon)
            }
            Text(message)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .widgetURL(WidgetRoute.library.url)
    }
}
