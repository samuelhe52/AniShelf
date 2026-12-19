//
//  EntryDetailSupport.swift
//  MyAnimeList
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/4/4.
//

import DataProvider
import SwiftUI

enum EntryDetailL10n {
    static let loading: LocalizedStringResource = "Loading…"
    static let done: LocalizedStringResource = "Done"
    static let showDetail: LocalizedStringResource = "Show Detail"
    static let expandToViewDetails: LocalizedStringResource = "Expand to View Details"
    static let tabletopDetails: LocalizedStringResource = "Detail"
    static let expandToFullScreen: LocalizedStringResource = "Expand to Full Screen"
    static let exitFullScreen: LocalizedStringResource = "Exit Full Screen"
    static let cancel: LocalizedStringResource = "Cancel"
    static let notNow: LocalizedStringResource = "Not Now"
    static let discard: LocalizedStringResource = "Discard"
    static let discardChanges: LocalizedStringResource = "Discard Changes"
    static let keepEditing: LocalizedStringResource = "Keep Editing"
    static let discardChangesMessage: LocalizedStringResource =
        "Your changes to this entry haven’t been saved."
    static let changePoster: LocalizedStringResource = "Change Poster"
    static let overview: LocalizedStringResource = "Overview"
    static let tracking: LocalizedStringResource = "Tracking"
    static let watchStatus: LocalizedStringResource = "Watch Status"
    static let categories: LocalizedStringResource = "Categories"
    static let planned: LocalizedStringResource = "Planned"
    static let watching: LocalizedStringResource = "Watching"
    static let watched: LocalizedStringResource = "Watched"
    static let episodeProgress: LocalizedStringResource = "Episode Progress"
    static let markSeasonWatched: LocalizedStringResource = "Mark Season Watched"
    static let resetProgress: LocalizedStringResource = "Reset Progress"
    static let revertNotes: LocalizedStringResource = "Revert Notes"
    static let rewatching: LocalizedStringResource = "Rewatching"
    static let timesRewatched: LocalizedStringResource = "Times Rewatched"
    static let rewatchPromptTitle: LocalizedStringResource = "Are You Rewatching?"
    static let startRewatch: LocalizedStringResource = "Start Rewatch"
    static let notARewatch: LocalizedStringResource = "Not a Rewatch"
    static let rewatchPromptEpisodeMessage: LocalizedStringResource =
        "Starting a rewatch clears episode progress. Marking it watched again adds one to the rewatch count."
    static let rewatchPromptMovieMessage: LocalizedStringResource =
        "Marking it watched again adds one to the rewatch count."
    static func watchNumber(_ number: Int) -> LocalizedStringResource {
        "Watch #\(number)"
    }
    static let trackDates: LocalizedStringResource = "Track Dates"
    static let hideDates: LocalizedStringResource = "Hide Dates"
    static let dateStarted: LocalizedStringResource = "Date Started"
    static let dateFinished: LocalizedStringResource = "Date Finished"
    static let today: LocalizedStringResource = "Today"
    static let dates: LocalizedStringResource = "Dates"
    static let droppedDatesLocked: LocalizedStringResource =
        "Dates are locked while this entry is dropped."
    static let notes: LocalizedStringResource = "Notes"
    static let writeSomeThoughts: LocalizedStringResource = "Write some thoughts…"
    static let score: LocalizedStringResource = "Score"
    static let noScore: LocalizedStringResource = "No score"
    static func scoreValue(_ score: String) -> LocalizedStringResource {
        "\(score) out of 5"
    }
    static func scoreHalfHint(_ score: String) -> LocalizedStringResource {
        "Tap again for \(score)"
    }
    static let clear: LocalizedStringResource = "Clear"
    static let episodes: LocalizedStringResource = "Episodes"
    static let jumpsToEpisodesSection: LocalizedStringResource =
        "Jumps to the episodes section."
    static let characters: LocalizedStringResource = "Characters"
    static let staff: LocalizedStringResource = "Staff"
    static let convertToWhichSeason: LocalizedStringResource = "Convert to which season?"
    static let noSeasonsAvailable: LocalizedStringResource = "No seasons available"
    static let convertToSeason: LocalizedStringResource = "Convert to Season"
    static let convertToSeries: LocalizedStringResource = "Convert to Series"
    static let convertedToSeason: LocalizedStringResource = "Converted to season"
    static let convertedToSeries: LocalizedStringResource = "Converted to series"
    static let siblingSeasonExists: LocalizedStringResource = "Sibling Season Exists"
    static let convertAnyway: LocalizedStringResource = "Convert Anyway"
    static let siblingSeasonExistsMessage: LocalizedStringResource =
        "Another season entry for this series is already in your library. Converting this season to a series can leave both the series and the sibling season entries in the library."
    static let markAsDropped: LocalizedStringResource = "Mark as Dropped"
    static let undrop: LocalizedStringResource = "Undrop"
    static let markAsWatched: LocalizedStringResource = "Mark as Watched"
    static let markAsWatchedPromptTitle: LocalizedStringResource = "Mark as Watched?"
    static let updateDatesPromptTitle: LocalizedStringResource = "Update Dates?"
    static let later: LocalizedStringResource = "Later"
    static let setToNow: LocalizedStringResource = "Set to Now"
    static let clearDates: LocalizedStringResource = "Clear Dates"
    static let planToWatchDateSuggestionMessage: LocalizedStringResource =
        "You're setting this entry to Planned. Clear all tracked dates?"
    static let watchingDateSuggestionMessage: LocalizedStringResource =
        "You're setting this entry to Watching. Set the start date to now?"
    static let watchedDateSuggestionMessage: LocalizedStringResource =
        "You're setting this entry to Watched. Set the finish date to now?"
    static let seasonEpisodeProgressFinishedMessage: LocalizedStringResource =
        "You've watched through all episodes in this season."
    static let seriesEpisodeProgressFinishedMessage: LocalizedStringResource =
        "You've watched through every numbered season in this series."
    static let tmdb: LocalizedStringResource = "TMDb"
    static let couldNotLoadDetails: LocalizedStringResource = "Couldn't load details"
    static let noOverviewAvailable: LocalizedStringResource = "No overview available."
    static let tmdbScore: LocalizedStringResource = "TMDb Score"
    static let runtime: LocalizedStringResource = "Runtime"
    static let averageRuntime: LocalizedStringResource = "Avg Runtime"
    static let production: LocalizedStringResource = "Production"
    static let productionCompanies: LocalizedStringResource = "Production Companies"
    static let showsAllProductionCompanies: LocalizedStringResource =
        "Shows all production companies."
    static let episode: LocalizedStringResource = "Episode"
    static let noEpisodesAvailable: LocalizedStringResource = "No episodes available for this season."
    static let airtime: LocalizedStringResource = "Airtime"
    static let airtimeNotSupported: LocalizedStringResource = "Airtime Not Supported"
    static let airtimeUnavailable: LocalizedStringResource = "Airtime Unavailable"
    static let findingAirtime: LocalizedStringResource = "Finding Airtime…"
    static let nextAiring: LocalizedStringResource = "Next Airing"
    static let expected: LocalizedStringResource = "Expected"
    static let uncertainAirtime: LocalizedStringResource = "Airtime uncertain"
    static let possiblyWrongAnime: LocalizedStringResource = "This may be the wrong anime"
    static let nextAirtimeUnavailable: LocalizedStringResource = "Next airtime unavailable"
    static let airingReminders: LocalizedStringResource = "Airing Reminders"
    static let notifications: LocalizedStringResource = "Notifications"
    static let active: LocalizedStringResource = "Active"
    static let inactive: LocalizedStringResource = "Inactive"
    static let nextEpisode: LocalizedStringResource = "Next Episode"
    static let notSet: LocalizedStringResource = "Not Set"
    static let notificationsDisabled: LocalizedStringResource = "Notifications Disabled"
    static let openNotificationSettings: LocalizedStringResource = "Open Notification Settings"
    static let enable: LocalizedStringResource = "Enable"
    static let disable: LocalizedStringResource = "Disable"
    static let helpConfirmAirtime: LocalizedStringResource = "Help Confirm Airtime"
    static let reviewAirtimeMatch: LocalizedStringResource = "Review Match"
    static let couldNotLoadAirtime: LocalizedStringResource = "Couldn’t Load Airtime"
    static let airtimeMatch: LocalizedStringResource = "Matched Anime"
    static let confirmAirtimeMatch: LocalizedStringResource = "Confirm Anime"
    static let searchingTVMaze: LocalizedStringResource = "Searching TVMaze…"
    static let savingAirtimeMatch: LocalizedStringResource = "Saving Selection…"
    static let couldNotSaveAirtimeMatch: LocalizedStringResource = "Couldn’t Save Selection"
    static let candidate: LocalizedStringResource = "Candidate"
    static let resolved: LocalizedStringResource = "Resolved"
    static let aniShelfTitle: LocalizedStringResource = "AniShelf Title"
    static let candidateConfirmationHelp: LocalizedStringResource =
        "Is this the same anime? AniShelf uses TVMaze to retrieve broadcast times."
    static let resolvedMatchHelp: LocalizedStringResource =
        "AniShelf links this entry to this anime on TVMaze to retrieve broadcast times."
    static let language: LocalizedStringResource = "Language"
    static let premiered: LocalizedStringResource = "Premiered"
    static let broadcastSchedule: LocalizedStringResource = "Schedule"
    static let thisIsTheAnime: LocalizedStringResource = "This Is the Anime"
    static let notThisAnime: LocalizedStringResource = "Not This Anime"
    static let notAMatch: LocalizedStringResource = "Not a Match"
    static let searchTVMaze: LocalizedStringResource = "Search TVMaze"
    static let searchAnimePrompt: LocalizedStringResource = "Search for an anime"
    static let searchTVMazeHelp: LocalizedStringResource = "Enter a title to search TVMaze."
    static let noResults: LocalizedStringResource = "No Results"
    static let tryDifferentSearchTerm: LocalizedStringResource = "Try a different search term"
    static let couldNotFindMatch: LocalizedStringResource = "Couldn’t Find a Match"
    static let tryAgain: LocalizedStringResource = "Try Again"
    static let close: LocalizedStringResource = "Close"

