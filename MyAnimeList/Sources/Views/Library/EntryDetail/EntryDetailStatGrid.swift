//
//  EntryDetailStatGrid.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/8/6.
//

import DataProvider
import SwiftUI

/// The stat card grid in entry detail.
///
/// Card behavior is selected by ``EntryDetailStatKind``, never by icon name or
/// array position.
struct EntryDetailStatGrid: View {
    @Environment(\.popupPanelStyle) private var panelStyle
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showingProductionCompanies = false

    let availableCards: [EntryDetailStatCard]
    let productionCompanies: [EntryDetailProductionCompanyCard]
    let entryType: AnimeType
    let showProductionCompanyInsteadOfRuntime: Bool
    let canJumpToEpisodes: Bool
    let onJumpToEpisodes: () -> Void

    var body: some View {
        switch panelStyle {
        case .glass:
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(cards) { card in
                    statCard(card)
                }
            }
        case .grouped:
            // A borderless metric strip, like the App Store header metrics, so the stats
            // read as a summary rather than another grouped box of rows.
            HStack(spacing: 0) {
                ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                    if index > 0 {
                        Divider()
                            .padding(.vertical, 6)
                    }
                    statCard(card)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 4)
        }
    }

    private var cards: [EntryDetailStatCard] {
        switch entryType {
        case .movie:
            return availableCards
        case .series, .season:
            break
        }

        guard
            availableCards.contains(where: { $0.kind == .runtime }),
            availableCards.contains(where: { $0.kind == .production })
        else { return availableCards }

        let hiddenKind: EntryDetailStatKind =
            showProductionCompanyInsteadOfRuntime ? .runtime : .production
        return availableCards.filter { $0.kind != hiddenKind }
    }

    private var columns: [GridItem] {
        Array(
            repeating: GridItem(.flexible(), spacing: 12, alignment: .top),
            count: typeSize.isAccessibilitySize ? 1 : min(max(cards.count, 1), 3)
        )
    }

    @ViewBuilder
    private func statCard(_ card: EntryDetailStatCard) -> some View {
        switch card.kind {
        case .episodes:
            episodesCard(card)
        case .production:
            productionCard(card)
        case .runtime, .tmdbScore:
            DetailStatCard(card: card)
        }
    }

    @ViewBuilder
    private func episodesCard(_ card: EntryDetailStatCard) -> some View {
        if canJumpToEpisodes {
            Button(action: onJumpToEpisodes) {
                DetailStatCard(card: card)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "\(card.value), \(String(localized: card.title))"))
            .accessibilityHint(Text(EntryDetailL10n.jumpsToEpisodesSection))
        } else {
            DetailStatCard(card: card)
        }
    }

    private func productionCard(_ card: EntryDetailStatCard) -> some View {
        Button {
            showingProductionCompanies = true
        } label: {
            DetailStatCard(card: card)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "\(card.value), \(String(localized: card.title))"))
        .accessibilityHint(Text(EntryDetailL10n.showsAllProductionCompanies))
        .popover(isPresented: $showingProductionCompanies) {
            EntryDetailProductionCompaniesPopover(companies: productionCompanies)
                .presentationCompactAdaptation(.popover)
        }
    }
}
