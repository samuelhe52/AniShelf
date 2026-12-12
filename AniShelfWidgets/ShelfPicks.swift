//
//  ShelfPicks.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/12.
//

import SwiftUI
import WidgetKit

struct ShelfPicks: View {
    let picks: [FromYourShelfSnapshot.Pick]
    let presentation: WidgetEntryPresentation
    @Environment(\.widgetContentMargins) private var margins
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.showsWidgetContainerBackground) private var showsContainerBackground
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.redactionReasons) private var redaction

    var body: some View {
        VStack(spacing: 1) {
            ForEach(picks) { pick in
                let overlay =
                    !textSize.isAccessibilitySize && renderingMode == .fullColor
                    && showsContainerBackground && redaction.isEmpty && (pick.backdrop ?? pick.poster) != nil
                label(for: pick, overArtwork: overlay)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: overlay ? .bottomLeading : .leading)
                    .accessibilityElement(children: .combine)
                    .widgetRowLink(to: .entry(pick.id), enabled: presentation.isLive)
                    .background {
                        if overlay {
                            GeometryReader { bounds in
                                scene(for: pick, size: bounds.size)
                            }
                        }
                    }
            }
        }
        .privacySensitive()
    }

    @ViewBuilder
    private func label(for pick: FromYourShelfSnapshot.Pick, overArtwork: Bool) -> some View {
        if textSize.isAccessibilitySize {
            ShelfTitle(pick: pick, font: .headline, lines: 2, showsSeason: false)
                .padding(.leading, margins.leading)
                .padding(.trailing, margins.trailing)
        } else if overArtwork {
            ShelfTitleWithMetadata(pick: pick, font: .callout, lines: 2, overArtwork: true)
                .padding(.leading, margins.leading)
                .padding(.trailing, margins.trailing)
                .padding(.bottom, pick.id == picks.last?.id ? margins.bottom : 12)
        } else {
            HStack(spacing: 0) {
                if redaction.isEmpty, let filename = pick.backdrop ?? pick.poster {
                    WidgetArtwork(
                        filename: filename, width: 68, height: 94,
                        isHero: true, fallbackFilename: pick.poster
                    )
                }
                ShelfTitleWithMetadata(pick: pick, font: .callout, lines: 2)
                    .padding(.leading, margins.leading)
            }
            .padding(.leading, margins.leading)
            .padding(.trailing, margins.trailing)
        }
    }

    private func scene(for pick: FromYourShelfSnapshot.Pick, size: CGSize) -> some View {
        ZStack {
            WidgetArtwork(
                filename: pick.backdrop ?? pick.poster, width: size.width, height: size.height, isHero: true,
                hasBottomCaption: true,
                roundedCorners: .none, fallbackFilename: pick.poster
            )
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.8), location: 0),
                    .init(color: .black.opacity(0.6), location: 0.35),
                    .init(color: .clear, location: 0.8)
                ], startPoint: .bottom, endPoint: .top
            )
            LinearGradient(
                colors: [.black.opacity(0.55), .clear], startPoint: .bottomLeading, endPoint: .trailing
            )
        }
    }
}
