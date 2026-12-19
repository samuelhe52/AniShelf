//
//  EntryDetailSessionTests.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/7/14.
//

import DataProvider
import Foundation
import LibrarySync
import SwiftData
import Testing

@testable import MyAnimeList

struct EntryDetailSessionTests {
    @Test(arguments: [false, true])
    @MainActor func metadataSaveKeepsDraftOutOfQueueAndDiscardPublishesRevert(manual: Bool) async throws {
        let data = DataProvider(inMemory: true)
        data.sharedModelContainer.mainContext.autosaveEnabled = false
        let store = LibraryStore(dataProvider: data)
        store.language = .english
        store.infoFetcher = makeLibraryMetadataRefreshTestFetcher()
        let entry = AnimeEntry(name: "Movie", type: .movie, tmdbID: 550)
        entry.notes = "Original"
        try store.repository.newEntry(entry)
        let queue = store.syncChangeRecorder.dirtyQueueStore
        try queue.removeEntry(for: entry.libraryIdentity)
        let session = EntryDetailSession(
            entry: entry, repository: store.repository,
            detailInfoLoader: { _, _, language in
                AnimeEntryDetailDTO(language: language.rawValue, title: "Fight Club")
            })
        entry.updateNotes("Draft")
        if manual {
            await store.refreshMetadata(for: entry, toast: ToastCenter())
        } else {
            await session.loadDetails(language: .english) {}
        }
        let persisted = ModelContext(data.sharedModelContainer)
        let saved = try #require(persisted.model(for: entry.id) as? AnimeEntry)
        #expect(saved.detail?.title == "Fight Club")
        #expect(saved.notes == "Original")
        #expect(entry.notes == "Draft")
        #expect(queue.load().entry(for: entry.libraryIdentity) == nil)
        try session.discardUserEdits()
        #expect(entry.notes == "Original")
        #expect(entry.detail?.title == "Fight Club")
        // A sync pass may have exported the draft, so Discard always publishes a revert.
        #expect(queue.load().entry(for: entry.libraryIdentity) != nil)
    }

    enum TargetChange: CaseIterable { case manualRefresh, language, deleteAndReadd, convertToSeason, convertToSeries }

    @Test(arguments: TargetChange.allCases)
    @MainActor func staleScheduleCannotUpdateChangedTarget(change: TargetChange) async throws {
        let data = DataProvider(inMemory: true)
        let store = LibraryStore(dataProvider: data)
        store.language = .english
        store.infoFetcher = InfoFetcher(
            apiKey: "test", httpClient: SeasonRefreshFixture.client(), configuration: .default)
        let repository = store.repository
        let converter = LibraryEntryConverter(repository: repository)
        let entry: AnimeEntry
        if change == .convertToSeries {
            entry = try makeBroadcastSeason(in: repository).1
        } else {
            entry = AnimeEntry(
                name: "Original", type: .series, tmdbID: 42,
                detail: .init(
                    language: Language.english.rawValue, title: "Original", status: "Planned", episodeCount: 1))
            try repository.newEntry(entry)
        }
        let loader = HeldSessionDetailLoader()
        let session = EntryDetailSession(
            entry: entry, repository: repository,
            broadcastEligibilityChecker: TMDbBroadcastEligibilityChecker { id in
                await loader.waitForResponse(id: id)
                return TMDbSeriesBroadcastDetails(
                    schedule: .init(firstAirDate: nil, nextEpisode: nil, seasonAirDates: [:]),
                    externalIDs: .init(tvdbID: nil, imdbID: nil), episodeCount: 999, seasonEpisodeCounts: [2: 999])
            })
        let task = Task { await session.refreshEpisodeCountsIfEligible(language: .english) }
        while await !loader.requestedIDs.contains(42) { await Task.yield() }
        switch change {
        case .manualRefresh:
            await store.refreshMetadata(for: entry, toast: ToastCenter())
            #expect(entry.name == "Series")
        case .language:
            store.language = .japanese
        case .deleteAndReadd:
            try repository.deleteEntry(entry)
            try repository.newEntry(
                AnimeEntry(
                    name: "Replacement", type: .series, tmdbID: 42,
                    detail: .init(language: Language.english.rawValue, title: "Replacement", episodeCount: 2)))
        case .convertToSeason:
            try await converter.convertSeriesToSeason(
                entry, seasonNumber: 2, language: .english, posterLanguage: .originalLanguage,
                fetcher: store.infoFetcher)
        case .convertToSeries:
            try await converter.convertSeasonToSeries(
                entry, language: .english, posterLanguage: .originalLanguage, fetcher: store.infoFetcher)
        }
        let current = try #require(repository.visibleLibraryEntries().first)
        let count = current.detail?.episodeCount
        let parentCount = current.parentSeriesEntry?.detail?.episodeCount
        await loader.finish(id: 42)
        await task.value
        let persisted = ModelContext(data.sharedModelContainer)
        let rows = try persisted.fetch(FetchDescriptor<AnimeEntry>())
        #expect(rows.count == (change == .convertToSeason ? 2 : 1))
        let saved = try #require(rows.first { $0.id == current.id })
        #expect(saved.detail?.episodeCount == count)
        #expect(saved.parentSeriesEntry?.detail?.episodeCount == parentCount)
        #expect(current.detail?.episodeCount == count)
    }

    @Test @MainActor func hiddenTargetKeepsCurrentDetailWithoutLoadError() async throws {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let entry = AnimeEntry(
            name: "Original", type: .series, tmdbID: 42,
            detail: .init(language: Language.japanese.rawValue, title: "Original"))
        try repository.newEntry(entry)
        let loader = HeldSessionDetailLoader()
        let session = EntryDetailSession(
            entry: entry, repository: repository,
            detailInfoLoader: { _, id, language in await loader.load(id: id, language: language) })
        let task = Task { await session.loadDetails(language: .english) {} }
        while await !loader.requestedIDs.contains(42) { await Task.yield() }
        entry.setDisplayState(false)
        try session.save()
        await loader.finish(id: 42)
        await task.value
        #expect(session.model.loadError == nil)
        #expect(session.model.displayTitle == "Original")
        #expect(entry.detail?.title == "Original")
    }

