//
//  AiringEpisodeNumber.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/18.
//

import SwiftUI

/// Keep the provider's pair intact. Only the presentation of TMDb season one depends on the library.
struct AiringEpisodeNumber: Equatable, Sendable {
    let season: Int
    let episode: Int
    let showsFirstSeason: Bool

    init?(season: Int?, episode: Int?, showsFirstSeason: Bool = true) {
        guard let season, let episode else { return nil }
        self.season = season
        self.episode = episode
        self.showsFirstSeason = showsFirstSeason
    }

    var code: String { "S\(season)E\(episode)" }

    private var episodeOnly: Bool { season == 1 && !showsFirstSeason }

    func label(bundle: Bundle = .main) -> Text {
        if episodeOnly { return Text("Episode \(episode)", bundle: bundle) }
        if season == 0 { return Text("Special \(episode)", bundle: bundle) }
        return Text("Season \(season) · Episode \(episode)", bundle: bundle)
    }

    func compactLabel(bundle: Bundle = .main) -> Text {
        Text(verbatim: code).accessibilityLabel(label(bundle: bundle))
    }

    /// English uses the compact form in lists. Chinese and Japanese prefer the localized form.
    var listLabel: Text {
        if episodeOnly || season == 0 || hasCompactFallback { return label() }
        return compactLabel()
    }

    var hasCompactFallback: Bool {
        !episodeOnly && season > 0 && ["ja", "zh-Hans"].contains(Bundle.main.preferredLocalizations.first ?? "")
    }
}
