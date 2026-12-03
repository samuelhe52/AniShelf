//
//  EntryDetailEpisodeSections.swift
//  MyAnimeList
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/5/21.
//

import DataProvider
import Kingfisher
import SwiftUI

#if os(iOS)
    import UIKit
#endif


@MainActor
@Observable
final class SeriesSeasonEpisodeLoader {
    typealias FetchEpisodes = @Sendable (Int, Int, Language) async throws -> [AnimeEntryEpisodeSummaryDTO]

    private(set) var episodes: [EntryDetailEpisodeCard] = []
    private(set) var isLoading = false
    private(set) var loadFailed = false
    private(set) var loadedRequestKey: String?

    private let fetchEpisodes: FetchEpisodes
    private var loadGeneration = 0

    init(
        fetchEpisodes: @escaping FetchEpisodes = { seriesTMDbID, seasonNumber, language in
            #if DEBUG || LIBRARY_FIXTURES
                if let episodes = LibraryFixture.episodeSummaries(
                    seriesTMDbID: seriesTMDbID, seasonNumber: seasonNumber)
                {
                    return episodes
                }
            #endif
            return try await InfoFetcher().seasonEpisodeSummaries(
                parentSeriesID: seriesTMDbID,
                seasonNumber: seasonNumber,
                language: language
            )
        }
    ) {
        self.fetchEpisodes = fetchEpisodes
    }

    func load(
        requestKey: String,
        seriesTMDbID: Int,
        seasonNumber: Int,
        language: Language
    ) async {
        guard !Task.isCancelled, loadedRequestKey != requestKey else { return }

        loadGeneration += 1
        let generation = loadGeneration
        loadedRequestKey = nil
        episodes = []
        loadFailed = false
        isLoading = true

        do {
            let episodeDTOs = try await fetchEpisodes(seriesTMDbID, seasonNumber, language)
            guard loadGeneration == generation else { return }
            guard !Task.isCancelled else {
                isLoading = false
                return
            }

            episodes = episodeDTOs.map(SeriesSeasonEpisodeGroupView.episodeCard(from:))
            loadedRequestKey = requestKey
            loadFailed = false
            isLoading = false
        } catch {
            guard loadGeneration == generation else { return }
            if Task.isCancelled || Self.isCancellation(error) {
                isLoading = false
                return
            }
            loadFailed = true
            isLoading = false
        }
    }

    private static func isCancellation(_ error: Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }
}

struct SeriesSeasonEpisodeGroupView: View {
    let season: EntryDetailSeasonCard
    let entry: AnimeEntry?
    let seriesTMDbID: Int
    let language: Language
    let watchStatus: AnimeEntry.WatchStatus
    let episodeProgressSummary: AnimeEntryEpisodeProgressSummary?
    let sectionTitle: LocalizedStringResource?
    let sectionSystemImage: String?

    private let loadingAnimation: Animation = .easeInOut(duration: 0.25)
    private let initialRenderedEpisodeCount = 24
    private let renderedEpisodeBatchSize = 24

    @Environment(\.popupPanelStyle) private var panelStyle
    @State private var isExpanded: Bool
    @State private var episodeLoader = SeriesSeasonEpisodeLoader()
    @State private var renderedEpisodeCount = 24