    @Test @MainActor func replacingSessionCancelsLoadingAndRejectsALateResult() async throws {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let loader = HeldSessionDetailLoader()
        let first = AnimeEntry(name: "First", type: .movie, tmdbID: 801)
        let second = AnimeEntry(name: "Second", type: .movie, tmdbID: 802)
        try repository.newEntry(first)
        try repository.newEntry(second)
        let store = EntryDetailSessionStore(detailInfoLoader: { _, id, language in
            await loader.load(id: id, language: language)
        })
        store.synchronizePresentedDetail(identity: first.libraryIdentity, repository: repository) { _ in first }
        let outgoing = try #require(store.presentedSession)
        var restoredOutgoingParent = false
        let outgoingLoad = Task {
            await outgoing.loadDetails(language: .english) {
                restoredOutgoingParent = true
            }
        }
        while await !loader.requestedIDs.contains(first.tmdbID) { await Task.yield() }

        store.synchronizePresentedDetail(identity: second.libraryIdentity, repository: repository) { _ in second }
        let current = try #require(store.presentedSession)
        #expect(current.entry === second)
        // The old provider deliberately stays suspended despite cancellation. The new
        // selection's load can finish independently, without waiting for it.
        let currentLoad = Task {
            await current.loadDetails(language: .english) {}
        }
        while await !loader.requestedIDs.contains(second.tmdbID) { await Task.yield() }
        await loader.finish(id: second.tmdbID)
        await currentLoad.value
        await loader.finish(id: first.tmdbID)
        await outgoingLoad.value

        #expect(await loader.cancelledIDs.contains(first.tmdbID))
        #expect(first.detail == nil)
        #expect(!restoredOutgoingParent)
        #expect(second.detail?.title == "Detail 802")
        #expect(current.model.displayTitle == "Detail 802")
        #expect(outgoing.model.loadError == nil)
    }

    @Test @MainActor func cancellingTheViewTaskCancelsItsDetailPipeline() async throws {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let loader = HeldSessionDetailLoader()
        let entry = AnimeEntry(name: "Movie", type: .movie, tmdbID: 803)
        try repository.newEntry(entry)
        let session = EntryDetailSession(
            entry: entry, repository: repository,
            detailInfoLoader: { _, id, language in
                await loader.load(id: id, language: language)
            })
        let load = Task {
            await session.loadDetails(language: .english) {
                Issue.record("A cancelled view task must not start follow-up work")
            }
        }
        while await !loader.requestedIDs.contains(entry.tmdbID) { await Task.yield() }
        load.cancel()
        await loader.finish(id: entry.tmdbID)
        await load.value
        #expect(await loader.cancelledIDs.contains(entry.tmdbID))
        #expect(entry.detail == nil)
        #expect(session.model.loadError == nil)
    }

    @Test @MainActor func manualRefreshSupersedesALateDetailWithoutCommittingEdits() async throws {
        let store = LibraryStore(dataProvider: DataProvider(inMemory: true))
        store.language = .english
        store.infoFetcher = makeLibraryMetadataRefreshTestFetcher()
        let repository = store.repository
        let loader = HeldSessionDetailLoader()
        let entry = AnimeEntry(name: "Movie", type: .movie, tmdbID: 550)
        entry.notes = "Original"
        try repository.newEntry(entry)
        let session = EntryDetailSession(
            entry: entry, repository: repository,
            detailInfoLoader: { _, id, language in await loader.load(id: id, language: language) }
        )
        let load = Task {
            await session.loadDetails(language: .english) {
                Issue.record("A superseded load must not restore a parent")
            }
        }
        while await !loader.requestedIDs.contains(entry.tmdbID) { await Task.yield() }
        session.scrollPosition.scrollTo(y: 312)
        session.isEditingDetails = true
        entry.notes = "Draft"
        await store.refreshMetadata(for: entry, toast: ToastCenter())
        // Release before the view processes the refresh notice.
        await loader.finish(id: entry.tmdbID)
        await load.value
        #expect(await loader.cancelledIDs.contains(entry.tmdbID))
        let persisted = ModelContext(store.dataProvider.sharedModelContainer)
        let saved = try #require(persisted.model(for: entry.id) as? AnimeEntry)
        #expect(saved.notes == "Original")
        #expect(saved.detail?.persistentModelID == entry.detail?.persistentModelID)
        #expect(entry.name == "Fight Club")
        #expect(entry.detail?.title == "Fight Club")
        session.applyManualRefresh(language: .english)

        #expect(!session.model.isLoading)
        #expect(session.model.displayTitle == "Fight Club")
        #expect(session.scrollPosition.y == 312)
        #expect(session.isEditingDetails)
        #expect(entry.notes == "Draft")
        try session.discardUserEdits()
        #expect(entry.notes == "Original")
        #expect(entry.detail?.title == "Fight Club")
    }

    @Test @MainActor func manualRefreshRejectsLateAndCachedEpisodeCounts() async throws {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let entry = AnimeEntry(
            name: "Series", type: .series, tmdbID: 805,
            detail: .init(language: Language.english.rawValue, title: "Series", status: "Planned", episodeCount: 1)
        )
        try repository.newEntry(entry)
        let loader = HeldSessionDetailLoader()
        let session = EntryDetailSession(
            entry: entry, repository: repository,
            broadcastEligibilityChecker: TMDbBroadcastEligibilityChecker { id in
                await loader.waitForResponse(id: id)
                return TMDbSeriesBroadcastDetails(
                    schedule: .init(
                        firstAirDate: TMDbCalendarDate(year: 2999, month: 1, day: 1),
                        nextEpisode: nil, seasonAirDates: [:]
                    ),
                    externalIDs: .init(tvdbID: nil, imdbID: nil),
                    episodeCount: 12
                )
            },
            detailInfoLoader: { _, _, _ in
                Issue.record("The stored detail is already in the requested language")
                throw EntryDetailLoaderError()
            }
        )
        let load = Task {
            await session.loadDetails(language: .english) {
                Issue.record("The manual refresh must cancel the old pipeline")
            }
        }
        while await !loader.requestedIDs.contains(entry.tmdbID) { await Task.yield() }

        entry.detail?.episodeCount = 24
        try session.save()
        session.applyManualRefresh(language: .english)
        await loader.finish(id: entry.tmdbID)
        await load.value
        #expect(entry.detail?.episodeCount == 24)

        // A new host can start the same view task while Airtime still caches the old response.
        await session.loadDetails(language: .english) {}
        #expect(entry.detail?.episodeCount == 24)
        #expect(session.model.statCards.first(where: { $0.kind == .episodes })?.value == "24")
    }

