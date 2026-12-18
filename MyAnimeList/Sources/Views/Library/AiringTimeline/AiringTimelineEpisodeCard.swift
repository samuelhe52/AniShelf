//
//  AiringTimelineEpisodeCard.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/5.
//

import DataProvider
import SwiftUI

struct AiringTimelineEpisodeCard: View {
    @AppStorage(.episodeProgressTrackingEnabled) private var tracksProgress = false
    let row: AiringTimelineRow
    let entry: AnimeEntry
    let wide: Bool
    let openEntry: () -> Void
    /// Refetches the row's show, after its match is confirmed.
    let refresh: () async -> Void

    private let airingReminders = AiringReminderCoordinator.shared
    @State private var completionPrompt: AnimeEntryEpisodeProgressCompletionPrompt?
    @State private var progressTick = false
    @State private var seasonCompleted = false
    @State private var validationModel: EntryDetailBroadcastModel?
    @State private var editingReminder: AiringReminderSubscription?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { clock in
            let summary = progressSummary
            let aired = row.kind.isVerifiedAired(at: clock.date)
            let still = TMDbImage(path: row.episode?.stillPath, variant: .still)
            #if os(macOS)
                // The library inspector's layout: a header with the poster and actions, then
                // grouped boxes.
                VStack(alignment: .leading, spacing: 12) {
                    if let still {
                        AiringTimelineEpisodeStill(image: still)
                    }
                    AiringTimelineMacHeader(
                        entry: entry, episode: row.episode, number: row.airingNumber(for: entry), progress: summary,
                        aired: aired,
                        showsPoster: still == nil, openEntry: openEntry
                    ) {
                        if let action = watchedAction(aired: aired, progress: summary),
                            let season = row.episode?.seasonNumber
                        {
                            watchedButton(action, season: season)
                        }
                    }
                    .padding(.bottom, 4)
                    scheduleCard(now: clock.date, aired: aired, progress: summary)
                    overviewCard
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            #else
                VStack(alignment: .leading, spacing: 16) {
                    // The still leads when TMDb has one; the poster then stays out of the way.
                    if let still {
                        AiringTimelineEpisodeStill(image: still)
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        AiringTimelineCardSeriesRow(
                            entry: entry, episode: row.episode, progress: summary, aired: aired,
                            showsPoster: still == nil, openEntry: openEntry
                        )
                        if let episode = row.episode {
                            AiringTimelineEpisodeHeading(
                                episode: episode, number: row.airingNumber(for: entry), wide: wide)
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.bottom, 4)
                    scheduleCard(now: clock.date, aired: aired, progress: summary)
                    overviewCard
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            #endif
        }
        .sensoryFeedback(.selection, trigger: progressTick)
        .sensoryFeedback(.success, trigger: seasonCompleted)
        .sheet(
            isPresented: Binding(
                get: { validationModel != nil },
                set: { if !$0 { validationModel = nil } }
            )
        ) {
            if let validationModel {
                EntryDetailBroadcastValidationSheet(
                    model: validationModel,
                    searchTitle: entry.broadcastTitleFallbackName,
                    displayTitle: entry.displayName,
                    onConfirmed: { Task { await refresh() } }
                )
                .presentationBackground(Color.platformSystemGroupedBackground)
                .macSheetFrame(width: 600, height: 620)
            }
        }
        .sheet(item: $editingReminder) { subscription in
            #if os(macOS)
                MacAiringReminderTimingSheet(
                    subscription: subscription, defaultTiming: airingReminders.snapshot.defaultTiming
                )
            #else
                AiringReminderTimingSheet(
                    subscription: subscription, defaultTiming: airingReminders.snapshot.defaultTiming
                )
            #endif
        }
        .alert(
            EntryDetailL10n.markAsWatchedPromptTitle,
            isPresented: Binding(
                get: { completionPrompt != nil },
                set: { if !$0 { completionPrompt = nil } }
            ),
            presenting: completionPrompt
        ) { _ in
            Button(EntryDetailL10n.markAsWatched) { _ = entry.updateWatchStatus(.watched) }
            Button(EntryDetailL10n.notNow, role: .cancel) {}
        } message: { prompt in
            Text(prompt.localizedMessage)
        }
    }

    @ViewBuilder
    private var overviewCard: some View {
        if let overview = row.episode?.overview {
            // Set as the entry page's Overview card.
            PopupSectionCard(EntryDetailL10n.overview, systemImage: "text.alignleft") {
                Text(overview)
                    .font(.body)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func watchedAction(
        aired: Bool, progress: AnimeEntryEpisodeProgressSummary?
    ) -> AiringTimelineWatchedAction? {
        guard aired, let episode = row.episode, let progress else { return nil }
        return AiringTimelineWatchedAction(
            entryType: entry.type, episode: episode,
            current: progress.watchedThroughEpisode, limit: progress.episodeCount
        )
    }

    /// When the episode airs and the show's reminder: one card, as the entry page's tracking
    /// card. On iOS it also holds the episode's progress, which the Mac header holds.
    private func scheduleCard(
        now: Date, aired: Bool, progress: AnimeEntryEpisodeProgressSummary?
    ) -> some View {
        let show: TVMazeShow? =
            if case .exact(let show, _, _) = row.kind { show } else { nil }
        let hasReminder = airingReminders.snapshot.subscription(for: entry.libraryIdentity.rawID) != nil
        let findsExactTime: (() -> Void)? =
            if case .expected(let evidence?) = row.kind {
                {
                    let model = EntryDetailBroadcastModel(
                        entryType: entry.type, tmdbID: entry.tmdbID, resolver: TVMazeResolver()
                    )
                    model.prepareForTitleValidation(evidence: evidence)
                    validationModel = model
                }
            } else { nil }

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                AiringTimelineCardIcon(systemImage: "clock")
                AiringTimelineCardTime(row: row, now: now, findExactTime: findsExactTime)
                Spacer(minLength: 0)
            }
            .padding(.vertical, AiringTimelineCardMetrics.rowPadding)

            // A reminder belongs to the show, so aired episodes offer it too.
            if show != nil || hasReminder {
                Divider().padding(.leading, 32)
                AiringTimelineReminderRow(
                    context: .init(
                        entryIdentity: entry.libraryIdentity,
                        displayTitle: entry.displayName,
                        seasonNumber: entry.type.seasonNumber,
                        resolvedShow: show
                    ),
                    onPresentTiming: { editingReminder = $0 }
                )
            }

            #if os(iOS)
                if let watchedAction = watchedAction(aired: aired, progress: progress),
                    let season = row.episode?.seasonNumber
                {
                    watchedButton(watchedAction, season: season)
                        .padding(.top, 4)
                        .padding(.bottom, 18)
                }
            #endif
        }
        .padding(.horizontal, AiringTimelineCardMetrics.boxPadding)
        .popupGlassPanel(cornerRadius: 24)
    }

    private var progressSummary: AnimeEntryEpisodeProgressSummary? {
        guard tracksProgress, let episode = row.episode,
            episode.seasonNumber > 0, episode.episodeNumber != nil,
            entry.type.seasonNumber.map({ $0 == episode.seasonNumber }) ?? true
        else { return nil }
        return entry.episodeProgressSummary(forSeason: episode.seasonNumber)
    }

    /// Progress already says when a later episode is watched, so that case draws no button.
    @ViewBuilder
    private func watchedButton(_ action: AiringTimelineWatchedAction, season: Int) -> some View {
        switch action {
        case .mark(let episode):
            Button {
                commit(episode, season: season)
            } label: {
                AiringTimelineWatchedLabel(title: EntryDetailL10n.markAsWatched, systemImage: "checkmark")
            }
            .airingTimelineWatchedButtonStyle()
        case .undo(let episode):
            Button {
                commit(episode, season: season)
            } label: {
                AiringTimelineWatchedLabel(title: EntryDetailL10n.watched, systemImage: "checkmark.circle.fill")
            }
            .airingTimelineWatchedButtonStyle()
            .accessibilityHint("Undo episode progress")
        case .watched:
            EmptyView()
        }
    }

    private func commit(_ episode: Int, season: Int) {
        withAnimation(.default) {
            guard let commit = entry.commitEpisodeProgress(seasonNumber: season, watchedThroughEpisode: episode)
            else { return }
            if commit.completedSeason {
                seasonCompleted.toggle()
            } else {
                progressTick.toggle()
            }
            completionPrompt = commit.prompt
        }
    }
}

/// iOS sizes match the entry page's cards; the Mac's match its inspector's grouped boxes.
fileprivate enum AiringTimelineCardMetrics {
    #if os(macOS)
        static let boxPadding: CGFloat = 12
        static let rowPadding: CGFloat = 8
    #else
        static let boxPadding: CGFloat = 18
        static let rowPadding: CGFloat = 14
    #endif
}

fileprivate struct AiringTimelineWatchedLabel: View {
    let title: LocalizedStringResource
    let systemImage: String

    var body: some View {
        #if os(macOS)
            // A standard push button; the tint marks the glyph, as a bordered button's tint
            // fills its bezel only while the window is key.
            Label {
                Text(title)
            } icon: {
                Image(systemName: systemImage).foregroundStyle(.tint)
            }
        #else
            Label(title, systemImage: systemImage)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 46)
                .contentShape(.rect)
        #endif
    }
}

extension View {
    fileprivate func airingTimelineWatchedButtonStyle() -> some View {
        #if os(macOS)
            buttonStyle(.bordered).controlSize(.large)
        #else
            buttonStyle(EntryEpisodeProgressButtonStyle(tint: .accentColor))
        #endif
    }
}

fileprivate struct AiringTimelineCardIcon: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.body.weight(.medium))
            .foregroundStyle(.secondary)
            .frame(width: 20)
            .accessibilityHidden(true)
    }
}

