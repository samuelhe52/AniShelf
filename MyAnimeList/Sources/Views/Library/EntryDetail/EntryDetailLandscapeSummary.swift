//
//  EntryDetailLandscapeSummary.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/19.
//

#if os(iOS)
    import DataProvider
    import SwiftUI

    enum LandscapeSummary: Equatable {
        case runtime(minutes: Int)
        case episodes(EpisodeProgressDisplay)

        init?(entry: AnimeEntry, tracksEpisodes: Bool) {
            if entry.type == .movie {
                guard let minutes = entry.detail?.runtimeMinutes, minutes > 0 else { return nil }
                self = .runtime(minutes: minutes)
            } else {
                guard let display = EpisodeProgressDisplay(entry: entry, tracksEpisodes: tracksEpisodes),
                    display != .total(episodeCount: 0)
                else { return nil }
                self = .episodes(display)
            }
        }

        var destination: EntryDetailScrollTarget {
            switch self {
            case .episodes: .trackingSection
            case .runtime: .overview
            }
        }
    }

    struct LandscapeSummaryBar: View {
        @Environment(\.dynamicTypeSize) private var typeSize
        @Environment(\.hasVerticalToolbar) private var hasVerticalBar
        let summary: LandscapeSummary?
        let metrics: LandscapePanelMetrics
        let onSummary: (LandscapeSummary) -> Void
        let expand: () -> Void

        var body: some View {
            HStack(spacing: 0) {
                if let summary {
                    Button {
                        onSummary(summary)
                    } label: {
                        LandscapeSummaryLabel(summary: summary, showsUnit: metrics == .expanded && !hasVerticalBar)
                            .font((metrics == .expanded ? Font.body : .subheadline).weight(.medium))
                            .padding(.horizontal, 16)
                            .frame(minWidth: 44, maxHeight: .infinity)
                            .contentShape(.rect)
                    }
                    .accessibilityHint(summary.hint)
                }

                Button(action: expand) {
                    HStack(spacing: 8) {
                        if summary == nil || !typeSize.isAccessibilitySize {
                            Text(LocalizedStringResource("EntryDetail.details", defaultValue: "Details"))
                                .font((metrics == .expanded ? Font.body : .subheadline).weight(.semibold))
                        }
                        Image(systemName: "chevron.up")
                            .font(.caption.weight(.bold))
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, 16)
                    // Blank space and the separator belong to Details.
                    .frame(
                        minWidth: 52, maxWidth: .infinity, maxHeight: .infinity,
                        alignment: summary == nil ? .center : .trailing
                    )
                    .overlay(alignment: .leading) {
                        if summary != nil {
                            Rectangle().fill(.primary.opacity(0.22)).frame(width: 1, height: 20)
                        }
                    }
                    .contentShape(.rect)
                }
                .accessibilityLabel("Expand Details")
            }
            .lineLimit(1)
            .minimumScaleFactor(0.78)
            .frame(height: metrics.barHeight)
        }
    }

    extension LandscapeSummary {
        @MainActor func open(in session: EntryDetailSession, reveal: EntryDetailRevealAction?) {
            guard let reveal else { return }
            if destination == .trackingSection { session.isEditingDetails = true }
            reveal(destination, anchor: .top, animation: .smooth(duration: 0.36))
        }

        var hint: Text {
            switch self {
            case .runtime: Text(EntryDetailL10n.overview)
            case .episodes: Text("Opens the tracking controls.")
            }
        }
    }

    struct LandscapeSummaryLabel: View {
        let summary: LandscapeSummary
        let showsUnit: Bool

        var body: some View {
            HStack(spacing: 10) {
                switch summary {
                case .runtime(let minutes):
                    Image(systemName: "clock").accessibilityHidden(true)
                    Text(Duration.seconds(minutes * 60), format: .units(allowed: [.hours, .minutes], width: .narrow))
                case .episodes(.progress(let watched, let count?)):
                    ZStack {
                        Circle().stroke(.primary.opacity(0.24), lineWidth: 3)
                        Circle()
                            .trim(from: 0, to: min(1, Double(watched) / Double(count)))
                            .stroke(style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(width: 18, height: 18)
                    .accessibilityHidden(true)
                    let position = watched.formatted()
                    let total = count.formatted()
                    ViewThatFits(in: .horizontal) {
                        if showsUnit {
                            Text("\(watched) / \(count) episodes")
                        }
                        Text(verbatim: "\(position) / \(total)")
                        Text(verbatim: "\(position)/\(total)")
                            .minimumScaleFactor(0.4)
                    }
                    .accessibilityLabel("\(watched) / \(count) episodes")
                    .contentTransition(.numericText())
                case .episodes(.progress(let watched, nil)):
                    Image(systemName: "checklist").accessibilityHidden(true)
                    ViewThatFits(in: .horizontal) {
                        Text("Episode \(watched)")
                        Text(watched, format: .number)
                    }
                    .accessibilityLabel("Watched through episode \(watched)")
                case .episodes(.total(let count)):
                    Image(systemName: "checklist").accessibilityHidden(true)
                    let full = Text("\(count) episodes")
                    ViewThatFits(in: .horizontal) {
                        full
                        Text(count, format: .number)
                    }
                    .accessibilityLabel(full)
                }
            }
        }
    }
#endif