    @Test @MainActor func newSessionShowsStoredDetailBeforeLoading() {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let entry = AnimeEntry(
            name: "Series",
            type: .series,
            tmdbID: 42,
            detail: AnimeEntryDetail(
                language: Language.resolvedAnimeInfoLanguage().rawValue,
                title: "Stored Detail",
                subtitle: "Stored Subtitle"
            )
        )

        let session = EntryDetailSession(entry: entry, repository: repository)

        #expect(session.model.displayTitle == "Stored Detail")
        #expect(session.model.subtitleText == "Stored Subtitle")
    }

    @Test @MainActor func discardRevertsOnlyEpisodeNotesTheSessionEdited() throws {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let entry = AnimeEntry(name: "Series", type: .series, tmdbID: 43)
        try repository.newEntry(entry)
        let rewritten = EpisodeNoteAnchor(seasonNumber: 1, episodeNumber: 1)
        let syncedEdit = EpisodeNoteAnchor(seasonNumber: 1, episodeNumber: 2)
        let added = EpisodeNoteAnchor(seasonNumber: 1, episodeNumber: 3)
        let syncedAddition = EpisodeNoteAnchor(seasonNumber: 1, episodeNumber: 5)
        entry.updateEpisodeNote(at: rewritten, text: "Original")
        entry.updateEpisodeNote(at: syncedEdit, text: "Original")
        let session = EntryDetailSession(entry: entry, repository: repository)

        entry.updateEpisodeNote(at: rewritten, text: "Rewritten", recordingIn: session)
        entry.updateEpisodeNote(at: added, text: "Added", recordingIn: session)
        // Changes that sync or another window make while the detail is open.
        entry.updateEpisodeNote(at: syncedEdit, text: "Synced edit")
        entry.updateEpisodeNote(at: syncedAddition, text: "Synced addition")
        try session.discardUserEdits()

        #expect(entry.episodeNote(at: rewritten)?.text == "Original")
        #expect(entry.episodeNote(at: added)?.isEmpty == true)
        #expect(entry.episodeNote(at: syncedEdit)?.text == "Synced edit")
        #expect(entry.episodeNote(at: syncedAddition)?.text == "Synced addition")
    }

    @Test @MainActor func episodeNoteSuggestionMovesForwardFromTheSelectedEpisode() throws {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let entry = AnimeEntry(
            name: "Series",
            type: .series,
            tmdbID: 44,
            detail: AnimeEntryDetail(
                language: Language.english.rawValue,
                title: "Series",
                episodeCount: 12,
                seasons: [AnimeEntrySeasonSummary(id: 45, seasonNumber: 1, title: "Season 1", episodeCount: 12)]
            )
        )
        try repository.newEntry(entry)
        entry.updateEpisodeProgress(seasonNumber: 1, watchedThroughEpisode: 8)
        let episode = { EpisodeNoteAnchor(seasonNumber: 1, episodeNumber: $0) }
        // The selected episode counts as taken, like an empty draft chip.
        let suggestion = { (selected: Int?) in
            EntryNoteEpisodes.suggestion(
                for: entry,
                after: selected.map(episode),
                excluding: Set(selected.map { [episode($0)] } ?? [])
            )?.episodeNumber
        }

        #expect(suggestion(nil) == 8)
        #expect(suggestion(8) == 9)
        #expect(suggestion(9) == 10)
        #expect(suggestion(10) == 11)
        #expect(suggestion(12) == nil)
        // An episode behind progress keeps the progress-based suggestion.
        #expect(suggestion(3) == 8)

        // A finished season wraps to missed episodes and still walks forward.
        entry.updateEpisodeProgress(seasonNumber: 1, watchedThroughEpisode: 12)
        entry.updateEpisodeNote(at: episode(12), text: "Finale")
        let finished = { (selected: Int) in
            EntryNoteEpisodes.suggestion(
                for: entry, after: episode(selected), excluding: [episode(12), episode(selected)]
            )?.episodeNumber
        }
        #expect(finished(12) == 1)
        #expect(finished(1) == 2)
        #expect(finished(11) == nil)
    }

    @Test @MainActor func discardRevertsOnlyEpisodeBookmarksTheSessionEdited() throws {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let entry = AnimeEntry(name: "Series", type: .series, tmdbID: 43)
        try repository.newEntry(entry)
        let removed = EpisodeNoteAnchor(seasonNumber: 1, episodeNumber: 1)
        let added = EpisodeNoteAnchor(seasonNumber: 1, episodeNumber: 2)
        let otherWindow = EpisodeNoteAnchor(seasonNumber: 1, episodeNumber: 3)
        entry.setEpisodeBookmarked(true, at: removed)
        let session = EntryDetailSession(entry: entry, repository: repository)

        entry.setEpisodeBookmarked(false, at: removed, recordingIn: session)
        entry.setEpisodeBookmarked(true, at: added, recordingIn: session)
        entry.setEpisodeBookmarked(true, at: otherWindow)
        let before = entry.storedEpisodeBookmarks
        try session.discardUserEdits()
        let restored = entry.storedEpisodeBookmarks

        #expect(entry.isEpisodeBookmarked(at: removed))
        #expect(!entry.isEpisodeBookmarked(at: added))
        #expect(restored.first { $0.anchor == otherWindow } == before.first { $0.anchor == otherWindow })
        for anchor in [removed, added] {
            let oldClock = try #require(before.first { $0.anchor == anchor }?.updatedAt)
            let restoredClock = try #require(restored.first { $0.anchor == anchor }?.updatedAt)
            #expect(restoredClock > oldClock)
        }

        entry.setEpisodeBookmarked(true, at: added, recordingIn: session)
        try session.saveUserEdits()
        #expect(session.editedEpisodeBookmarkAnchors.isEmpty)
        try session.discardUserEdits()
        #expect(entry.isEpisodeBookmarked(at: added))
    }