    init(
        season: EntryDetailSeasonCard,
        entry: AnimeEntry? = nil,
        seriesTMDbID: Int,
        language: Language,
        watchStatus: AnimeEntry.WatchStatus,
        episodeProgressSummary: AnimeEntryEpisodeProgressSummary? = nil,
        collapseByDefault: Bool = false,
        sectionTitle: LocalizedStringResource? = nil,
        sectionSystemImage: String? = nil
    ) {
        self.season = season
        self.entry = entry
        self.seriesTMDbID = seriesTMDbID
        self.language = language
        self.watchStatus = watchStatus
        self.episodeProgressSummary = episodeProgressSummary
        self.sectionTitle = sectionTitle
        self.sectionSystemImage = sectionSystemImage
        _isExpanded = State(initialValue: !collapseByDefault && season.seasonNumber != 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let sectionTitle {
                HStack(spacing: 8) {
                    if let sectionSystemImage {
                        Image(systemName: sectionSystemImage)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    Text(sectionTitle)
                        .font(panelStyle.titleFont)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button {
                withAnimation(loadingAnimation) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .frame(width: 12)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(season.title)
                            .font(.headline.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)

                        if season.title != season.subtitle {
                            Text(season.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                episodeListContent
                    .task(id: episodesRequestKey) {
                        await loadEpisodesIfNeeded()
                    }
            }
        }
        .padding(panelStyle.contentPadding)
        .popupGlassPanel(cornerRadius: 24)
        .clipShape(RoundedRectangle(cornerRadius: panelStyle == .grouped ? 10 : 24, style: .continuous))
        .animation(loadingAnimation, value: episodeLoader.isLoading)
        .animation(loadingAnimation, value: episodeLoader.loadFailed)
        .animation(loadingAnimation, value: isExpanded)
    }

    @ViewBuilder
    private var episodeListContent: some View {
        if episodeLoader.episodes.isEmpty, episodeLoader.isLoading {
            ProgressView()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
                .transition(.opacity)
        } else if episodeLoader.episodes.isEmpty, episodeLoader.loadFailed {
            ContentUnavailableView(
                String(localized: EntryDetailL10n.couldNotLoadDetails),
                systemImage: "wifi.exclamationmark"
            )
            .frame(maxWidth: .infinity)
            .transition(.opacity)
        } else if episodeLoader.episodes.isEmpty,
            episodeLoader.loadedRequestKey == episodesRequestKey
        {
            ContentUnavailableView(
                String(localized: EntryDetailL10n.noEpisodesAvailable),
                systemImage: "list.bullet.rectangle"
            )
            .frame(maxWidth: .infinity)
            .transition(.opacity)
        } else {
            LazyVStack(spacing: 10) {
                ForEach(renderedEpisodes) { episode in
                    EpisodeRowView(
                        card: episode,
                        previewContext: .init(
                            seriesTMDbID: seriesTMDbID,
                            seasonNumber: season.seasonNumber,
                            language: language
                        ),
                        isWatched: EntryDetailEpisodePresentation.isEpisodeWatched(
                            episode.episodeNumber,
                            inSeason: season.seasonNumber,
                            watchStatus: watchStatus,
                            summary: episodeProgressSummary
                        ),
                        entry: entry
                    )
                }

                if renderedEpisodeCount < episodeLoader.episodes.count {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .onAppear {
                            renderMoreEpisodes()
                        }
                }
            }
            .transition(.opacity)
        }
    }

    private var renderedEpisodes: ArraySlice<EntryDetailEpisodeCard> {
        episodeLoader.episodes.prefix(renderedEpisodeCount)
    }

    private var episodesRequestKey: String {
        "\(seriesTMDbID)-\(season.id)-\(language.rawValue)"
    }

    private func loadEpisodesIfNeeded() async {
        let requestKey = episodesRequestKey
        renderedEpisodeCount = initialRenderedEpisodeCount
        await episodeLoader.load(
            requestKey: requestKey,
            seriesTMDbID: seriesTMDbID,
            seasonNumber: season.seasonNumber,
            language: language
        )
        guard episodeLoader.loadedRequestKey == requestKey else { return }
        renderedEpisodeCount = min(initialRenderedEpisodeCount, episodeLoader.episodes.count)
    }

    static func episodeCard(from dto: AnimeEntryEpisodeSummaryDTO) -> EntryDetailEpisodeCard {
        EntryDetailEpisodeCard(
            id: dto.id,
            episodeNumber: dto.episodeNumber,
            title: "\(dto.episodeNumber). \(dto.title)",
            subtitle: dto.airDate?.formatted(date: .abbreviated, time: .omitted)
                ?? String(localized: EntryDetailL10n.episode),
            stillImage: dto.resolvedStillImage,
            name: dto.title,
            overview: dto.overview?.trimmingCharacters(in: .whitespacesAndNewlines),
            airDate: dto.airDate
        )
    }

    private func renderMoreEpisodes() {
        guard renderedEpisodeCount < episodeLoader.episodes.count else { return }
        renderedEpisodeCount = min(
            renderedEpisodeCount + renderedEpisodeBatchSize,
            episodeLoader.episodes.count
        )
    }
}

struct EpisodePreviewCard: View {
    let card: EntryDetailEpisodeCard
    let context: EpisodePreviewContext
    var entry: AnimeEntry? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(EntryDetailSession.self) private var session: EntryDetailSession?
    @State private var previewModel = EpisodePreviewViewModel()
    @State private var translation: AiringTimelineTranslationModel?
    @State private var noteDraft: String
    @State private var showsCredits = false
    @State private var availableWidth: CGFloat = 0

    init(card: EntryDetailEpisodeCard, context: EpisodePreviewContext, entry: AnimeEntry? = nil) {
        self.card = card
        self.context = context
        self.entry = entry
        let anchor = EpisodeNoteAnchor(
            seasonNumber: context.seasonNumber,
            episodeNumber: card.episodeNumber
        )
        _noteDraft = State(initialValue: entry?.episodeNote(at: anchor)?.text ?? "")
    }

    var body: some View {
        Group {
            #if os(iOS)
                iOSBody
            #else
                macBody
            #endif
        }
        .task(id: taskID) {
            await previewModel.load(
                card: card,
                context: context,
                originalLanguage: entry?.originalLanguageCode.flatMap(Language.init(rawValue:))
            )
            rebuildTranslationModel()
        }
        .onDisappear {
            saveNoteIfNeeded()
        }
    }

    #if os(iOS)
        /// The top bar lives in the scroll view's safe area, so the episode card slides
        /// under it and iOS supplies the progressive top-edge blur while scrolling.
        private var iOSBody: some View {
            ScrollView {
                scrollContent
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollEdgeEffectHidden(true, for: .bottom)
            .safeAreaBar(edge: .top, spacing: 0) {
                topBar
                    .padding(.horizontal, 16)
                    .padding(.top, 22)
                    .padding(.bottom, 16)
                    .frame(maxWidth: 620)
                    .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(widthReader)
        }
    #else
        private var macBody: some View {
            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 16)
                    .frame(maxWidth: 620)
                    .frame(maxWidth: .infinity)

                ScrollView {
                    scrollContent
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(widthReader)
        }
    #endif

    private var topBar: some View {
        HStack(alignment: .center, spacing: 12) {
            Spacer(minLength: 12)

            Button {
                saveNoteIfNeeded()
                dismiss()
            } label: {
                Text("Done")
                    .font(.subheadline.weight(.semibold))
                    .frame(
                        width: usesWideLayout ? 88 : 64,
                        height: usesWideLayout ? 46 : 36
                    )
            }
            .buttonStyle(.glass)
            .tint(.primary)
        }
        .overlay {
            Text("Episode Details")
                .font(.headline)
                .allowsHitTesting(false)
        }
    }

    private var scrollContent: some View {
        VStack(alignment: .leading, spacing: 22) {
            episodeCard
            notesSection
            creditsSection
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 28)
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Rich episode card

    private var usesWideLayout: Bool {
        #if os(iOS)
            UIDevice.current.userInterfaceIdiom == .pad && horizontalSizeClass == .regular
        #else
            availableWidth >= 560
        #endif
    }

    private var widthReader: some View {
        GeometryReader { proxy in
            Color.clear
                .onAppear { availableWidth = proxy.size.width }
                .onChange(of: proxy.size.width) { _, width in
                    availableWidth = width
                }
        }
    }

    private var episodeCard: some View {
        Group {
            if usesWideLayout {
                wideEpisodeCard
            } else {
                compactEpisodeCard
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .popupGlassPanel(cornerRadius: 20)
    }

    private var compactEpisodeCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            stillHero
            VStack(alignment: .leading, spacing: 12) {
                headerContent
                overviewText
            }
            .padding(20)
        }
    }

    private var wideEpisodeCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 18) {
                stillHero
                    .frame(width: 260)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                headerContent
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            overviewText
        }
        .padding(16)
    }

    private var headerContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(format: String(localized: "Episode %lld"), Int64(card.episodeNumber)))
                .font(.caption.weight(.bold))
                .foregroundStyle(.orange)

            Text(displayTitle)
                .font(.title2.weight(.bold))
                .fixedSize(horizontal: false, vertical: true)

            if let entry, displayTitle != entry.displayName {
                Text(entry.displayName)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            HStack(spacing: 7) {
                Image(systemName: "clock")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.orange)
                Text(airDateText)
                    .font(.headline)
                    .foregroundStyle(.orange)
                Text("·")
                    .foregroundStyle(.tertiary)
                Text(String(format: "S%02dE%02d", context.seasonNumber, card.episodeNumber))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            translationControl
        }
    }

    private var overviewText: some View {
        Text(displayOverview)
            .font(.body)
            .foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var stillHero: some View {
        Color.clear
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .overlay {
                if let image = previewModel.stillImage {
                    KFImageView(image: image, diskCacheExpiration: .transient)
                        .scaledToFill()
                } else {
                    ZStack {
                        Color.secondary.opacity(0.13)
                        Image(systemName: "photo")
                            .font(.title2.weight(.light))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .clipped()
    }

    // MARK: - Translation

    @ViewBuilder
    private var translationControl: some View {
        if let translation, translation.needsTranslation {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    if translation.isTranslating {
                        ProgressView()
                            .controlSize(.small)
                        Text("Translating…")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    } else if translation.hasTranslation {
                        Label("AI Translated", systemImage: "checkmark.seal.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)
                        Button("Translate Again") {
                            Task { await translation.translate(force: true) }
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.borderless)
                    } else {
                        Button {
                            Task { await translation.translate() }
                        } label: {
                            Label("Translate Episode", systemImage: "translate")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.borderless)
                    }
                    Spacer(minLength: 0)
                }

                if let source = translation.sourceLanguageName, !translation.hasTranslation {
                    Text("Original")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    + Text(" ")
                    + Text(source)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                if let error = translation.errorMessage {
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - Staff and guest cast, outside the glass card

    @ViewBuilder
    private var creditsSection: some View {
        if !previewModel.staffRows.isEmpty || !previewModel.guestRows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    withAnimation(.snappy) {
                        showsCredits.toggle()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text("Production Staff & Guest Cast")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Image(systemName: showsCredits ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showsCredits {
                    VStack(alignment: .leading, spacing: 18) {
                        staffSection
                        guestSection
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
    }

    @ViewBuilder
    private var staffSection: some View {
        if !previewModel.staffRows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(EntryDetailL10n.staff)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 4) {
                    ForEach(previewModel.staffRows) { row in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(row.role)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                            Text(row.names)
                                .font(.caption)
                                .foregroundStyle(.secondary.opacity(0.9))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var guestSection: some View {
        if !previewModel.guestRows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Guest Cast")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 4) {
                    ForEach(previewModel.guestRows) { row in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(row.name)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let character = row.character {
                                Text(character)
                                    .font(.caption)
                                    .foregroundStyle(.secondary.opacity(0.75))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    // MARK: - Notes

    @ViewBuilder
    private var notesSection: some View {
        if let entry, entry.supportsEpisodeNotes {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(EntryDetailL10n.notes)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    EpisodeBookmarkToggle(
                        isOn: entry.episodeBookmarkBinding(at: anchor, recordingIn: session)
                    )
                }

                PlaceholderTextEditor(
                    text: $noteDraft,
                    placeholder: "Write an episode note…"
                )
                .frame(minHeight: 112)
                .padding(10)
                .background(
                    Color.secondary.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
            }
        }
    }

    // MARK: - Helpers

    private var anchor: EpisodeNoteAnchor {
        EpisodeNoteAnchor(
            seasonNumber: context.seasonNumber,
            episodeNumber: card.episodeNumber
        )
    }

    private var displayTitle: String {
        let transformed = translation?.resolvedTitle
        if let transformed, !transformed.isEmpty { return transformed }
        if !previewModel.titleText.isEmpty { return previewModel.titleText }
        return card.name.isEmpty ? card.title : card.name
    }

    private var displayOverview: String {
        translation?.resolvedOverview ?? previewModel.overviewText
    }

    private var airDateText: String {
        if let airDate = card.airDate {
            return airDate.formatted(.dateTime.month().day().weekday(.abbreviated))
        }
        return card.subtitle
    }

    private var taskID: String {
        "\(context.seriesTMDbID)-\(context.seasonNumber)-\(card.episodeNumber)-\(context.language.rawValue)"
    }

    private func rebuildTranslationModel() {
        guard let entry, !previewModel.overviewText.isEmpty else {
            translation = nil
            return
        }
        let content = AiringTimelineContent(
            title: previewModel.titleText.nilIfEmpty,
            overview: previewModel.overviewText.nilIfEmpty,
            stillPath: nil,
            languageCode: previewModel.titleLanguageCode
                ?? previewModel.overviewLanguageCode
                ?? context.language.rawValue,
            titleLanguageCode: previewModel.titleLanguageCode,
            overviewLanguageCode: previewModel.overviewLanguageCode
        )
        let item = AiringTimelineItem(
            id: "preview-\(entry.libraryIdentity.rawID)-\(context.seasonNumber)-\(card.episodeNumber)",
            entry: entry,
            identity: entry.libraryIdentity,
            displayTitle: entry.displayName,
            seasonNumber: context.seasonNumber,
            episodeNumber: card.episodeNumber,
            airDate: card.airDate ?? .now,
            source: .tvMaze,
            content: content,
            show: nil,
            isHistory: (card.airDate ?? .now) < .now
        )
        translation = AiringTimelineTranslationModel(
            item: item,
            targetLanguage: context.language
        )
    }

    private func saveNoteIfNeeded() {
        guard let entry, entry.supportsEpisodeNotes else { return }
        let anchor = EpisodeNoteAnchor(
            seasonNumber: context.seasonNumber,
            episodeNumber: card.episodeNumber
        )
        let saved = entry.episodeNote(at: anchor)?.text ?? ""
        guard noteDraft != saved else { return }
        _ = entry.updateEpisodeNote(at: anchor, text: noteDraft, recordingIn: session)
    }
}
