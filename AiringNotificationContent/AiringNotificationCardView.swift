//
//  AiringNotificationCardView.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/4.
//

import SwiftUI

/// The expanded airing reminder.
///
/// The text column can grow past the poster when a long title and status both wrap.
struct AiringNotificationCardView: View {
    let title: String
    let fallbackBody: String
    let snapshot: AiringReminderCardSnapshot?
    let number: AiringEpisodeNumber?
    let airtime: Date?
    let now: Date
    let poster: UIImage?
    /// Holds the card's strings in the app's language; see `AiringReminderCardSnapshot.language`.
    let strings: Bundle
    /// Formats the air time and counts in the app's language.
    let locale: Locale

    /// Scales with the text so the column keeps fitting beside the poster.
    @ScaledMetric(relativeTo: .subheadline) private var posterWidth: CGFloat = 84

    private var posterHeight: CGFloat { (posterWidth * 1.5).rounded() }

    var body: some View {
        Group {
            if let snapshot, let airtime {
                HStack(alignment: .top, spacing: 14) {
                    PosterTile(poster: poster)
                        .frame(width: posterWidth, height: posterHeight)
                    VStack(alignment: .leading, spacing: 0) {
                        Header(title: title, status: status(at: airtime))
                        Spacer(minLength: 4)
                        Text(airtime, format: .dateTime.hour().minute())
                            .font(.title2.weight(.semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if let display = snapshot.progressDisplay {
                            EpisodeLine(display: display, strings: strings)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(minHeight: posterHeight)
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                    Text(fallbackBody)
                        .font(.subheadline)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(16)
        // Past this size the fixed poster column cannot hold the text.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .fixedSize(horizontal: false, vertical: true)
        .environment(\.locale, locale)
    }

    private func status(at airtime: Date) -> Text {
        if let number {
            let label = number.compactLabel(bundle: strings)
            if now < airtime { return Text("\(label) airs soon", bundle: strings) }
            if now < airtime.addingTimeInterval(30 * 60) { return Text("\(label) is airing now", bundle: strings) }
            return Text("\(label) aired", bundle: strings)
        }
        if now < airtime { return Text("New episode airs soon", bundle: strings) }
        if now < airtime.addingTimeInterval(30 * 60) { return Text("New episode is airing now", bundle: strings) }
        return Text("New episode aired", bundle: strings)
    }

    private struct Header: View {
        let title: String
        let status: Text

        var body: some View {
            VStack(alignment: .leading, spacing: 1) {
                // The system notification platter sets its title in 15 pt semibold.
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                status
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private struct PosterTile: View {
        let poster: UIImage?

        var body: some View {
            Rectangle()
                .fill(.quaternary)
                .overlay {
                    if let poster {
                        Image(uiImage: poster)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image(systemName: "tv")
                            .font(.title3)
                            .foregroundStyle(.tertiary)
                    }
                }
                .clipShape(.rect(cornerRadius: 8))
                .accessibilityHidden(true)
        }
    }

    /// Follows the Gallery caption: progress while watching, otherwise the episode total.
    private struct EpisodeLine: View {
        @Environment(\.locale) private var locale

        let display: EpisodeProgressDisplay
        let strings: Bundle

        var body: some View {
            switch display {
            case .progress(let watched, let episodeCount):
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Your progress", bundle: strings)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        count(watched: watched, episodeCount: episodeCount)
                            .fontWeight(.medium)
                    }
                    .font(.footnote)
                    .monospacedDigit()
                    .lineLimit(1)

                    if let episodeCount {
                        ProgressView(value: min(Double(watched) / Double(episodeCount), 1))
                            .accessibilityHidden(true)
                    }
                }
            case .total(let episodeCount):
                Text("\(episodeCount) episodes total", bundle: strings)
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }

        @ViewBuilder
        private func count(watched: Int, episodeCount: Int?) -> some View {
            if let episodeCount {
                let number = IntegerFormatStyle<Int>.number.locale(locale)
                Text(verbatim: "\(watched.formatted(number)) / \(episodeCount.formatted(number))")
            } else {
                Text("Episode \(watched)", bundle: strings)
            }
        }
    }
}