    @Test @MainActor func discardPublishesTheRevertAfterATrackingEditSaved() throws {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let entry = AnimeEntry(name: "Movie", type: .movie, tmdbID: 44)
        try repository.newEntry(entry)
        let session = EntryDetailSession(entry: entry, repository: repository)

        // An autosave can upload the edit with this clock before the user taps Discard.
        session.toggleFavorite()
        try session.save()
        let uploadedClock = try #require(entry.trackingUpdatedAt)
        try session.discardUserEdits()

        #expect(!entry.favorite)
        #expect(try #require(entry.trackingUpdatedAt) > uploadedClock)
    }

    @Test @MainActor func seasonCompletionIsIndependentOfTheSeriesPrompt() throws {
        let entry = AnimeEntry(
            name: "Series", type: .series, tmdbID: 45,
            detail: AnimeEntryDetail(
                language: Language.english.rawValue, title: "Series", episodeCount: 4,
                seasons: [
                    AnimeEntrySeasonSummary(id: 1, seasonNumber: 1, title: "Season 1", episodeCount: 2),
                    AnimeEntrySeasonSummary(id: 2, seasonNumber: 2, title: "Season 2", episodeCount: 2)
                ]
            )
        )
        entry.updateWatchStatus(.watching)
        let first = try #require(entry.commitEpisodeProgress(seasonNumber: 1, watchedThroughEpisode: 2))
        #expect(first.completedSeason)
        #expect(first.prompt == nil)
        #expect(entry.commitEpisodeProgress(seasonNumber: 1, watchedThroughEpisode: 2) == nil)

        let undo = try #require(entry.commitEpisodeProgress(seasonNumber: 1, watchedThroughEpisode: 1))
        #expect(!undo.completedSeason)
        _ = entry.commitEpisodeProgress(seasonNumber: 1, watchedThroughEpisode: 2)
        let last = try #require(entry.commitEpisodeProgress(seasonNumber: 2, watchedThroughEpisode: 2))
        #expect(last.completedSeason)
        #expect(last.prompt == .seriesWatched)
    }

    @Test(arguments: [0, 3])
    @MainActor func discardedProgressWinsAgainstTheUploadedEdit(previousCount: Int) throws {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let entry = AnimeEntry(name: "Series", type: .series, tmdbID: 45)
        try repository.newEntry(entry)
        entry.updateWatchStatus(.watching)
        entry.updateEpisodeProgress(seasonNumber: 1, watchedThroughEpisode: previousCount)
        entry.updateEpisodeProgress(seasonNumber: 4, watchedThroughEpisode: 7)
        let session = EntryDetailSession(entry: entry, repository: repository)

        session.startRewatch()
        _ = entry.commitEpisodeProgress(seasonNumber: 1, watchedThroughEpisode: 5, recordingIn: session)
        _ = entry.commitEpisodeProgress(seasonNumber: 1, watchedThroughEpisode: 6, recordingIn: session)
        _ = entry.commitEpisodeProgress(seasonNumber: 2, watchedThroughEpisode: 4, recordingIn: session)
        try session.save()
        let uploaded = LibraryEntrySyncSnapshot(entry: entry)

        entry.updateEpisodeProgress(seasonNumber: 2, watchedThroughEpisode: 8)
        entry.updateEpisodeProgress(seasonNumber: 3, watchedThroughEpisode: 9)
        let concurrent = LibraryEntrySyncSnapshot(entry: entry)
        try session.discardUserEdits()

        let restored = LibraryEntrySyncSnapshot(entry: entry)
        let merged = try restored.merged(with: uploaded)
        let progress = try #require(merged.episodeProgresses.first { $0.seasonNumber == 1 })
        let uploadedProgress = try #require(uploaded.episodeProgresses.first { $0.seasonNumber == 1 })
        #expect(progress.watchedThroughEpisode == previousCount)
        #expect(progress.updatedAt > uploadedProgress.updatedAt)
        #expect(merged.episodeProgresses.first { $0.seasonNumber == 4 }?.watchedThroughEpisode == 7)
        for season in [2, 3] {
            let mergedProgress = merged.episodeProgresses.first { $0.seasonNumber == season }
            let concurrentProgress = concurrent.episodeProgresses.first { $0.seasonNumber == season }
            #expect(mergedProgress == concurrentProgress)
        }
    }

