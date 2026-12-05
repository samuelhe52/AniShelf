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
    let refresh: () async -> Void

    @State private var completionPrompt: AnimeEntryEpisodeProgressCompletionPrompt?
    @State private var validationModel: EntryDetailBroadcastModel?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { clock in
            let summary = progressSummary
            let aired = row.kind.isVerifiedAired(at: clock.date)
            let still = TMDbImage(path: row.episode?.stillPath, variant: .still)
            VStack(alignment: .leading, spacing: 17) {
                if !wide, let still {
                    AiringTimelineEpisodeStill(image: still)
                }
                AiringTimelineCardHeader(
                    entry: entry, episode: row.episode, progress: summary, aired: aired, wide: wide,
                    openEntry: openEntry
                )
                AiringTimelineCardTime(row: row, now: clock.date)
                if let episode = row.episode {
                    AiringTimelineEpisodeText(episode: episode, still: wide ? still : nil)
                }
                if case .expected(let evidence?) = row.kind {
                    Button("Find Exact Time", systemImage: "magnifyingglass") {
                        let model = EntryDetailBroadcastModel(
                            entryType: entry.type, tmdbID: entry.tmdbID, resolver: TVMazeResolver()
                        )
                        model.prepareForTitleValidation(evidence: evidence)
                        validationModel = model
                    }
                }
                if case .exact(let show, let time, _) = row.kind, time > clock.date {
                    AiringTimelineReminderToggle(
                        context: .init(
                            entryIdentity: entry.libraryIdentity,
                            displayTitle: entry.displayName,
                            seasonNumber: entry.type.seasonNumber,
                            resolvedShow: show
                        ),
                        seriesID: row.seriesID,
                        refresh: refresh
                    )
                }
                if aired, let episode = row.episode, let summary,
                    let action = AiringTimelineWatchedAction(
                        entryType: entry.type, episode: episode,
                        current: summary.watchedThroughEpisode, limit: summary.episodeCount
                    )
                {
                    watchedButton(action, season: episode.seasonNumber)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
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

    private var progressSummary: AnimeEntryEpisodeProgressSummary? {
        guard tracksProgress, let episode = row.episode,
            episode.seasonNumber > 0, episode.episodeNumber != nil,
            entry.type.seasonNumber.map({ $0 == episode.seasonNumber }) ?? true
        else { return nil }
        return entry.episodeProgressSummary(forSeason: episode.seasonNumber)
    }

    @ViewBuilder
    private func watchedButton(_ action: AiringTimelineWatchedAction, season: Int) -> some View {
        switch action {
        case .mark(let episode):
            Button(EntryDetailL10n.markAsWatched, systemImage: "checkmark") { commit(episode, season: season) }
        case .undo(let episode):
            Button(EntryDetailL10n.watched, systemImage: "checkmark.circle.fill") { commit(episode, season: season) }
                .accessibilityHint("Undo episode progress")
        case .watched:
            Label(EntryDetailL10n.watched, systemImage: "checkmark.circle.fill")
                .foregroundStyle(.secondary)
        }
    }

    private func commit(_ episode: Int, season: Int) {
        withAnimation(.default) {
            completionPrompt = entry.commitEpisodeProgress(seasonNumber: season, watchedThroughEpisode: episode)
        }
    }
}

fileprivate struct AiringTimelineCardHeader: View {
    let entry: AnimeEntry
    let episode: TMDbNextEpisodeSchedule?
    let progress: AnimeEntryEpisodeProgressSummary?
    let aired: Bool
    let wide: Bool
    let openEntry: () -> Void

    var body: some View {
        Button(action: openEntry) {
            HStack(spacing: 14) {
                AiringTimelinePoster(entry: entry, width: wide ? 76 : 58, height: wide ? 108 : 82)
                VStack(alignment: .leading, spacing: 5) {
                    Text(entry.parentSeriesEntry?.displayName ?? entry.displayName)
                        .font(wide ? .title2.bold() : .headline)
                        .multilineTextAlignment(.leading)
                    if let progress, let number = episode?.episodeNumber {
                        let watched = progress.watchedThroughEpisode
                        let behind = max(0, number - watched - (aired ? 0 : 1))
                        Group {
                            switch (watched, behind) {
                            case (0, 0): Text("Not started")
                            case (0, _): Text("Not started · \(behind) behind")
                            case (_, 0): Text("Watched through \(watched)")
                            default: Text("Watched through \(watched) · \(behind) behind")
                            }
                        }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }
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

fileprivate struct AiringTimelineCardTime: View {
    let row: AiringTimelineRow
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            switch row.kind {
            case .exact(_, let time, let assessment):
                AiringTimelineExactTimeHeadline(time: time)
                    .font(.title3.weight(.semibold))
                let relative = relativeTime(time)
                let date = time.formatted(.dateTime.weekday(.abbreviated).month().day())
                Text("\(relative) · \(date)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if case .disagrees(_, let tmdbDate) = assessment, let date = tmdbDate.date(in: calendar) {
                    let formatted = date.formatted(.dateTime.month(.abbreviated).day())
                    Text("Time may be wrong · TMDb lists \(formatted)")
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                }
            case .expected:
                Text(row.day, format: .dateTime.weekday(.wide).month().day())
                    .font(.title3.weight(.semibold))
                Text("Expected").font(.subheadline).foregroundStyle(.secondary)
            case .aired:
                let relative = relativeTime(row.day)
                Text("Aired \(relative)").font(.title3.weight(.semibold))
                Text(row.day, format: .dateTime.weekday(.abbreviated).month().day())
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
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

fileprivate struct AiringTimelineExactTimeHeadline: View {
    let time: Date

    var body: some View {
        let calendar = Calendar.autoupdatingCurrent
        let clock = time.formatted(date: .omitted, time: .shortened)
        if calendar.isDateInToday(time) {
            if calendar.component(.hour, from: time) >= 18 {
                Text("Tonight \(clock)")
            } else {
                Text("Today \(clock)")
            }
        } else if calendar.isDateInTomorrow(time) {
            Text("Tomorrow \(clock)")
        } else {
            Text(time, format: .dateTime.weekday(.wide).hour().minute())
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
            .clipShape(.rect(cornerRadius: 8))
            .accessibilityHidden(true)
    }
}

fileprivate struct AiringTimelineEpisodeText: View {
    let episode: TMDbNextEpisodeSchedule
    let still: TMDbImage?
    @State private var expandsSynopsis = false

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            if let still {
                AiringTimelineEpisodeStill(image: still)
                    .frame(width: 168)
            }
            episodeDescription
        }
    }

    private var episodeDescription: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let number = episode.episodeNumber {
                if let name = episode.name {
                    Text("Episode \(number) · \(name)").font(.headline)
                } else {
                    Text("Episode \(number)").font(.headline)
                }
            }
            if let overview = episode.overview {
                Button {
                    withAnimation(.snappy) { expandsSynopsis.toggle() }
                } label: {
                    Text(overview)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(expandsSynopsis ? nil : 2)
                }
                .buttonStyle(.plain)
                .accessibilityHint(expandsSynopsis ? "Collapses synopsis" : "Expands synopsis")
            }
        }
    }
}

fileprivate struct AiringTimelineReminderToggle: View {
    let context: EntryDetailAiringReminderContext
    let seriesID: Int
    let refresh: () async -> Void

    private let coordinator = AiringReminderCoordinator.shared
    @State private var isUpdating = false
    @State private var message: LocalizedStringResource?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Toggle(
                EntryDetailL10n.airingReminders,
                isOn: Binding(
                    get: { coordinator.snapshot.subscription(for: context.entryIdentity.rawID) != nil },
                    set: { enabled in Task { await setReminder(enabled) } }
                )
            )
            .toggleStyle(.switch)
            .disabled(coordinator.isRefreshing || isUpdating)

            if let message {
                Text(message).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func setReminder(_ enabled: Bool) async {
        guard !isUpdating else { return }
        isUpdating = true
        defer { isUpdating = false }
        message = nil
        if enabled {
            if let savedShowID = await TVMazeConfirmedMappingStore.shared.showID(forTMDbSeriesID: seriesID),
                savedShowID != context.resolvedShow?.id
            {
                await refresh()
                return
            }
            switch await context.enable() {
            case .enabled: break
            case .denied: message = EntryDetailL10n.notificationsDisabled
            case nil: message = "Couldn’t Set Reminder"
            }
        } else {
            await context.disable()
        }
    }
}