#if os(iOS)
    /// The show this episode belongs to, and the user's progress. It opens the library entry.
    fileprivate struct AiringTimelineCardSeriesRow: View {
        let entry: AnimeEntry
        let episode: TMDbNextEpisodeSchedule?
        let progress: AnimeEntryEpisodeProgressSummary?
        let aired: Bool
        let showsPoster: Bool
        let openEntry: () -> Void

        var body: some View {
            Button(action: openEntry) {
                HStack(spacing: 12) {
                    if showsPoster {
                        AiringTimelinePoster(entry: entry, width: 44, height: 62)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.parentSeriesEntry?.displayName ?? entry.displayName)
                            .font(.subheadline.weight(.semibold))
                            .multilineTextAlignment(.leading)
                        AiringTimelineProgressText(episode: episode, progress: progress, aired: aired)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens library entry")
        }
    }
#endif

/// How far the user is, and how far behind this episode.
fileprivate struct AiringTimelineProgressText: View {
    let episode: TMDbNextEpisodeSchedule?
    let progress: AnimeEntryEpisodeProgressSummary?
    let aired: Bool

    var body: some View {
        if let progress, let number = episode?.episodeNumber {
            let watched = progress.watchedThroughEpisode
            // Before this episode airs, the card cannot tell whether the one before it has.
            let behind = aired ? max(0, number - watched) : 0
            switch (watched, behind) {
            case (0, 0): Text("Not started")
            case (0, _): Text("Not started · \(behind) behind")
            case (_, 0): Text("Watched through \(watched)")
            default: Text("Watched through \(watched) · \(behind) behind")
            }
        }
    }
}

#if os(macOS)
    /// The library inspector's header for an episode: the poster, the episode as the title,
    /// the show as a link to its library entry, the progress, and the actions.
    fileprivate struct AiringTimelineMacHeader<Actions: View>: View {
        let entry: AnimeEntry
        let episode: TMDbNextEpisodeSchedule?
        let number: AiringEpisodeNumber?
        let progress: AnimeEntryEpisodeProgressSummary?
        let aired: Bool
        let showsPoster: Bool
        let openEntry: () -> Void
        @ViewBuilder let actions: Actions

        private let posterSize = CGSize(width: 96, height: 144)

        var body: some View {
            HStack(alignment: .top, spacing: 14) {
                if showsPoster {
                    poster
                }
                VStack(alignment: .leading, spacing: 4) {
                    if let episode {
                        AiringTimelineEpisodeHeading(episode: episode, number: number, wide: false)
                            .textSelection(.enabled)
                    }
                    Button(action: openEntry) {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(entry.parentSeriesEntry?.displayName ?? entry.displayName)
                                .multilineTextAlignment(.leading)
                            Image(systemName: "chevron.forward")
                                .font(.caption.weight(.semibold))
                                .accessibilityHidden(true)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.tint)
                    .help("Show in Library")
                    .accessibilityHint("Opens library entry")
                    AiringTimelineProgressText(episode: episode, progress: progress, aired: aired)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    actions
                }
                .frame(maxWidth: .infinity, minHeight: showsPoster ? posterSize.height : nil, alignment: .topLeading)
            }
        }

        /// Styled as `MacEntryDetailHeader`'s.
        private var poster: some View {
            KFImageView(
                image: TMDbImage(path: entry.selectedPosterPath, variant: .posterThumbnail),
                diskCacheExpiration: .longTerm
            )
            .scaledToFill()
            .frame(width: posterSize.width, height: posterSize.height)
            .background(.fill.tertiary)
            .clipShape(.rect(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(.separator, lineWidth: 0.5)
            }
            .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
            .accessibilityHidden(true)
        }
    }
#endif

/// The episode is the subject of the card: its name is the largest text.
fileprivate struct AiringTimelineEpisodeHeading: View {
    let episode: TMDbNextEpisodeSchedule
    let number: AiringEpisodeNumber?
    let wide: Bool

    var body: some View {
        // TMDb names can run to several titles joined by slashes; title3 keeps them in a few lines.
        let titleFont: Font = wide ? .title2.bold() : .title3.bold()
        VStack(alignment: .leading, spacing: 3) {
            if let name = episode.meaningfulName {
                if let number {
                    number.label()
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                Text(name).font(titleFont)
            } else if let number {
                number.label().font(titleFont)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }


}

/// The reminder as a row that opens the entry page's reminder menu.
fileprivate struct AiringTimelineReminderRow: View {
    let context: EntryDetailAiringReminderContext
    let onPresentTiming: (AiringReminderSubscription) -> Void

    private let airingReminders = AiringReminderCoordinator.shared

    var body: some View {
        let subscription = airingReminders.snapshot.subscription(for: context.entryIdentity.rawID)
        Menu {
            EntryDetailAiringReminderMenuItems(context: context, onPresentTiming: onPresentTiming)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: subscription != nil ? "bell.badge.fill" : "bell")
                    .font(.body.weight(.medium))
                    .foregroundStyle(subscription != nil ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .frame(width: 20)
                    .accessibilityHidden(true)
                Text(EntryDetailL10n.notifications)
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Group {
                    if airingReminders.snapshot.authorizationStatus == .denied {
                        Text(EntryDetailL10n.notificationsDisabled)
                    } else if let subscription {
                        Text(subscription.timingLabel)
                    } else {
                        Text("Off")
                    }
                }
                .foregroundStyle(.secondary)
                .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, AiringTimelineCardMetrics.rowPadding)
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
    }
}

fileprivate struct AiringTimelineCardTime: View {
    let row: AiringTimelineRow
    let now: Date
    let findExactTime: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            switch row.kind {
            case .exact(_, let time, let assessment):
                let headline = AiringTimelineExactTimeHeadline(time: time, now: now)
                headline.font(.headline)
                let relative = relativeTime(time)
                if headline.showsDate {
                    Text(relative).font(.subheadline).foregroundStyle(.secondary)
                } else {
                    let date = time.formatted(.dateTime.weekday(.abbreviated).month().day())
                    Text("\(relative) · \(date)").font(.subheadline).foregroundStyle(.secondary)
                }
                if case .disagrees(_, let tmdbDate) = assessment, let date = tmdbDate.date(in: calendar) {
                    let formatted = date.formatted(.dateTime.month(.abbreviated).day())
                    Text("Time may be wrong · TMDb lists \(formatted)")
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                }
            case .expected:
                Text(row.day, format: .dateTime.weekday(.wide).month().day())
                    .font(.headline)
                Text("Expected").font(.subheadline).foregroundStyle(.secondary)
                if let findExactTime {
                    Button("Find Exact Time", action: findExactTime)
                        .font(.subheadline.weight(.medium))
                        .buttonStyle(.borderless)
                        .padding(.top, 6)
                }
            case .aired:
                Text(row.day, format: .dateTime.weekday(.wide).month().day())
                    .font(.headline)
                Text("Aired \(relativeTime(row.day))").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    private func relativeTime(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: now)
    }
}

/// Today, tonight and tomorrow by name, a weekday within the coming week, else the date.
fileprivate struct AiringTimelineExactTimeHeadline: View {
    let time: Date
    let now: Date

    private var calendar: Calendar { .autoupdatingCurrent }

    private var daysAway: Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: time)).day
            ?? 0
    }

    /// Whether the headline names the date, so the line below need not.
    var showsDate: Bool { !(0...6).contains(daysAway) }

    var body: some View {
        let clock = time.formatted(date: .omitted, time: .shortened)
        switch daysAway {
        case 0:
            if calendar.component(.hour, from: time) >= 18 {
                Text("Tonight \(clock)")
            } else {
                Text("Today \(clock)")
            }
        case 1:
            Text("Tomorrow \(clock)")
        case 2...6:
            Text(time, format: .dateTime.weekday(.wide).hour().minute())
        default:
            Text(time, format: .dateTime.weekday(.abbreviated).month().day().hour().minute())
        }
    }
}

fileprivate struct AiringTimelineEpisodeStill: View {
    let image: TMDbImage

    var body: some View {
        Color.clear
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .overlay {
                KFImageView(image: image, diskCacheExpiration: .transient)
                    .scaledToFill()
            }
            #if os(macOS)
                // As the grouped boxes below it.
                .clipShape(.rect(cornerRadius: 10))
            #else
                .clipShape(.rect(cornerRadius: 12))
            #endif
            .accessibilityHidden(true)
    }
}