    @Test @MainActor func broadcastKeepsLocalPremiereDateWithoutSavingUnchangedSeries() throws {
        let zone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let midnight = try Date("2020-01-01T00:00:00-08:00", strategy: .iso8601)
        var saves = 0
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true)) { context in
            try context.save()
            saves += 1
        }
        let series = AnimeEntry(
            name: "Show", onAirDate: midnight, type: .series, tmdbID: 42,
            detail: .init(language: "en", title: "Show", airDate: midnight)
        )
        try repository.newEntry(series)
        let json = Data(#"{"id":42,"first_air_date":"2020-01-01","seasons":[]}"#.utf8)
        let response = try JSONDecoder().decode(TMDbSeriesBroadcastResponse.self, from: json)
        let details = try response.value(seriesID: 42, language: .english, requestedAt: .now, timeZone: zone)
        #expect(details.metadata?.firstAirDate == midnight)
        try repository.applyBroadcast([(BroadcastMetadataTarget(series), details)], language: .english)

        #expect(saves == 0)
        #expect(series.onAirDate == midnight)
        #expect(series.detail?.airDate == midnight)
    }

    @Test @MainActor func undatedSeriesUpdatesHiddenParentAndCountsWithAirtimesOff() async throws {
        let data = DataProvider(inMemory: true)
        var saves = 0
        let repository = LibraryRepository(dataProvider: data) { context in
            try context.save()
            saves += 1
        }
        let (parent, season) = try makeBroadcastSeason(in: repository)
        let client = localizedBroadcastClient()
        let fetcher = InfoFetcher(apiKey: "test", httpClient: client, configuration: .default)
        let session = EntryDetailSession(
            entry: season, repository: repository,
            broadcastEligibilityChecker: .init(infoFetcher: fetcher, language: .chinese))
        session.broadcast.update(.init(isEnabled: false, entryType: season.type, seriesStatus: season.detail?.status))
        await session.loadDetails(language: .chinese) { Issue.record("The parent already exists") }
        #expect(session.broadcast.phase == .disabled)
        #expect(session.model.displayTitle == "新标题")
        #expect(session.model.overviewText == "本季简介")
        #expect(parent.overview == "全剧简介")
        #expect(parent.nameTranslations == ["ja-JP": "作品"])
        #expect(parent.detail?.title == "新标题")
        #expect(parent.detail?.status == "Returning Series")
        #expect(parent.detail?.episodeCount == 24)
        #expect(parent.detail?.seasons.first?.episodeCount == 12)
        #expect(season.detail?.episodeCount == 12)
        #expect(season.overview == "本季简介")
        #expect(season.detail?.overview == "本季简介")
        #expect(saves == 1)
        let verification = ModelContext(data.sharedModelContainer)
        let saved = try #require(verification.model(for: season.id) as? AnimeEntry)
        #expect(saved.parentSeriesEntry?.name == "新标题")
        #expect(saved.detail?.episodeCount == 12)
        let requests = await client.requests
        #expect(requests.count == 1)
        #expect(requests.first?.url.queryValue(named: "append_to_response") == "external_ids")

        let fresh = EntryDetailSession(
            entry: season, repository: repository,
            broadcastEligibilityChecker: .init(infoFetcher: fetcher, language: .chinese))
        await fresh.refreshEpisodeCountsIfEligible(language: .chinese)
        #expect(await client.requests.count == 2)
        #expect(saves == 1)
    }

    @Test @MainActor func reopeningChecksForCorrectionsEvenBeforeTheNextAiring() async throws {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let entry = AnimeEntry(
            name: "Show", type: .series, tmdbID: 42,
            detail: .init(language: "en", title: "Show", status: "Returning Series"))
        try repository.newEntry(entry)
        let requests = BroadcastDetailRequestCounter()
        let lookups = BroadcastDetailRequestCounter()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = AiringTimelineCache(directory: directory)
        func details(_ day: Int) -> TMDbSeriesBroadcastDetails {
            .init(
                schedule: .init(
                    firstAirDate: nil,
                    nextEpisode: .init(
                        seasonNumber: 1, airDate: .init(year: 2999, month: 1, day: day)), seasonAirDates: [:]),
                externalIDs: .init(tvdbID: nil, imdbID: nil))
        }
        let warm = AiringTimelineShowRecord(
            seriesID: 42, fetchedAt: .now, details: details(1),
            seasonNumbers: [1], episodes: [], languageCode: "en")
        await cache.save(warm)
        let timeline = AiringTimelineStore(cache: cache, isEnabled: true)
        let client = RecordingTMDbHTTPClient { _ in
            Issue.record("A warm Timeline must not request the series")
            throw URLError(.badServerResponse)
        }
        let fetcher = InfoFetcher(apiKey: "test", httpClient: client, configuration: .default)
        let reference = try #require(Calendar.current.date(from: DateComponents(year: 2999, month: 1, day: 1)))
        let query = AiringTimelineQuery(
            candidates: [entry.libraryIdentity], language: .english,
            fetcherID: ObjectIdentifier(fetcher), now: reference)
        // Keep the row offscreen. Only the session under test should ask TVMaze.
        await timeline.open(query: query, fetcher: fetcher, loadingDays: Date.distantPast...Date.distantPast)
        #expect(await client.requests.isEmpty)
        #expect(timeline.content?.hasCompleteSchedule == true)

        // Same date with a corrected time, moved date, then recovery from a miss and a failure.
        let cases = [(1, 23), (1, 22), (2, 22), (2, 0), (2, 21), (2, -1), (2, 20)]
        for (index, pair) in cases.enumerated() {
            let (day, hour) = pair
            let response = details(day)
            let checker = TMDbBroadcastEligibilityChecker { _ in
                await requests.record()
                return response
            }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
            let time = try #require(
                calendar.date(from: DateComponents(year: 2999, month: 1, day: day, hour: max(hour, 0))))
            let show = makeBroadcastTestShow(
                id: 70, nextEpisodeAiring: .init(seasonNumber: 1, episodeNumber: 4, airStamp: time))
            let resolver = TVMazeResolver(
                loadMappedShowID: { _ in 70 }, saveMappedShowID: { _, _ in .rejected },
                lookupTVDBShowID: { _ in nil }, lookupIMDbShowID: { _ in nil }, searchShows: { _ in [] },
                fetchShow: { _ in
                    await lookups.record()
                    if hour < 0 { throw URLError(.timedOut) }
                    return hour == 0 ? nil : show
                })
            let session = EntryDetailSession(
                entry: entry, repository: repository,
                broadcastEligibilityChecker: checker, broadcastResolver: resolver)
            session.broadcast.update(.init(isEnabled: true, entryType: .series, seriesStatus: entry.detail?.status))
            await session.refreshEpisodeCountsIfEligible(language: .english)
            for _ in 0..<200 {
                if session.broadcast.phase != .checkingEligibility && session.broadcast.phase != .resolving { break }
                try await Task.sleep(for: .milliseconds(1))
            }
            if hour < 0 {
                #expect(session.broadcast.phase == .failed)
            } else if hour == 0 {
                #expect(session.broadcast.phase == .requiresUserAssistance)
            } else {
                let airing = try #require(show.nextEpisodeAiring)
                #expect(
                    session.broadcast.phase
                        == .resolved(.tvMazeNextAiring(show: show, airing: airing, dateAssessment: .agrees)))
            }
            #expect(await requests.count == index + 1)
            #expect(await lookups.count == index + 1)
        }
        let afterReopen = await cache.records(seriesIDs: [42])
        #expect(afterReopen[42] == warm)
    }

    @Test @MainActor func airingSeriesRefreshesPersistedSeasonCountWithoutRepeatingTheRequest()
        async throws
    {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let entry = AnimeEntry(
            name: "Series",
            type: .series,
            tmdbID: 42,
            detail: AnimeEntryDetail(
                language: Language.english.rawValue,
                title: "Series",
                status: "Planned",
                episodeCount: 1,
                seasons: [AnimeEntrySeasonSummary(id: 43, seasonNumber: 3, title: "Season 3", episodeCount: 1)]
            )
        )
        try repository.newEntry(entry)
        let requests = BroadcastDetailRequestCounter()
        let checker = TMDbBroadcastEligibilityChecker { _ in
            await requests.record()
            return TMDbSeriesBroadcastDetails(
                schedule: .init(
                    firstAirDate: TMDbCalendarDate(year: 2020, month: 1, day: 1),
                    nextEpisode: .init(
                        seasonNumber: 3,
                        airDate: TMDbCalendarDate(year: 2999, month: 1, day: 1)
                    ),
                    seasonAirDates: [:]
                ),
                externalIDs: .init(tvdbID: nil, imdbID: nil),
                episodeCount: 24,
                seasonEpisodeCounts: [3: 24]
            )
        }
        let resolver = TVMazeResolver(
            loadMappedShowID: { _ in nil },
            saveMappedShowID: { _, _ in .rejected },
            lookupTVDBShowID: { _ in nil },
            lookupIMDbShowID: { _ in nil },
            searchShows: { _ in [] },
            fetchShow: { _ in nil }
        )
        let session = EntryDetailSession(
            entry: entry,
            repository: repository,
            broadcastEligibilityChecker: checker,
            broadcastResolver: resolver
        )

        session.broadcast.update(
            .init(isEnabled: true, entryType: entry.type, seriesStatus: entry.detail?.status)
        )
        await session.refreshEpisodeCountsIfEligible(language: .english)
        await session.refreshEpisodeCountsIfEligible(language: .english)

        #expect(entry.episodeProgressSummary(forSeason: 3).episodeCount == 24)
        #expect(entry.detail?.episodeCount == 24)
        #expect(session.model.statCards.first(where: { $0.kind == .episodes })?.value == "24")
        #expect(await requests.count == 1)
    }

    @Test @MainActor func airingSeasonRefreshesItsProgressLimit() async throws {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let entry = AnimeEntry(
            name: "Season 3",
            type: .season(seasonNumber: 3, parentSeriesID: 42),
            tmdbID: 43,
            detail: AnimeEntryDetail(
                language: Language.english.rawValue,
                title: "Season 3",
                status: "Planned",
                episodeCount: 1
            )
        )
        try repository.newEntry(entry)
        let checker = TMDbBroadcastEligibilityChecker { _ in
            TMDbSeriesBroadcastDetails(
                schedule: .init(
                    firstAirDate: TMDbCalendarDate(year: 2020, month: 1, day: 1),
                    nextEpisode: nil,
                    seasonAirDates: [3: TMDbCalendarDate(year: 2999, month: 1, day: 1)]
                ),
                externalIDs: .init(tvdbID: nil, imdbID: nil),
                seasonEpisodeCounts: [3: 24]
            )
        }
        let session = EntryDetailSession(
            entry: entry,
            repository: repository,
            broadcastEligibilityChecker: checker
        )

        await session.refreshEpisodeCountsIfEligible(language: .english)

        #expect(entry.episodeProgressSummary(forSeason: 3).episodeCount == 24)
        #expect(session.model.statCards.first(where: { $0.kind == .episodes })?.value == "24")
    }

    @Test @MainActor func ineligibleStatusSkipsTheRequestAndNetworkFailurePreservesCount()
        async throws
    {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let entry = AnimeEntry(
            name: "Season",
            type: .season(seasonNumber: 3, parentSeriesID: 42),
            tmdbID: 43,
            detail: AnimeEntryDetail(
                language: Language.english.rawValue,
                title: "Season",
                status: "Ended",
                episodeCount: 1
            )
        )
        try repository.newEntry(entry)
        let requests = BroadcastDetailRequestCounter()
        let checker = TMDbBroadcastEligibilityChecker { _ in
            await requests.record()
            throw URLError(.notConnectedToInternet)
        }
        let session = EntryDetailSession(
            entry: entry,
            repository: repository,
            broadcastEligibilityChecker: checker
        )

        await session.refreshEpisodeCountsIfEligible(language: .english)
        #expect(await requests.count == 0)

        let movie = AnimeEntry(
            name: "Movie", type: .movie, tmdbID: 44,
            detail: .init(language: "en", title: "Movie", status: "Returning Series"))
        try repository.newEntry(movie)
        let movieSession = EntryDetailSession(
            entry: movie, repository: repository, broadcastEligibilityChecker: checker)
        await movieSession.refreshEpisodeCountsIfEligible(language: .english)
        #expect(await requests.count == 0)

        entry.detail?.status = "Returning Series"
        await session.refreshEpisodeCountsIfEligible(language: .english)
        #expect(await requests.count == 1)
        #expect(entry.episodeProgressSummary(forSeason: 3).episodeCount == 1)
    }

    #if !os(macOS)
        @Test @MainActor func detailHostMigratesAfterNestedSheetDismissesWithoutRestoringIt() throws {
            let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
            let entry = AnimeEntry.template(id: 42)
            let session = EntryDetailSession(entry: entry, repository: repository)
            let state = LibraryEntryInteractionState(initialDetailHost: .inspector)
            state.openDetails(for: entry)
            let inspector = try #require(state.inspectorPresentation)

            session.presentation.activeSheet = .changePoster
            session.dismissActiveSheetForHostChange()
            #expect(session.presentation.activeSheet == nil)
            #expect(session.blocksHostMigration)

            state.requestDetailHost(
                .sheet,
                migrationBlocked: session.blocksHostMigration
            )

            #expect(state.inspectorPresentation?.id == inspector.id)
            #expect(state.hasPendingDetailHostMigration)

            session.activeSheetDidDismiss()
            state.reconcileDetailHostIfPossible(
                migrationBlocked: session.blocksHostMigration
            )

            #expect(state.detailSheetPresentation != nil)
            #expect(session.presentation.activeSheet == nil)
        }
    #endif

    @Test @MainActor func samePresentedEntryKeepsSessionAndScrollStateAcrossSynchronization() throws {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let entry = AnimeEntry.template(id: 42)
        entry.notes = "Saved note"
        let store = EntryDetailSessionStore()

        store.synchronizePresentedDetail(
            identity: entry.libraryIdentity,
            repository: repository,
            resolveEntry: { $0 == entry.libraryIdentity ? entry : nil }
        )
        let originalSession = try #require(store.presentedSession)
        originalSession.scrollPosition.scrollTo(y: 312)
        originalSession.isEditingDetails = true
        originalSession.isCharacterExpanded = false
        originalSession.presentation.activeSheet = .sharing
        entry.notes = "Unsaved replacement"

        store.synchronizePresentedDetail(
            identity: entry.libraryIdentity,
            repository: repository,
            resolveEntry: { $0 == entry.libraryIdentity ? entry : nil }
        )
        let reusedSession = try #require(store.presentedSession)

        #expect(reusedSession === originalSession)
        #expect(reusedSession.scrollPosition.y == 312)
        #expect(reusedSession.isEditingDetails)
        #expect(reusedSession.originalUserInfo.notes == "Saved note")
        #expect(reusedSession.entry.notes == "Unsaved replacement")
        #expect(!reusedSession.isCharacterExpanded)
        #expect(reusedSession.presentation.activeSheet == .sharing)
    }

    #if !os(macOS)
        @Test @MainActor func sheetAndInspectorMigrationsKeepTheExactPresentedSession() throws {
            let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
            let entry = AnimeEntry.template(id: 42)
            entry.notes = "Saved note"
            let state = LibraryEntryInteractionState(initialDetailHost: .inspector)
            let store = EntryDetailSessionStore()
            state.openDetails(for: entry)
            let canonicalPresentation = try #require(state.detailPresentation)
            let inspectorPresentation = try #require(state.inspectorPresentation)

            store.synchronizePresentedDetail(
                identity: state.presentedDetailEntryID,
                repository: repository,
                resolveEntry: { $0 == entry.libraryIdentity ? entry : nil }
            )
            let originalSession = try #require(store.presentedSession)
            state.detailHostDidAppear(inspectorPresentation)
            originalSession.scrollPosition.scrollTo(y: 312)
            // Opening the editor by default in its own column must not expand
            // the inspector too. Only an explicit choice crosses the boundary.
            #expect(originalSession.isEditingInColumn)
            #expect(!originalSession.isEditingDetails)
            originalSession.isEditingInColumn = false
            #expect(!originalSession.isEditingInColumn)
            originalSession.isEditingDetails = true
            originalSession.isCharacterExpanded = false
            originalSession.isStaffExpanded = true
            entry.notes = "Unsaved replacement"

            state.requestDetailHost(
                .sheet,
                migrationBlocked: false
            )
            #expect(state.detailSheetPresentation == nil)
            store.synchronizePresentedDetail(
                identity: state.presentedDetailEntryID,
                repository: repository,
                resolveEntry: { $0 == entry.libraryIdentity ? entry : nil }
            )
            #expect(store.presentedSession === originalSession)
            state.detailHostDidDisappear(inspectorPresentation, migrationBlocked: false)
            store.synchronizePresentedDetail(
                identity: state.presentedDetailEntryID,
                repository: repository,
                resolveEntry: { $0 == entry.libraryIdentity ? entry : nil }
            )

            let sheetPresentation = try #require(state.detailSheetPresentation)
            let sheetSession = try #require(store.presentedSession)
            #expect(sheetPresentation.id != inspectorPresentation.id)
            #expect(sheetPresentation.detailPresentationID == canonicalPresentation.id)
            #expect(sheetSession === originalSession)
            state.detailHostDidAppear(sheetPresentation)

            state.requestDetailHost(
                .inspector,
                migrationBlocked: false
            )
            #expect(state.inspectorPresentation == nil)
            state.detailHostDidDisappear(sheetPresentation, migrationBlocked: false)
            store.synchronizePresentedDetail(
                identity: state.presentedDetailEntryID,
                repository: repository,
                resolveEntry: { $0 == entry.libraryIdentity ? entry : nil }
            )

            let representedInspector = try #require(state.inspectorPresentation)
            let inspectorSession = try #require(store.presentedSession)
            #expect(representedInspector.id != inspectorPresentation.id)
            #expect(representedInspector.detailPresentationID == canonicalPresentation.id)
            #expect(inspectorSession === originalSession)
            #expect(inspectorSession.scrollPosition.y == 312)
            #expect(inspectorSession.isEditingDetails)
            #expect(inspectorSession.isEditingInColumn)
            #expect(!inspectorSession.isCharacterExpanded)
            #expect(inspectorSession.isStaffExpanded)
            #expect(inspectorSession.originalUserInfo.notes == "Saved note")
            #expect(inspectorSession.entry.notes == "Unsaved replacement")
            #expect(state.detailPresentation?.id == canonicalPresentation.id)
        }

        @Test @MainActor func staleHostGenerationCannotClearNestedPresentationState() throws {
            let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
            let entry = AnimeEntry.template(id: 42)
            let state = LibraryEntryInteractionState()
            let session = EntryDetailSession(entry: entry, repository: repository)
            state.openDetails(for: entry)
            let firstHostPresentation = try #require(state.detailHostPresentation)
            session.presentation = populatedPresentationState()

            state.requestDetailHost(
                .inspector,
                migrationBlocked: false
            )
            let secondHostPresentation = try #require(state.detailHostPresentation)
            #expect(firstHostPresentation.id != secondHostPresentation.id)
            session.updatePresentation(
                from: firstHostPresentation.id,
                ifCurrent: { state.isCurrentDetailHostPresentation($0) },
                { presentation in
                    presentation = EntryDetailPresentationState()
                }
            )

            assertPresentationIsPopulated(session.presentation)

            session.updatePresentation(
                from: secondHostPresentation.id,
                ifCurrent: { state.isCurrentDetailHostPresentation($0) },
                { presentation in
                    presentation = EntryDetailPresentationState()
                }
            )

            #expect(session.presentation.activeSheet == nil)
            #expect(!session.presentation.showSeasonPicker)
            #expect(!session.presentation.showSiblingSeasonWarning)
            #expect(session.presentation.episodeProgressCompletionPrompt == nil)
            #expect(session.presentation.dateUpdateSuggestion == nil)
        }
    #endif

    @Test @MainActor func changingOrClearingPresentedEntryReplacesTheSession() throws {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let firstEntry = AnimeEntry.template(id: 1)
        let secondEntry = AnimeEntry.template(id: 2)
        let entries = [firstEntry.libraryIdentity: firstEntry, secondEntry.libraryIdentity: secondEntry]
        let store = EntryDetailSessionStore()

        store.synchronizePresentedDetail(
            identity: firstEntry.libraryIdentity,
            repository: repository,
            resolveEntry: { entries[$0] }
        )
        let firstSession = try #require(store.presentedSession)

        store.synchronizePresentedDetail(
            identity: secondEntry.libraryIdentity,
            repository: repository,
            resolveEntry: { entries[$0] }
        )
        let secondSession = try #require(store.presentedSession)

        #expect(secondSession !== firstSession)
        #expect(secondSession.entryIdentity == secondEntry.libraryIdentity)

        store.synchronizePresentedDetail(
            identity: nil,
            repository: repository,
            resolveEntry: { entries[$0] }
        )
        #expect(store.presentedSession == nil)
    }

    @Test @MainActor func replacingResolvedEntryInstanceChangesTheSessionToken() throws {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let originalEntry = AnimeEntry.template(id: 42)
        let replacementEntry = AnimeEntry.template(id: 42)
        let store = EntryDetailSessionStore()

        store.synchronizePresentedDetail(
            identity: originalEntry.libraryIdentity,
            repository: repository,
            resolveEntry: { $0 == originalEntry.libraryIdentity ? originalEntry : nil }
        )
        let originalSession = try #require(store.presentedSession)

        store.synchronizePresentedDetail(
            identity: replacementEntry.libraryIdentity,
            repository: repository,
            resolveEntry: { $0 == replacementEntry.libraryIdentity ? replacementEntry : nil }
        )
        let replacementSession = try #require(store.presentedSession)

        #expect(replacementSession !== originalSession)
        #expect(replacementSession.entryIdentity == originalSession.entryIdentity)
        #expect(replacementSession.instanceID != originalSession.instanceID)
    }

    @Test @MainActor func previouslyResolvedEntryIsRevalidatedBeforeReusingSession() {
        let repository = LibraryRepository(dataProvider: DataProvider(inMemory: true))
        let entry = AnimeEntry.template(id: 42)
        let store = EntryDetailSessionStore()

        store.synchronizePresentedDetail(
            identity: entry.libraryIdentity,
            repository: repository,
            resolveEntry: { $0 == entry.libraryIdentity ? entry : nil }
        )

        let didResolve = store.synchronizePresentedDetail(
            identity: entry.libraryIdentity,
            repository: repository,
            resolveEntry: { _ in nil }
        )

        #expect(!didResolve)
        #expect(store.presentedSession == nil)
    }

    private func populatedPresentationState() -> EntryDetailPresentationState {
        EntryDetailPresentationState(
            activeSheet: .sharing,
            showSeasonPicker: true,
            showSiblingSeasonWarning: true,
            episodeProgressCompletionPrompt: .seriesWatched,
            dateUpdateSuggestion: .setFinishDateToNow
        )
    }

    private func assertPresentationIsPopulated(_ presentation: EntryDetailPresentationState) {
        #expect(presentation.activeSheet == .sharing)
        #expect(presentation.showSeasonPicker)
        #expect(presentation.showSiblingSeasonWarning)
        #expect(presentation.episodeProgressCompletionPrompt == .seriesWatched)
        #expect(presentation.dateUpdateSuggestion == .setFinishDateToNow)
    }
}

private actor BroadcastDetailRequestCounter {
    private(set) var count = 0

    func record() { count += 1 }
}

/// Holds a response past cancellation to exercise providers that finish late.
private actor HeldSessionDetailLoader {
    private(set) var requestedIDs: Set<Int> = []
    private(set) var cancelledIDs: Set<Int> = []
    private var responses: [Int: CheckedContinuation<Void, Never>] = [:]

    func load(id: Int, language: MyAnimeList.Language) async -> AnimeEntryDetailDTO {
        await waitForResponse(id: id)
        return AnimeEntryDetailDTO(language: language.rawValue, title: "Detail \(id)")
    }

    func waitForResponse(id: Int) async {
        requestedIDs.insert(id)
        await withCheckedContinuation { responses[id] = $0 }
        if Task.isCancelled { cancelledIDs.insert(id) }
    }

    func finish(id: Int) {
        responses.removeValue(forKey: id)?.resume()
    }
}
