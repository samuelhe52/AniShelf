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
    @Environment(\.dynamicTypeSize) private var textSize

    private let heading: LocalizedStringResource = "Continue Watching"
    private let icon = "play.circle.fill"

    var body: some View {
        Group {
            let rows = entry.snapshot?.rows ?? []
            if let first = rows.first {
                switch family {
                case .accessoryRectangular:
                    WatchingSpotlight(
                        row: first, behind: entry.behindCount(for: first), presentation: entry.presentation,
                        accessory: true
                    )
                    .widgetURL(WidgetRoute.entry(first.id).url)
                case .systemSmall:
                    VStack(alignment: .leading, spacing: 7) {
                        if !textSize.isAccessibilitySize {
                            WidgetHeading(title: heading, icon: icon)
                        }
                        WatchingSpotlight(
                            row: first, behind: entry.behindCount(for: first), presentation: entry.presentation,
                            accessory: false, separatesSeason: textSize.isAccessibilitySize
                        )
                        .frame(maxHeight: .infinity, alignment: .center)
                    }
                    .widgetURL(WidgetRoute.entry(first.id).url)
                default:
                    let large = family == .systemLarge
                    let limit =
                        min(
                            rows.count,
                            textSize.isAccessibilitySize ? (large ? 3 : 2) : ContinueWatchingEntry.rowLimit(for: family)
                        )
                    VStack(alignment: .leading, spacing: large ? 10 : 5) {
                        if !textSize.isAccessibilitySize || large {
                            WidgetHeading(title: heading, icon: icon)
                        }
                        ViewThatFits(in: .vertical) {
                            ForEach((1...limit).reversed(), id: \.self) { count in
                                WatchingList(rows: rows.prefix(count), entry: entry, large: large)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            } else if family == .accessoryRectangular {
                Text(entry.snapshot == nil ? "Open AniShelf" : "No shows in progress")
                    .font(.headline)
                    .minimumScaleFactor(0.7)
                    .widgetURL(WidgetRoute.library.url)
            } else {
                WidgetEmptyState(
                    title: heading, icon: icon,
                    message: entry.snapshot == nil ? "Library unavailable" : "No shows in progress",
                    recovery: entry.snapshot == nil ? "Open AniShelf to load your library." : "Set a show to Watching."
                )
                .widgetURL(WidgetRoute.library.url)
            }
        }
        .typesettingLanguage(WidgetTypesetting.language)
        .frame(
            maxWidth: .infinity, maxHeight: .infinity,
            alignment: family == .accessoryRectangular ? .leading : .topLeading
        )
        .privacySensitive(!(entry.snapshot?.rows.isEmpty ?? true))
        .redacted(reason: entry.presentation.redaction)
        .accessibilityHidden(entry.presentation == .placeholder)
    }
}

fileprivate struct WatchingSpotlight: View {
    let row: ContinueWatchingSnapshot.Row
    let behind: Int?
    let presentation: WidgetEntryPresentation
    let accessory: Bool
    var linksToEntry = false
    var separatesSeason = false
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let accessible = textSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: accessory ? 2 : 5) {
            HStack(alignment: .center, spacing: 8) {
                if !accessory, !accessible, let thumbnail = row.poster ?? row.thumbnail {
                    WidgetPoster(filename: thumbnail, width: 39, height: 56)
                }
                LibraryWidgetTitle(title: row.title, seasonNumber: row.seasonNumber)
                    .font(accessory ? (accessible ? Font.subheadline : .caption).weight(.semibold) : .headline)
                    .lineLimit(
                        accessory ? (accessible ? 1 : 2) : (accessible ? 2 : 3), reservesSpace: accessory && !accessible
                    )
                    .minimumScaleFactor(accessible ? 0.75 : 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .layoutPriority(1)
            .widgetRowLink(to: .entry(row.id), enabled: linksToEntry && presentation.isLive)
            HStack(alignment: .center, spacing: 6) {
                if let progress = row.progress {
                    WatchingProgress(progress: progress, behind: behind, separatesSeason: separatesSeason)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .layoutPriority(1)
                } else {
                    Spacer(minLength: 0)
                }
                AddEpisodeButton(row: row, presentation: presentation, compact: accessory || accessible)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

fileprivate struct WatchingList: View {
    let rows: ArraySlice<ContinueWatchingSnapshot.Row>
    let entry: ContinueWatchingEntry
    let large: Bool
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let accessible = textSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: large ? 6 : 3) {
            ForEach(rows) { row in
                if accessible {
                    WatchingSpotlight(
                        row: row, behind: nil, presentation: entry.presentation, accessory: false,
                        linksToEntry: true
                    )
                } else {
                    HStack(spacing: 8) {
                        HStack(spacing: 9) {
                            let height: CGFloat = large ? 42 : 32
                            WidgetPoster(filename: row.thumbnail, width: height * 2 / 3, height: height)
                            VStack(alignment: .leading, spacing: 2) {
                                LibraryWidgetTitle(title: row.title, seasonNumber: row.seasonNumber)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                if let progress = row.progress {
                                    WatchingProgress(progress: progress, behind: entry.behindCount(for: row))
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .accessibilityElement(children: .combine)
                        .widgetRowLink(to: .entry(row.id), enabled: entry.presentation.isLive)
                        AddEpisodeButton(row: row, presentation: entry.presentation, compact: false)
                    }
                }
            }
        }
    }
}

fileprivate struct AddEpisodeButton: View {
    let row: ContinueWatchingSnapshot.Row
    let presentation: WidgetEntryPresentation
    let compact: Bool

    var body: some View {
        if #available(iOS 27.0, *),
            let progress = row.progress, let episode = progress.nextEpisode,
            let season = progress.seasonNumber ?? row.seasonNumber
        {
            if presentation.isLive {
                Button(intent: AddWidgetEpisodeIntent(entryID: row.id, season: season, episode: episode)) {
                    AddEpisodeLabel(compact: compact)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add one episode to \(row.title), season \(season)")
            } else {
                AddEpisodeLabel(compact: compact)
            }
        }
    }
}

fileprivate struct AddEpisodeLabel: View {
    let compact: Bool
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        Text(verbatim: "+1")
            .font(.caption2.weight(.semibold).monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, compact ? 5 : 8)
            .frame(minWidth: compact ? 30 : 34, minHeight: compact ? 23 : 26)
            .background(.primary.opacity(renderingMode == .fullColor ? 0.09 : 0.16), in: .capsule)
            .contentShape(.capsule)
    }
}

fileprivate struct WatchingProgress: View {
    let progress: ContinueWatchingSnapshot.Progress
    let behind: Int?
    var separatesSeason = false

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if separatesSeason, let season = progress.seasonNumber {
                Text("Season \(season)")
                    .fontWeight(.medium)
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
            }
            ViewThatFits(in: .horizontal) {
                if let behind {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        animatedEpisodeLabel
                        Text("\(behind) behind")
                            .contentTransition(.identity)
                    }
                }
                animatedEpisodeLabel
            }
        }
        .font(.caption2)
        .lineLimit(1)
        .widgetSecondaryText()
        .accessibilityElement(children: .combine)
    }

    private var animatedEpisodeLabel: some View {
        episodeLabel
            .typesettingLanguage(.explicit(WidgetTypesetting.language))
            .fontWeight(.medium)
            .monospacedDigit()
            .minimumScaleFactor(0.7)
            .invalidatableContent()
            .contentTransition(.numericText(value: Double(progress.watched)))
    }

    private var episodeLabel: Text {
        let watched = progress.watched
        return switch (separatesSeason ? nil : progress.seasonNumber, progress.total) {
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
    @Environment(\.dynamicTypeSize) private var textSize

    private let heading: LocalizedStringResource = "From Your Shelf"
    private let icon = "books.vertical.fill"

    var body: some View {
        Group {
            if let pick = entry.pick {
                if textSize.isAccessibilitySize, family != .systemLarge {
                    VStack(alignment: .leading, spacing: 8) {
                        if family != .systemSmall {
                            WidgetHeading(title: heading, icon: icon)
                        }
                        ShelfTitle(pick: pick, font: .title2, lines: family == .systemSmall ? 3 : 6)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .widgetURL(WidgetRoute.entry(pick.id).url)
                    .privacySensitive()
                } else {
                    ShelfSpotlight(pick: pick, heading: heading, icon: icon)
                        .widgetURL(WidgetRoute.entry(pick.id).url)
                        .privacySensitive()
                }
            } else {
                WidgetEmptyState(
                    title: heading, icon: icon,
                    message: entry.pool == nil ? "Shelf unavailable" : "No titles match your filters",
                    recovery: entry.pool == nil ? "Open AniShelf to update" : "Edit Widget to change filters"
                )
                .widgetURL(WidgetRoute.library.url)
            }
        }
        .redacted(reason: entry.presentation.redaction)
        .accessibilityHidden(entry.presentation == .placeholder)
    }
}

fileprivate struct ShelfSpotlight: View {
    let pick: FromYourShelfSnapshot.Pick
    let heading: LocalizedStringResource
    let icon: String
    @Environment(\.widgetFamily) private var family
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .subheadline) private var smallTitleHeight = 38.0
    @ScaledMetric(relativeTo: .caption) private var seasonHeight = 17.0

    var body: some View {
        GeometryReader { geometry in
            if textSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    ViewThatFits(in: .vertical) {
                        ForEach((1...5).reversed(), id: \.self) { lines in
                            VStack(alignment: .leading, spacing: 8) {
                                WidgetHeading(title: heading, icon: icon)
                                ShelfTitle(pick: pick, font: .title2, lines: lines)
                                ShelfDetails(pick: pick, inline: true)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            ShelfTitle(pick: pick, font: .headline, lines: 2)
                                .layoutPriority(1)
                            ShelfDetails(pick: pick, inline: true)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .layoutPriority(1)
                    ShelfArtwork(poster: pick.poster)
                        .frame(minHeight: geometry.size.height / 3)
                }
            } else if family == .systemSmall {
                VStack(alignment: .leading, spacing: 5) {
                    WidgetHeading(title: heading, icon: icon)
                    ShelfArtwork(poster: pick.poster)
                    ShelfTitle(pick: pick, font: .subheadline, lines: 2)
                        .frame(
                            height: smallTitleHeight + (pick.seasonNumber == nil ? 0 : seasonHeight),
                            alignment: .topLeading)
                }
            } else {
                let large = family == .systemLarge
                let width = min(
                    geometry.size.height * (large ? 2 / 3 : 0.91),
                    geometry.size.width * (large ? 0.54 : 0.40)
                )
                let spacing: CGFloat = large ? 14 : 12
                HStack(alignment: .top, spacing: spacing) {
                    WidgetPoster(filename: pick.poster, width: width, height: geometry.size.height, isHero: true)
                    VStack(alignment: .leading, spacing: large ? 12 : 7) {
                        WidgetHeading(title: heading, icon: icon)
                        ShelfTitle(pick: pick, font: .title2, lines: large ? 7 : 3)
                            .frame(maxHeight: large ? nil : .infinity, alignment: .leading)
                        if large {
                            ShelfDetails(pick: pick)
                        }
                    }
                    .frame(width: max(0, geometry.size.width - width - spacing), alignment: .leading)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

fileprivate struct ShelfDetails: View {
    let pick: FromYourShelfSnapshot.Pick
    var inline = false

    var body: some View {
        let layout =
            inline
            ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
        layout {
            switch pick.status {
            case .planToWatch: Text("Plan to Watch")
            case .watching: Text("Watching")
            case .watched: Text("Watched")
            case .dropped: Text("Dropped")
            case .all, .favorites: EmptyView()
            }
            if let year = pick.releaseYear {
                Text(year, format: .number.grouping(.never))
            }
        }
        .font(.caption)
        .widgetSecondaryText()
        .lineLimit(1)
        .minimumScaleFactor(0.85)
    }
}

fileprivate struct ShelfArtwork: View {
    let poster: String?

    var body: some View {
        GeometryReader { art in
            if art.size.height > 0 {
                WidgetPoster(filename: poster, width: art.size.width, height: art.size.height, isHero: true)
            }
        }
    }
}

fileprivate struct ShelfTitle: View {
    let pick: FromYourShelfSnapshot.Pick
    let font: Font
    let lines: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: pick.title)
                .typesettingLanguage(.explicit(WidgetTypesetting.language))
                .font(font.weight(.semibold))
                .lineLimit(lines)
                .minimumScaleFactor(0.85)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let season = pick.seasonNumber {
                Text("Season \(season)")
                    .font(.caption)
                    .widgetSecondaryText()
                    .lineLimit(1)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

fileprivate struct LibraryWidgetTitle: View {
    let title: String
    let seasonNumber: Int?

    var body: some View {
        if let seasonNumber {
            Text("\(title) · Season \(seasonNumber)")
        } else {
            Text(verbatim: title)
        }
    }
}