    static func airingDateConflictReason(
        tvMazeDate: String,
        tmdbDate: String
    ) -> LocalizedStringResource {
        "TVMaze’s network-local next-airing date is \(tvMazeDate), while TMDb expects \(tmdbDate)."
    }
}

enum EntryDetailScrollTarget: Hashable {
    case editingSection
    case episodesSection
    /// The insertion point of the inline notes editor.
    case notesCaret
}

/// Scrolls the entry detail page the least amount that reveals a target.
struct EntryDetailRevealAction {
    fileprivate let reveal: (EntryDetailScrollTarget) -> Void

    init(_ proxy: ScrollViewProxy) {
        reveal = { target in
            withAnimation(.snappy) { proxy.scrollTo(target) }
        }
    }

    func callAsFunction(_ target: EntryDetailScrollTarget) {
        reveal(target)
    }
}

extension EnvironmentValues {
    @Entry var entryDetailReveal: EntryDetailRevealAction?
}

extension EntryDetailL10n {
    static func dateSuggestionMessage(
        for suggestion: AnimeEntryDateUpdateSuggestion
    ) -> LocalizedStringResource {
        switch suggestion {
        case .clearAllDates:
            planToWatchDateSuggestionMessage
        case .setStartDateToNow:
            watchingDateSuggestionMessage
        case .setFinishDateToNow:
            watchedDateSuggestionMessage
        }
    }

    static func dateSuggestionActionTitle(
        for suggestion: AnimeEntryDateUpdateSuggestion
    ) -> LocalizedStringResource {
        switch suggestion {
        case .clearAllDates:
            clearDates
        case .setStartDateToNow, .setFinishDateToNow:
            setToNow
        }
    }
}
