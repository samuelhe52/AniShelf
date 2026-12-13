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
    @Environment(\.widgetContentMargins) private var margins
    @Environment(\.widgetIsInStandBy) private var standby

    private let heading: LocalizedStringResource = "Now Watching"
    private let icon = "play.circle.fill"

    var body: some View {
        Group {
            switch family {
            #if os(iOS)
                case .accessoryRectangular:
                    rectangular
                        .padding(margins)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            #endif
            default:
                home
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .typesettingLanguage(WidgetTypesetting.language)
        .privacySensitive(!(entry.snapshot?.rows.isEmpty ?? true))
        .redacted(reason: entry.presentation.redaction)
        .accessibilityHidden(entry.presentation == .placeholder)
    }

    #if os(iOS)
        @ViewBuilder private var rectangular: some View {
            if let first = entry.snapshot?.rows.first {
                WatchingSpotlight(
                    row: first, behind: entry.behindCount(for: first), presentation: entry.presentation,
                    accessory: true
                )
                .widgetURL(WidgetRoute.entry(first.id).url)
            } else {
                Text(entry.snapshot == nil ? "Open AniShelf" : "No shows in progress")
                    .font(.headline)
                    .minimumScaleFactor(0.7)
                    .widgetURL(WidgetRoute.library.url)
            }
        }
    #endif

    @ViewBuilder private var home: some View {
        let rows = entry.snapshot?.rows ?? []
        if let first = rows.first {
            if family == .systemSmall {
                let spotlight = WatchingSpotlight(
                    row: first, behind: entry.behindCount(for: first), presentation: entry.presentation,
                    accessory: false, separatesSeason: textSize.isAccessibilitySize
                )
                Group {
                    if !textSize.isAccessibilitySize, !standby,
                        let artwork = first.backdrop ?? first.poster ?? first.thumbnail
                    {
                        WidgetArtworkBand(filename: artwork, fallbackFilename: first.poster ?? first.thumbnail) {
                            WatchingSpotlight(
                                row: first, behind: entry.behindCount(for: first), presentation: entry.presentation,
                                accessory: false, titleLines: nil
                            )
                        }
                    } else {
                        spotlight
                            .frame(maxHeight: .infinity, alignment: .center)
                            .padding(margins)
                    }
                }
                .widgetURL(WidgetRoute.entry(first.id).url)
            } else {
                let large = family == .systemLarge
                let limit =
                    min(
                        rows.count,
                        textSize.isAccessibilitySize ? (large ? 3 : 2) : ContinueWatchingEntry.rowLimit(for: family)
                    )
                VStack(alignment: .leading, spacing: large ? 9 : 7) {
                    if !textSize.isAccessibilitySize || large {
                        WidgetHeading(title: heading, icon: icon)
                    }
                    ViewThatFits(in: .vertical) {
                        ForEach((1...limit).reversed(), id: \.self) { count in
                            WatchingList(rows: rows.prefix(count), entry: entry, large: large)
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                }
                .padding(margins.forList(in: family))
            }
        } else {
            WidgetEmptyState(
                title: heading, icon: icon,
                message: entry.snapshot == nil ? "Library unavailable" : "No shows in progress",
                recovery: entry.snapshot == nil ? "Open AniShelf to load your library." : "Set a show to Watching."
            )
            .padding(margins)
            .widgetURL(WidgetRoute.library.url)
        }
    }
}

fileprivate struct WatchingSpotlight: View {
    let row: ContinueWatchingSnapshot.Row
    let behind: Int?
    let presentation: WidgetEntryPresentation
    let accessory: Bool
    var linksToEntry = false
    var separatesSeason = false
    /// Nil follows the artwork band's title allowance.
    var titleLines: Int? = 2
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.widgetBandTitleLines) private var bandTitleLines

    var body: some View {
        let accessible = textSize.isAccessibilitySize
        let titleLines = self.titleLines ?? bandTitleLines
        let spacing: CGFloat = accessory ? 2 : (self.titleLines == nil ? 3 : 5)
        VStack(alignment: .leading, spacing: spacing) {
            LibraryWidgetTitle(title: row.title, seasonNumber: row.seasonNumber)
                .font(accessory ? (accessible ? Font.subheadline : .caption).weight(.semibold) : .headline)
                .lineLimit(accessory && accessible ? 1 : titleLines, reservesSpace: accessory && !accessible)
                .minimumScaleFactor(accessible || titleLines == 1 ? 0.75 : 1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)
                .widgetRowLink(to: .entry(row.id), enabled: linksToEntry && presentation.isLive)
            if let progress = row.progress {
                WatchingProgress(progress: progress, behind: behind, separatesSeason: separatesSeason)
                    .frame(maxWidth: .infinity, alignment: .leading)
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
        WidgetRowStack(spacing: large ? 6 : 2) {
            ForEach(rows) { row in
                if accessible {
                    WatchingSpotlight(
                        row: row, behind: nil, presentation: entry.presentation, accessory: false,
                        linksToEntry: true
                    )
                } else {
                    HStack(spacing: 9) {
                        let height: CGFloat = large ? 40 : 33
                        WidgetArtwork(filename: row.thumbnail, width: height * 2 / 3, height: height)
                        VStack(alignment: .leading, spacing: large ? 3 : 1) {
                            LibraryWidgetTitle(
                                title: row.title, seasonNumber: row.progress == nil ? row.seasonNumber : nil
                            )
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            if let progress = row.progress {
                                WatchingListProgress(
                                    progress: progress, season: row.seasonNumber ?? progress.seasonNumber,
                                    behind: entry.behindCount(for: row), large: large
                                )
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .accessibilityElement(children: .combine)
                    .widgetRowLink(to: .entry(row.id), enabled: entry.presentation.isLive)
                }
            }
        }
    }
}

fileprivate struct WatchingListProgress: View {
    let progress: ContinueWatchingSnapshot.Progress
    let season: Int?
    let behind: Int?
    let large: Bool

    var body: some View {
        HStack(spacing: 8) {
            if let total = progress.total, total > 0 {
                GeometryReader { bounds in
                    let fraction = min(1, CGFloat(progress.watched) / CGFloat(total))
                    Capsule()
                        .fill(Color.blue.opacity(0.17))
                        .overlay(alignment: .leading) {
                            if fraction > 0 {
                                Capsule()
                                    .fill(Color.blue)
                                    .frame(width: bounds.size.width * fraction)
                                    .widgetAccentable()
                            }
                        }
                }
                .frame(minWidth: 24, maxWidth: large ? 96 : 74, minHeight: 4, maxHeight: 4)
                .accessibilityHidden(true)
            }
            Group {
                if let total = progress.total {
                    Text("\(progress.watched) / \(total) ep.")
                } else {
                    Text("EP \(progress.watched)")
                }
            }
            .font((large ? Font.caption : .caption2).weight(progress.watched == 0 ? .medium : .semibold))
            .monospacedDigit()
            .minimumScaleFactor(0.75)
            .layoutPriority(2)
            .contentTransition(.numericText(value: Double(progress.watched)))
            if let season {
                Text("Season \(season)")
                    .widgetSecondaryText()
                    .minimumScaleFactor(0.75)
                    .layoutPriority(1)
            }
            if let behind {
                ViewThatFits(in: .horizontal) {
                    Text("\(behind) behind").widgetSecondaryText()
                    Color.clear.frame(width: 0, height: 0)
                }
            }
        }
        .font(.caption2)
        .lineLimit(1)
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
    let title: LocalizedStringResource
    @Environment(\.widgetContentMargins) private var margins

    var body: some View {
        // Dissolve the entire composition together, including reordered Three Picks strips.
        // A timeline reload with the same titles should keep the current card in place.
        let pickIDs = entry.selection?.picks.map(\.id) ?? []
        ZStack {
            card
                .id(pickIDs)
                .transition(.opacity)
        }
        .animation(.easeInOut(duration: 0.5), value: pickIDs)
        .redacted(reason: entry.presentation.redaction)
        .accessibilityHidden(entry.presentation == .placeholder)
    }

    @ViewBuilder private var card: some View {
        if let selection = entry.selection, let pick = selection.picks.first {
            if selection.picks.count > 1 {
                ShelfPicks(picks: selection.picks, presentation: entry.presentation)
            } else {
                ShelfSpotlight(pick: pick, memory: selection.memory)
                    .widgetURL(WidgetRoute.entry(pick.id).url)
                    .privacySensitive()
            }
        } else {
            WidgetEmptyState(
                title: title, icon: "books.vertical.fill",
                message: entry.selection == nil ? "Shelf unavailable" : "No titles match your filters",
                recovery: entry.selection == nil ? "Open AniShelf to update" : "Edit Widget to change filters"
            )
            .padding(margins)
            .widgetURL(WidgetRoute.library.url)
        }
    }
}

fileprivate struct ShelfSpotlight: View {
    let pick: FromYourShelfSnapshot.Pick
    let memory: ShelfMemory?
    @Environment(\.widgetFamily) private var family
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.widgetContentMargins) private var margins
    @Environment(\.widgetIsInStandBy) private var standby

    var body: some View {
        Group {
            let accessible = textSize.isAccessibilitySize
            let large = family == .systemLarge
            let small = family == .systemSmall
            if (accessible && !large) || (small && standby) {
                Group {
                    if let memory {
                        ShelfMemoryDetails(pick: pick, memory: memory)
                    } else {
                        ShelfTitle(pick: pick, font: .title2, lines: small ? 3 : 6)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(margins)
            } else if small || large {
                WidgetArtworkBand(
                    filename: pick.backdrop ?? pick.poster, fallbackFilename: pick.poster,
                    flexibleHeight: accessible
                ) {
                    if let memory {
                        ShelfMemoryDetails(pick: pick, memory: memory)
                    } else if accessible {
                        ShelfLargeAccessibleDetails(pick: pick)
                    } else if large {
                        ShelfLargeDetails(pick: pick)
                    } else {
                        ShelfTitleWithMetadata(pick: pick, font: .headline, lines: nil, prefersSeason: true)
                    }
                }
            } else {
                ShelfMediumArtwork(pick: pick, memory: memory)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

fileprivate struct ShelfMemoryDetails: View {
    let pick: FromYourShelfSnapshot.Pick
    let memory: ShelfMemory
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetBandTitleLines) private var bandTitleLines

    var body: some View {
        let small = family == .systemSmall
        VStack(alignment: .leading, spacing: small ? 3 : 6) {
            ShelfTitle(
                pick: pick, font: small ? .headline : .title2, lines: small ? bandTitleLines : 2, showsSeason: false)
            anniversary
                .font((small ? Font.caption : .subheadline).weight(.medium))
                .lineLimit(small ? 3 : 2)
                .minimumScaleFactor(0.7)
                .layoutPriority(1)
        }
    }

    private var anniversary: Text {
        switch memory {
        case .started(let years): Text("You started this \(years) years ago today")
        case .finished(let years): Text("You finished this \(years) years ago today")
        }
    }
}

fileprivate struct ShelfMediumArtwork: View {
    let pick: FromYourShelfSnapshot.Pick
    let memory: ShelfMemory?
    @Environment(\.widgetIsInStandBy) private var standby
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.widgetContentMargins) private var margins

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            if !standby, (pick.backdrop ?? pick.poster) != nil {
                ZStack(alignment: .bottomLeading) {
                    ShelfBackdrop(pick: pick, size: size, isStrip: false)
                    if let memory {
                        ShelfMemoryDetails(pick: pick, memory: memory)
                            .foregroundStyle(renderingMode == .fullColor ? Color.white : .primary)
                            .padding(margins)
                    } else {
                        ShelfTitleWithMetadata(
                            pick: pick, font: .title2, lines: 2, overArtwork: renderingMode == .fullColor
                        )
                        .padding(margins)
                    }
                }
            } else {
                HStack(spacing: 0) {
                    WidgetArtwork(
                        filename: pick.backdrop ?? pick.poster, width: size.width * 0.40, height: size.height,
                        isHero: true, roundedCorners: .trailing, fallbackFilename: pick.poster
                    )
                    Group {
                        if let memory {
                            ShelfMemoryDetails(pick: pick, memory: memory)
                        } else {
                            ShelfTitle(pick: pick, font: .title2, lines: 3)
                        }
                    }
                    .padding(margins)
                }
            }
        }
    }
}

struct ShelfBackdrop: View {
    let pick: FromYourShelfSnapshot.Pick
    let size: CGSize
    let isStrip: Bool
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.widgetFullColorArtwork) private var fullColorArtwork

    var body: some View {
        let image = WidgetArtwork(
            filename: pick.backdrop ?? pick.poster, width: size.width, height: size.height, isHero: true,
            hasBottomCaption: true, roundedCorners: .none, fallbackFilename: pick.poster
        )
        if renderingMode == .fullColor || (renderingMode == .accented && fullColorArtwork) {
            image.overlay {
                WidgetArtworkScrim {
                    LinearGradient(
                        stops: [
                            .init(color: .black.opacity(isStrip ? 0.70 : 0.88), location: 0),
                            .init(color: .black.opacity(isStrip ? 0.45 : 0.66), location: 0.35),
                            .init(color: .clear, location: isStrip ? 0.65 : 0.8)
                        ], startPoint: .bottom, endPoint: .top
                    )
                    if isStrip {
                        LinearGradient(
                            colors: [.black.opacity(0.30), .clear], startPoint: .bottomLeading, endPoint: .trailing
                        )
                    }
                }
            }
            .accessibilityHidden(true)
        } else {
            image.mask { WidgetArtworkFade(textStart: 0.55) }
        }
    }
}

struct ShelfTitleWithMetadata: View {
    let pick: FromYourShelfSnapshot.Pick
    let font: Font
    /// Nil follows the artwork band's title allowance.
    let lines: Int?
    var prefersSeason = false
    var overArtwork = false
    @Environment(\.widgetBandTitleLines) private var bandTitleLines

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ShelfTitle(pick: pick, font: font, lines: lines ?? bandTitleLines, showsSeason: false)
                .foregroundStyle(overArtwork ? Color.white : .primary)
            ShelfMetadata(pick: pick, prefersSeason: prefersSeason, overArtwork: overArtwork)
        }
    }
}

fileprivate struct ShelfMetadata: View {
    let pick: FromYourShelfSnapshot.Pick
    var prefersSeason = false
    var overArtwork = false

    var body: some View {
        if let label {
            Group {
                if overArtwork {
                    label.foregroundStyle(.white.opacity(0.86))
                } else {
                    label.widgetSecondaryText()
                }
            }
            .font(.caption)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
        }
    }

    private var label: Text? {
        if prefersSeason, let season = pick.seasonNumber {
            return Text("Season \(season)")
        }
        let status = pick.status.widgetLabel.map { Text($0) }
        let year = pick.releaseYear.map { Text($0, format: .number.grouping(.never)) }
        return switch (status, year) {
        case (let status?, let year?): Text("\(status) · \(year)")
        case (let status?, nil): status
        case (nil, let year?): year
        case (nil, nil): nil
        }
    }
}

extension ShelfWidgetStatus {
    fileprivate var widgetLabel: LocalizedStringResource? {
        switch self {
        case .planToWatch: "Plan to Watch"
        case .watching: "Watching"
        case .watched: "Watched"
        case .dropped: "Dropped"
        case .all: nil
        }
    }
}

fileprivate struct ShelfLargeDetails: View {
    let pick: FromYourShelfSnapshot.Pick
    @Environment(\.widgetHasArtworkScrim) private var hasArtworkScrim

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ShelfTitleWithMetadata(pick: pick, font: .headline, lines: 2, overArtwork: hasArtworkScrim)
                .layoutPriority(1)
            if let synopsis = pick.synopsis {
                ShelfSynopsis(text: synopsis, lines: 3)
            }
        }
    }
}

fileprivate struct ShelfSynopsis: View {
    let text: String
    let lines: Int

    var body: some View {
        let fallback = Text(verbatim: text).lineLimit(lines)
        SynopsisLayout {
            fallback.hidden().accessibilityHidden(true)
            ViewThatFits(in: .vertical) {
                ForEach(sentenceEnds.enumerated().reversed(), id: \.offset) { _, end in
                    Text(verbatim: String(text[..<end]))
                        .fixedSize(horizontal: false, vertical: true)
                }
                fallback
            }
        }
        .font(.footnote)
        .typesettingLanguage(.explicit(WidgetTypesetting.language))
        .foregroundStyle(.primary)
    }

    private var sentenceEnds: [String.Index] {
        var ends: [String.Index] = []
        text.enumerateSubstrings(in: text.startIndex..., options: [.bySentences, .substringNotRequired]) {
            _, range, _, _ in
            ends.append(range.upperBound)
        }
        return ends
    }
}

/// Measure the line budget in the actual font and script, but reserve only the height
/// of the selected excerpt. If the first sentence doesn't fit, Text supplies the ellipsis.
fileprivate struct SynopsisLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let limit = subviews[0].sizeThatFits(proposal)
        return subviews[1].sizeThatFits(.init(width: proposal.width, height: limit.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[1].place(at: bounds.origin, anchor: .topLeading, proposal: .init(bounds.size))
    }
}

fileprivate struct ShelfLargeAccessibleDetails: View {
    let pick: FromYourShelfSnapshot.Pick

    var body: some View {
        ViewThatFits(in: .vertical) {
            if let synopsis = pick.synopsis {
                VStack(alignment: .leading, spacing: 8) {
                    ShelfTitle(pick: pick, font: .title2, lines: 5)
                    ShelfMetadata(pick: pick)
                    ShelfSynopsis(text: synopsis, lines: 2)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            ForEach((1...5).reversed(), id: \.self) { lines in
                VStack(alignment: .leading, spacing: 8) {
                    ShelfTitle(pick: pick, font: .title2, lines: lines)
                    ShelfMetadata(pick: pick)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 8) {
                ShelfTitle(pick: pick, font: .headline, lines: 2)
                    .layoutPriority(1)
                ShelfMetadata(pick: pick)
            }
        }
    }
}

struct ShelfTitle: View {
    let pick: FromYourShelfSnapshot.Pick
    let font: Font
    let lines: Int
    var showsSeason = true

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: pick.title)
                .typesettingLanguage(.explicit(WidgetTypesetting.language))
                .font(font.weight(.semibold))
                .lineLimit(lines)
                .minimumScaleFactor(0.85)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            if showsSeason, let season = pick.seasonNumber {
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
