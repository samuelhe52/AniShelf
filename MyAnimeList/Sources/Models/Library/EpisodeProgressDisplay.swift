//
//  EpisodeProgressDisplay.swift
//  AniShelf
//
//  Created by Claude Code on behalf of Samuel He on 2026/12/4.
//

import Foundation

/// What an entry's episode line shows: watch progress, or the episode total.
///
/// The Gallery caption and the airing reminder card share this decision so they agree on when
/// progress appears. The airing reminder extension compiles this file too, so it holds only
/// numbers; each surface writes its own text.
enum EpisodeProgressDisplay: Equatable, Sendable {
    /// `episodeCount` is nil when the total is unknown or zero.
    case progress(watched: Int, episodeCount: Int?)
    case total(episodeCount: Int)

    /// - Parameter watched: Episodes watched across seasons, or 0 when progress must not show.
    init?(watched: Int, episodeCount: Int?) {
        if watched > 0 {
            self = .progress(watched: watched, episodeCount: episodeCount.flatMap { $0 > 0 ? $0 : nil })
        } else if let episodeCount {
            self = .total(episodeCount: episodeCount)
        } else {
            return nil
        }
    }
}
