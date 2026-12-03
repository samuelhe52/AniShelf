//
//  AiringReminderManagerTests.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/8/21.
//

import DataProvider
import Foundation
import Testing
import UserNotifications

@testable import MyAnimeList

struct AiringReminderManagerTests {
    private let now = Date(timeIntervalSince1970: 1_776_945_600)

    @Test func systemTriggerUsesAbsoluteOneShotDate() throws {
        let fireDate = Date(timeIntervalSince1970: 2_000_000_000)
        let trigger = SystemAiringReminderCenter.calendarTrigger(for: fireDate)

        #expect(!trigger.repeats)
        #expect(try #require(trigger.nextTriggerDate()) == fireDate)
    }

    @Test func systemNotificationContentUsesAnimeTitleAndNumberedEpisodeBody() {
        let request = AiringReminderRequest(
            identifier: "AniShelf.AiringReminder.series-100",
            title: "Reminder Anime",
            subtitle: AiringEpisodeNotification.subtitle(
                seasonNumber: 1,
                episodeNumber: 6,
                airDate: now.addingTimeInterval(86_400)
            ),
            body: AiringEpisodeNotification.body(timingOffsetMinutes: -15),
            subscriptionID: "series:100",
            tvMazeShowID: 70,
            seasonNumber: 1,
            episodeNumber: 6,
            airStamp: now.addingTimeInterval(86_400),
            fireDate: now.addingTimeInterval(85_500)
        )

        let content = SystemAiringReminderCenter.notificationContent(for: request)

        #expect(content.title == "Reminder Anime")
        #expect(
            content.subtitle
                == AiringEpisodeNotification.subtitle(
                    seasonNumber: 1,
                    episodeNumber: 6,
                    airDate: now.addingTimeInterval(86_400)
                ))
        #expect(content.body == AiringEpisodeNotification.body(timingOffsetMinutes: -15))
    }

    @Test func reminderRequestCarriesRichNotificationEpisodeContent() async throws {
        let defaults = makeDefaults()
        defer { removeDefaults(defaults) }
        let center = AiringReminderCenterProbe(authorizationStatus: .authorized)
        let airStamp = now.addingTimeInterval(86_400)
        let provider = EpisodeProviderProbe(
            nextEpisode: makeEpisode(season: 1, number: 9, airStamp: airStamp)
        )
        let content = AiringReminderEpisodeContent(
            title: "第9集：迷宫深处的回声",
            overview: "在迷宫最深处，众人发现了一扇被遗忘的门。",
            stillPath: "/still.jpg",
            languageCode: "ja"
        )
        let manager = AiringReminderManager(
            defaults: defaults,
            notificationCenter: center,
            now: { now },
            fetchNextEpisode: { showID in
                try await provider.nextEpisode(showID: showID)
            },
            fetchEpisodeContent: { _, _, _ in content }
        )
        let identity = LibraryEntryIdentity(entryType: .series, tmdbID: 100)

        _ = try await manager.enable(
            entryIdentity: identity,
            showID: 70,
            displayTitle: "Rich Anime",
            seasonNumber: nil
        )

        let request = try #require(await center.allRequests().first)
        #expect(request.episodeTitle == content.title)
        #expect(request.episodeOverview == content.overview)
        #expect(request.episodeStillPath == content.stillPath)
        #expect(request.episodeLanguageCode == content.languageCode)
        #expect(request.subtitle.hasPrefix("S01E09"))
    }

    @Test func managementItemsRepresentSeriesAndSeasonSubscriptionsWithNextReminders() throws {
        let series = AiringReminderSubscription(
            entryIdentityRawID: "series:100",
            tvMazeShowID: 70,
            displayTitle: "Alpha Anime",
            seasonNumber: nil
        )
        let season = AiringReminderSubscription(
            entryIdentityRawID: "season:200:2:100",
            tvMazeShowID: 71,
            displayTitle: "Beta Anime",
            seasonNumber: 2
        )
        let reminder = ScheduledAiringReminder(
            id: "AniShelf.AiringReminder.season-200",
            subscriptionID: season.id,
            seasonNumber: 2,
            episodeNumber: 1,
            airStamp: now.addingTimeInterval(86_400),
            fireDate: now.addingTimeInterval(85_500)
        )
        let snapshot = AiringReminderSnapshot(
            subscriptions: [series, season],
            scheduledReminders: [reminder]
        )

        let items = snapshot.managementItems

        #expect(items.map(\.subscription) == [series, season])
        #expect(try #require(items.first).nextReminder == nil)
        #expect(try #require(items.last).nextReminder == reminder)
    }

    @Test func deniedPermissionDoesNotCreateSubscription() async throws {
        let defaults = makeDefaults()
        defer { removeDefaults(defaults) }
        let center = AiringReminderCenterProbe(
            authorizationStatus: .notDetermined,
            authorizationAfterRequest: .denied
        )
        let manager = makeManager(defaults: defaults, center: center) { _ in nil }

        let result = try await manager.enable(
            entryIdentity: LibraryEntryIdentity(entryType: .series, tmdbID: 100),
            showID: 70,
            displayTitle: "Denied Anime",
            seasonNumber: nil
        )

        #expect(result == .denied)
        #expect((await manager.snapshot()).subscriptions.isEmpty)
        #expect(await center.allRequests().isEmpty)
    }

    @Test func authorizationRequestFailureDoesNotCreateSubscription() async {
        let defaults = makeDefaults()
        defer { removeDefaults(defaults) }
        let center = AiringReminderCenterProbe(
            authorizationStatus: .notDetermined,
            authorizationRequestFails: true
        )
        let manager = makeManager(defaults: defaults, center: center) { _ in nil }

        await #expect(throws: AiringReminderCenterProbe.Failure.self) {
            try await manager.enable(
                entryIdentity: LibraryEntryIdentity(entryType: .series, tmdbID: 100),
                showID: 70,
                displayTitle: "Unavailable Permission",
                seasonNumber: nil
            )
        }
        #expect((await manager.snapshot()).subscriptions.isEmpty)
    }

    @Test(
        arguments: [
            AiringReminderAuthorizationStatus.authorized,
            .provisional,
            .ephemeral
        ]
    )
    func everyAllowedAuthorizationSchedulesWithoutPrompt(
        authorizationStatus: AiringReminderAuthorizationStatus
    ) async throws {
        let defaults = makeDefaults()
        defer { removeDefaults(defaults) }
        let center = AiringReminderCenterProbe(authorizationStatus: authorizationStatus)
        let manager = makeManager(defaults: defaults, center: center) { _ in
            makeEpisode(season: 1, number: 1, airStamp: now.addingTimeInterval(86_400))
        }

        let result = try await manager.enable(
            entryIdentity: LibraryEntryIdentity(entryType: .series, tmdbID: 100),
            showID: 70,
            displayTitle: "Allowed Anime",
            seasonNumber: nil
        )

        #expect(result == .enabled)
        #expect(await center.authorizationRequestCount() == 0)
        #expect(await center.allRequests().count == 1)
    }

    @Test func seasonSubscriptionUsesTVMazeEpisodeNumberingAndChangingDefaultTimingRebuildsPendingRequest() async throws
    {
        let defaults = makeDefaults()
        defer { removeDefaults(defaults) }
        let center = AiringReminderCenterProbe(authorizationStatus: .authorized)
        let seasonTwoAirStamp = now.addingTimeInterval(6 * 24 * 60 * 60)
        let provider = EpisodeProviderProbe(
            nextEpisode: makeEpisode(season: 1, number: 12, airStamp: seasonTwoAirStamp)
        )
        let manager = makeManager(defaults: defaults, center: center) { showID in
            try await provider.nextEpisode(showID: showID)
        }
        let identity = LibraryEntryIdentity(
            entryType: .season(seasonNumber: 2, parentSeriesID: 100),
            tmdbID: 200
        )

        _ = try await manager.enable(
            entryIdentity: identity,
            showID: 70,
            displayTitle: "Season Two",
            seasonNumber: 2
        )
        try await manager.setDefaultTiming(.oneHourBefore)
        let requests = await center.allRequests()

        #expect(requests.first?.seasonNumber == 1)
        #expect(requests.first?.episodeNumber == 12)
        #expect(requests.first?.fireDate == seasonTwoAirStamp.addingTimeInterval(-60 * 60))
        #expect((await manager.snapshot()).defaultTiming == .oneHourBefore)
    }

    @Test func legacyLeadTimeMigratesToSignedDefaultTiming() async {
        let cases: [(legacy: Int, expected: AiringReminderTimingPreset)] = [
            (0, .atAirtime),
            (5, .fiveMinutesBefore),
            (15, .fifteenMinutesBefore),
            (30, .thirtyMinutesBefore),
            (60, .oneHourBefore)
        ]

        for testCase in cases {
            let defaults = makeDefaults()
            defaults.set(testCase.legacy, forKey: .legacyAiringReminderLeadTimeMinutes)
            let manager = makeManager(
                defaults: defaults,
                center: AiringReminderCenterProbe(authorizationStatus: .authorized)
            ) { _ in nil }

            #expect((await manager.snapshot()).defaultTiming == testCase.expected)
            #expect(
                defaults.integer(forKey: .airingReminderDefaultTimingOffsetMinutes)
                    == testCase.expected.offsetMinutes
            )
            #expect(defaults.object(forKey: .legacyAiringReminderLeadTimeMinutes) == nil)
            removeDefaults(defaults)
        }
    }

    @Test func failedDefaultTimingRebuildPreservesPreviousDefaultTimingAndPendingRequest() async throws {
        let defaults = makeDefaults()
        defer { removeDefaults(defaults) }
        defaults.set(-5, forKey: .airingReminderDefaultTimingOffsetMinutes)
        let center = AiringReminderCenterProbe(authorizationStatus: .authorized)
        let airStamp = now.addingTimeInterval(86_400)
        let manager = makeManager(defaults: defaults, center: center) { _ in
            makeEpisode(season: 1, number: 1, airStamp: airStamp)
        }

        _ = try await manager.enable(
            entryIdentity: LibraryEntryIdentity(entryType: .series, tmdbID: 100),
            showID: 70,
            displayTitle: "Rollback Anime",
            seasonNumber: nil
        )
        let previousRequests = await center.allRequests()
        await center.failNextAdds(1)

        await #expect(throws: AiringReminderManagerError.self) {
            try await manager.setDefaultTiming(.oneHourBefore)
        }

        #expect(await center.allRequests() == previousRequests)
        #expect((await manager.snapshot()).defaultTiming == .fiveMinutesBefore)
        #expect(
            defaults.integer(forKey: .airingReminderDefaultTimingOffsetMinutes) == -5
        )
    }

    @Test func customTimingPersistsIndependentlyOfDefaultAndCanBeReset() async throws {
        let defaults = makeDefaults()
        defer { removeDefaults(defaults) }
        let center = AiringReminderCenterProbe(authorizationStatus: .authorized)
        let airStamp = now.addingTimeInterval(86_400)
        let provider = EpisodeProviderProbe(nextEpisode: makeEpisode(season: 1, number: 1, airStamp: airStamp))
        let manager = makeManager(defaults: defaults, center: center) { showID in
            try await provider.nextEpisode(showID: showID)
        }
        let custom = LibraryEntryIdentity(entryType: .series, tmdbID: 100)
        let inherited = LibraryEntryIdentity(entryType: .series, tmdbID: 200)
        for identity in [custom, inherited] {
            _ = try await manager.enable(
                entryIdentity: identity, showID: 70, displayTitle: identity.rawID, seasonNumber: nil)
        }
        try await manager.setTimingOffset(90, entryIdentityRawID: custom.rawID)
        try await manager.setDefaultTiming(.oneHourBefore)
        #expect(defaults.integer(forKey: .airingReminderDefaultTimingOffsetMinutes) == -60)
        let restored = makeManager(defaults: defaults, center: center) { showID in
            try await provider.nextEpisode(showID: showID)
        }
        #expect((await restored.snapshot()).subscription(for: custom.rawID)?.timingOffsetMinutes == 90)
        #expect((await restored.snapshot()).subscription(for: inherited.rawID)?.timingOffsetMinutes == nil)
        let requests = await center.allRequests()
        #expect(requests.first { $0.subscriptionID == custom.rawID }?.fireDate == airStamp.addingTimeInterval(5400))
        #expect(requests.first { $0.subscriptionID == inherited.rawID }?.fireDate == airStamp.addingTimeInterval(-3600))
        #expect(
            requests.first { $0.subscriptionID == custom.rawID }?.body
                == AiringEpisodeNotification.body(timingOffsetMinutes: 90))

        try await restored.setDefaultTiming(.oneHourAfter)
        #expect(defaults.integer(forKey: .airingReminderDefaultTimingOffsetMinutes) == 60)
        #expect(
            (await center.allRequests()).first { $0.subscriptionID == inherited.rawID }?.fireDate
                == airStamp.addingTimeInterval(3600))
        #expect(
            (await center.allRequests()).first { $0.subscriptionID == custom.rawID }?.fireDate
                == airStamp.addingTimeInterval(5400))
        let restoredDefault = makeManager(defaults: defaults, center: center) { showID in
            try await provider.nextEpisode(showID: showID)
        }
        #expect((await restoredDefault.snapshot()).defaultTiming == .oneHourAfter)
        try await restored.setDefaultTiming(.oneHourBefore)

        try await restored.setTimingOffset(-37, entryIdentityRawID: custom.rawID)
        #expect(
            (await center.allRequests()).first { $0.subscriptionID == custom.rawID }?.fireDate
                == airStamp.addingTimeInterval(-2220))
        try await restored.setTimingOffset(0, entryIdentityRawID: custom.rawID)
        #expect((await center.allRequests()).first { $0.subscriptionID == custom.rawID }?.fireDate == airStamp)
        try await restored.setTimingOffset(nil, entryIdentityRawID: custom.rawID)
        #expect((await restored.snapshot()).subscription(for: custom.rawID)?.timingOffsetMinutes == nil)
        #expect(
            (await center.allRequests()).first { $0.subscriptionID == custom.rawID }?.fireDate
                == airStamp.addingTimeInterval(-3600))
    }

    @Test(arguments: [false, true])
    func delayedReminderSurvivesProviderAdvancingAfterBroadcast(hasNextEpisode: Bool) async throws {
        let defaults = makeDefaults()
        defer { removeDefaults(defaults) }
        let center = AiringReminderCenterProbe(authorizationStatus: .authorized)
        let airStamp = now.addingTimeInterval(3600)
        let provider = EpisodeProviderProbe(nextEpisode: makeEpisode(season: 1, number: 1, airStamp: airStamp))
        let manager = makeManager(defaults: defaults, center: center) { showID in
            try await provider.nextEpisode(showID: showID)
        }
        let identity = LibraryEntryIdentity(entryType: .series, tmdbID: 100)
        _ = try await manager.enable(
            entryIdentity: identity, showID: 70, displayTitle: "Delayed Anime", seasonNumber: nil)
        if hasNextEpisode {
            try await manager.setDefaultTiming(.oneHourAfter)
        } else {
            try await manager.setTimingOffset(90, entryIdentityRawID: identity.rawID)
        }
        let previous = await center.allRequests()
        await provider.setNextEpisode(
            hasNextEpisode ? makeEpisode(season: 1, number: 2, airStamp: airStamp.addingTimeInterval(604800)) : nil)
        let afterBroadcast = AiringReminderManager(
            defaults: defaults, notificationCenter: center,
            now: { airStamp.addingTimeInterval(1800) },
            fetchNextEpisode: { try await provider.nextEpisode(showID: $0) }
        )
        _ = try await afterBroadcast.refreshAll()
        #expect(await center.allRequests() == previous)
        let afterReminder = AiringReminderManager(
            defaults: defaults, notificationCenter: center,
            now: { airStamp.addingTimeInterval(5401) },
            fetchNextEpisode: { try await provider.nextEpisode(showID: $0) }
        )
        _ = try await afterReminder.refreshAll()
        let next = await center.allRequests()
        #expect(next.count == (hasNextEpisode ? 1 : 0))
        if hasNextEpisode { #expect(next.first?.episodeNumber == 2) }
    }

    @Test(arguments: [7200.0, -7200.0])
    func correctedAirtimeSupersedesDelayedReminder(correction: TimeInterval) async throws {
        let defaults = makeDefaults()
        defer { removeDefaults(defaults) }
        let center = AiringReminderCenterProbe(authorizationStatus: .authorized)
        let airStamp = now.addingTimeInterval(3600)
        let provider = EpisodeProviderProbe(nextEpisode: makeEpisode(season: 1, number: 1, airStamp: airStamp))
        let manager = makeManager(defaults: defaults, center: center) { try await provider.nextEpisode(showID: $0) }
        let identity = LibraryEntryIdentity(entryType: .series, tmdbID: 100)
        _ = try await manager.enable(entryIdentity: identity, showID: 70, displayTitle: "Anime", seasonNumber: nil)
        try await manager.setTimingOffset(90, entryIdentityRawID: identity.rawID)

        let correctedAirStamp = airStamp.addingTimeInterval(correction)
        await provider.setNextEpisode(makeEpisode(season: 1, number: 1, airStamp: correctedAirStamp))
        let afterOriginalBroadcast = AiringReminderManager(
            defaults: defaults, notificationCenter: center,
            now: { airStamp.addingTimeInterval(1800) },
            fetchNextEpisode: { try await provider.nextEpisode(showID: $0) }
        )
        _ = try await afterOriginalBroadcast.refreshAll()

        let requests = await center.allRequests()
        if correction > 0 {
            #expect(requests.count == 1)
            #expect(requests.first?.airStamp == correctedAirStamp)
            #expect(requests.first?.fireDate == correctedAirStamp.addingTimeInterval(5400))
        } else {
            #expect(requests.isEmpty)
        }
    }

    @Test @MainActor func failedCustomTimingRebuildRestoresChoiceAndProviderFailureKeepsRebuiltReminder() async throws {
        let defaults = makeDefaults()
        defer { removeDefaults(defaults) }
        let center = AiringReminderCenterProbe(authorizationStatus: .authorized)
        let airStamp = now.addingTimeInterval(86_400)
        let provider = EpisodeProviderProbe(nextEpisode: makeEpisode(season: 1, number: 1, airStamp: airStamp))
        let manager = makeManager(defaults: defaults, center: center) { try await provider.nextEpisode(showID: $0) }
        let identity = LibraryEntryIdentity(entryType: .series, tmdbID: 100)
        _ = try await manager.enable(entryIdentity: identity, showID: 70, displayTitle: "Anime", seasonNumber: nil)
        let previous = await center.allRequests()
        await center.failNextAdds(1)
        await #expect(throws: AiringReminderManagerError.self) {
            try await manager.setTimingOffset(90, entryIdentityRawID: identity.rawID)
        }
        #expect(await center.allRequests() == previous)
        #expect((await manager.snapshot()).subscription(for: identity.rawID)?.timingOffsetMinutes == nil)
        await provider.setFails(true)
        let coordinator = AiringReminderCoordinator.makeForTesting(manager: manager)
        #expect(await coordinator.setTimingOffset(90, entryIdentityRawID: identity.rawID))
        #expect(coordinator.lastRefreshFailed)
        #expect((await center.allRequests()).first?.fireDate == airStamp.addingTimeInterval(5400))
        #expect((await manager.snapshot()).subscription(for: identity.rawID)?.timingOffsetMinutes == 90)
    }

    @Test @MainActor func unrelatedRefreshFailureDoesNotFailSavedTimingChange() async throws {
        let defaults = makeDefaults()
        defer { removeDefaults(defaults) }
        let center = AiringReminderCenterProbe(authorizationStatus: .authorized)
        let airStamp = now.addingTimeInterval(86_400)
        let episode = makeEpisode(season: 1, number: 1, airStamp: airStamp)
        let editedProvider = EpisodeProviderProbe(nextEpisode: episode)
        let otherProvider = EpisodeProviderProbe(nextEpisode: episode)
        let manager = makeManager(defaults: defaults, center: center) { showID in
            try await (showID == 70 ? editedProvider : otherProvider).nextEpisode(showID: showID)
        }
        let editedIdentity = LibraryEntryIdentity(entryType: .series, tmdbID: 100)
        let otherIdentity = LibraryEntryIdentity(entryType: .series, tmdbID: 200)
        _ = try await manager.enable(
            entryIdentity: editedIdentity, showID: 70, displayTitle: "Edited", seasonNumber: nil)
        _ = try await manager.enable(entryIdentity: otherIdentity, showID: 80, displayTitle: "Other", seasonNumber: nil)
        let previousOtherRequest = (await center.allRequests()).first { $0.subscriptionID == otherIdentity.rawID }
        await otherProvider.setFails(true)

        let coordinator = AiringReminderCoordinator.makeForTesting(manager: manager)
        #expect(await coordinator.setTimingOffset(90, entryIdentityRawID: editedIdentity.rawID))
        #expect(coordinator.lastRefreshFailed)
        #expect(coordinator.snapshot.subscription(for: editedIdentity.rawID)?.timingOffsetMinutes == 90)
        let requests = await center.allRequests()
        #expect(
            requests.first { $0.subscriptionID == editedIdentity.rawID }?.fireDate == airStamp.addingTimeInterval(5400))
        #expect(requests.first { $0.subscriptionID == otherIdentity.rawID } == previousOtherRequest)
    }

    @Test func failedRefreshPreservesExistingRequestsAndDisableCancelsOnlyItsSubscription() async throws {
        let defaults = makeDefaults()
        defer { removeDefaults(defaults) }
        let center = AiringReminderCenterProbe(authorizationStatus: .authorized)
        let provider = EpisodeProviderProbe(
            nextEpisode: makeEpisode(
                season: 1,
                number: 6,
                airStamp: now.addingTimeInterval(86_400)
            )
        )
        let manager = makeManager(defaults: defaults, center: center) { showID in
            try await provider.nextEpisode(showID: showID)
        }
        let identity = LibraryEntryIdentity(entryType: .series, tmdbID: 100)
        let otherIdentity = LibraryEntryIdentity(entryType: .series, tmdbID: 101)

        _ = try await manager.enable(
            entryIdentity: identity,
            showID: 70,
            displayTitle: "Reminder Anime",
            seasonNumber: nil
        )
        _ = try await manager.enable(
            entryIdentity: otherIdentity,
            showID: 71,
            displayTitle: "Other Anime",
            seasonNumber: nil
        )
        let original = await center.allRequests()
        await provider.setFails(true)
        let refreshResult = try await manager.refreshAll()
        let preserved = await center.allRequests()

        #expect(refreshResult.failedSubscriptionCount == 2)
        #expect(
            preserved.sorted { $0.subscriptionID < $1.subscriptionID }
                == original.sorted { $0.subscriptionID < $1.subscriptionID }
        )

        await manager.disable(entryIdentityRawID: identity.rawID)
        #expect(await center.allRequests().map(\.subscriptionID) == [otherIdentity.rawID])
        #expect((await manager.snapshot()).subscriptions.map(\.id) == [otherIdentity.rawID])

        await manager.disable(entryIdentityRawID: otherIdentity.rawID)
        #expect(await center.allRequests().isEmpty)
        #expect((await manager.snapshot()).subscriptions.isEmpty)
    }

    @Test func remappedSeriesDisablesOnlySubscriptionsUsingPreviousShow() async throws {
        let defaults = makeDefaults()
        defer { removeDefaults(defaults) }
        let center = AiringReminderCenterProbe(authorizationStatus: .authorized)
        let manager = makeManager(defaults: defaults, center: center) { _ in
            makeEpisode(
                season: 2,
                number: 1,
                airStamp: now.addingTimeInterval(86_400)
            )
        }
        let series = LibraryEntryIdentity(entryType: .series, tmdbID: 100)
        let seasonOne = LibraryEntryIdentity(
            entryType: .season(seasonNumber: 1, parentSeriesID: 100),
            tmdbID: 200
        )
        let seasonTwo = LibraryEntryIdentity(
            entryType: .season(seasonNumber: 2, parentSeriesID: 100),
            tmdbID: 201
        )
        let currentSeason = LibraryEntryIdentity(
            entryType: .season(seasonNumber: 3, parentSeriesID: 100),
            tmdbID: 202
        )
        let unrelatedSeries = LibraryEntryIdentity(entryType: .series, tmdbID: 101)

        for (identity, showID, title, seasonNumber) in [
            (series, 70, "Series", nil),
            (seasonOne, 70, "Season One", 1),
            (seasonTwo, 70, "Season Two", 2),
            (currentSeason, 90, "Current Season", 3),
            (unrelatedSeries, 70, "Unrelated Series", nil)
        ] {
            _ = try await manager.enable(
                entryIdentity: identity,
                showID: showID,
                displayTitle: title,
                seasonNumber: seasonNumber
            )
        }

        let didDisable = await manager.disableSubscriptions(
            forSeriesTMDbID: 100,
            matchingTVMazeShowID: 70
        )

        #expect(didDisable)
        #expect(
            Set((await manager.snapshot()).subscriptions.map(\.id))
                == Set([currentSeason.rawID, unrelatedSeries.rawID])
        )
        #expect(
            Set(await center.allRequests().map(\.subscriptionID))
                == Set([currentSeason.rawID, unrelatedSeries.rawID])
        )
    }

    @Test @MainActor func disablingMissingSubscriptionDoesNotRefreshExistingSubscriptions() async throws {
        let defaults = makeDefaults()
        defer { removeDefaults(defaults) }
        let existingSubscription = AiringReminderSubscription(
            entryIdentityRawID: "series:100",
            tvMazeShowID: 70,
            displayTitle: "Existing Anime",
            seasonNumber: nil
        )
        defaults.set(
            try JSONEncoder().encode([existingSubscription]),
            forKey: .airingReminderSubscriptions
        )
        let center = AiringReminderCenterProbe(authorizationStatus: .authorized)
        let provider = EpisodeProviderProbe(
            nextEpisode: makeEpisode(
                season: 1,
                number: 1,
                airStamp: now.addingTimeInterval(86_400)
            )
        )
        let manager = makeManager(defaults: defaults, center: center) { showID in
            try await provider.nextEpisode(showID: showID)
        }
        let coordinator = AiringReminderCoordinator.makeForTesting(manager: manager)

        await coordinator.disable(entryIdentityRawID: "series:200")

        #expect(await provider.requestCount() == 0)
        #expect((await manager.snapshot()).subscriptions == [existingSubscription])
    }

    @Test func nextEpisodeOnlySchedulingRespectsCapacityAndWarnsAboutOverflow() async throws {
        let defaults = makeDefaults()
        defer { removeDefaults(defaults) }
        let subscriptions = (1...70).map { index in
            AiringReminderSubscription(
                entryIdentityRawID: "series:\(index)",
                tvMazeShowID: index,
                displayTitle: "Anime \(index)",
                seasonNumber: nil
            )
        }
        defaults.set(
            try JSONEncoder().encode(subscriptions),
            forKey: .airingReminderSubscriptions
        )
        let center = AiringReminderCenterProbe(authorizationStatus: .authorized)
        let manager = makeManager(defaults: defaults, center: center) { showID in
            makeEpisode(
                season: 1,
                number: 1,
                airStamp: now.addingTimeInterval(86_400 + TimeInterval(showID))
            )
        }

        let result = try await manager.refreshAll()
        let requests = await center.allRequests()
        let grouped = Dictionary(grouping: requests, by: \.subscriptionID)

        #expect(requests.count == AiringReminderManager.maximumPendingRequestCount)
        #expect(grouped.count == AiringReminderManager.maximumPendingRequestCount)
        #expect(grouped.values.allSatisfy { $0.count == 1 })
        #expect(requests.map(\.tvMazeShowID) == Array(1...64))
        #expect(result.warning == .queueLimit)
        #expect((await manager.snapshot()).warning == .queueLimit)
    }

    @Test func refreshBoundsConcurrentProviderRequests() async throws {
        let defaults = makeDefaults()
        defer { removeDefaults(defaults) }
        let subscriptions = (1...12).map { index in
            AiringReminderSubscription(
                entryIdentityRawID: "series:\(index)",
                tvMazeShowID: index,
                displayTitle: "Anime \(index)",
                seasonNumber: nil
            )
        }
        defaults.set(
            try JSONEncoder().encode(subscriptions),
            forKey: .airingReminderSubscriptions
        )
        let center = AiringReminderCenterProbe(authorizationStatus: .authorized)
        let provider = ConcurrentEpisodeProviderProbe(now: now)
        let manager = makeManager(defaults: defaults, center: center) { showID in
            try await provider.nextEpisode(showID: showID)
        }

        let result = try await manager.refreshAll()

        #expect(result.refreshedSubscriptionCount == subscriptions.count)
        #expect(
            await provider.maximumConcurrentRequestCount()
                == AiringReminderManager.maximumConcurrentProviderRequestCount
        )
    }

    @Test func cancellationKeepsCompletedSubscriptionRefreshes() async throws {
        let defaults = makeDefaults()
        defer { removeDefaults(defaults) }
        let fastSubscription = AiringReminderSubscription(
            entryIdentityRawID: "series:100",
            tvMazeShowID: 70,
            displayTitle: "Fast Anime",
            seasonNumber: nil
        )
        let slowSubscription = AiringReminderSubscription(
            entryIdentityRawID: "series:101",
            tvMazeShowID: 71,
            displayTitle: "Slow Anime",
            seasonNumber: nil
        )
        defaults.set(
            try JSONEncoder().encode([fastSubscription, slowSubscription]),
            forKey: .airingReminderSubscriptions
        )
        let center = AiringReminderCenterProbe(authorizationStatus: .authorized)
        try await center.add(
            makeRequest(
                for: fastSubscription,
                episode: makeEpisode(
                    season: 1,
                    number: 1,
                    airStamp: now.addingTimeInterval(86_400)
                )
            )
        )
        try await center.add(
            makeRequest(
                for: slowSubscription,
                episode: makeEpisode(
                    season: 1,
                    number: 1,
                    airStamp: now.addingTimeInterval(86_400)
                )
            )
        )
        let manager = makeManager(defaults: defaults, center: center) { showID in
            if showID == fastSubscription.tvMazeShowID {
                return makeEpisode(
                    season: 1,
                    number: 2,
                    airStamp: now.addingTimeInterval(172_800)
                )
            }
            try await Task.sleep(for: .seconds(60))
            return makeEpisode(
                season: 1,
                number: 2,
                airStamp: now.addingTimeInterval(172_800)
            )
        }

        let refresh = Task {
            try await manager.refreshAll()
        }
        let didCommitFastRefresh = await waitUntil {
            await center.allRequests().contains {
                $0.subscriptionID == fastSubscription.id && $0.episodeNumber == 2
            }
        }
        #expect(didCommitFastRefresh)

        refresh.cancel()
        do {
            _ = try await refresh.value
            Issue.record("Expected the refresh to be cancelled")
        } catch is CancellationError {
            // Expected.
        }

        let requests = await center.allRequests()
        #expect(requests.first { $0.subscriptionID == fastSubscription.id }?.episodeNumber == 2)
        #expect(requests.first { $0.subscriptionID == slowSubscription.id }?.episodeNumber == 1)
    }

    @Test func schedulingFailureRestoresPreviousPendingRequests() async throws {
        let defaults = makeDefaults()
        defer { removeDefaults(defaults) }
        let center = AiringReminderCenterProbe(authorizationStatus: .authorized)
        let provider = EpisodeProviderProbe(
            nextEpisode: makeEpisode(
                season: 1,
                number: 1,
                airStamp: now.addingTimeInterval(86_400)
            )
        )
        let manager = makeManager(defaults: defaults, center: center) { showID in
            try await provider.nextEpisode(showID: showID)
        }

        _ = try await manager.enable(
            entryIdentity: LibraryEntryIdentity(entryType: .series, tmdbID: 100),
            showID: 70,
            displayTitle: "Rollback Anime",
            seasonNumber: nil
        )
        let previousRequests = await center.allRequests()
        await provider.setNextEpisode(
            makeEpisode(season: 1, number: 2, airStamp: now.addingTimeInterval(172_800))
        )
        await center.failNextAdds(1)

        await #expect(throws: AiringReminderManagerError.self) {
            try await manager.refreshAll()
        }

        #expect(await center.allRequests() == previousRequests)
        #expect((await manager.snapshot()).warning == .schedulingFailure)
    }

    @Test func cancelAllClearsSubscriptionsRequestsAndWarning() async throws {
        let defaults = makeDefaults()
        defer { removeDefaults(defaults) }
        let center = AiringReminderCenterProbe(authorizationStatus: .authorized)
        let manager = makeManager(defaults: defaults, center: center) { _ in
            makeEpisode(season: 1, number: 1, airStamp: now.addingTimeInterval(86_400))
        }

        _ = try await manager.enable(
            entryIdentity: LibraryEntryIdentity(entryType: .series, tmdbID: 100),
            showID: 70,
            displayTitle: "Cancelable Anime",
            seasonNumber: nil
        )
        defaults.set(AiringReminderWarning.queueLimit.rawValue, forKey: .airingReminderWarning)

        await manager.cancelAll()
        let snapshot = await manager.snapshot()

        #expect(snapshot.subscriptions.isEmpty)
        #expect(snapshot.scheduledReminders.isEmpty)
        #expect(snapshot.warning == nil)
    }

    @Test func refreshRemovesRequestsOrphanedByInterruptedUnsubscribe() async throws {
        let defaults = makeDefaults()
        defer { removeDefaults(defaults) }
        let center = AiringReminderCenterProbe(authorizationStatus: .authorized)
        let identity = LibraryEntryIdentity(entryType: .series, tmdbID: 100)
        let airStamp = now.addingTimeInterval(86_400)
        let manager = makeManager(defaults: defaults, center: center) { _ in
            makeEpisode(season: 1, number: 1, airStamp: airStamp)
        }

        _ = try await manager.enable(
            entryIdentity: identity,
            showID: 70,
            displayTitle: "Interrupted Unsubscribe",
            seasonNumber: nil
        )
        defaults.set(
            try JSONEncoder().encode([AiringReminderSubscription]()),
            forKey: .airingReminderSubscriptions
        )
        let restoredManager = makeManager(defaults: defaults, center: center) { _ in nil }

        let result = try await restoredManager.refreshAll()

        #expect(result.refreshedSubscriptionCount == 0)
        #expect(await center.allRequests().isEmpty)
    }

    @Test func cancelAllDuringRefreshDoesNotRestoreCapturedReminder() async throws {
        let defaults = makeDefaults()
        defer { removeDefaults(defaults) }
        let center = AiringReminderCenterProbe(authorizationStatus: .authorized)
        let provider = EpisodeProviderProbe(
            nextEpisode: makeEpisode(
                season: 1,
                number: 1,
                airStamp: now.addingTimeInterval(86_400)
            )
        )
        let manager = makeManager(defaults: defaults, center: center) { showID in
            try await provider.nextEpisode(showID: showID)
        }
        let identity = LibraryEntryIdentity(entryType: .series, tmdbID: 100)

        _ = try await manager.enable(
            entryIdentity: identity,
            showID: 70,
            displayTitle: "Cancelable Anime",
            seasonNumber: nil
        )
        await provider.setNextEpisode(
            makeEpisode(season: 1, number: 2, airStamp: now.addingTimeInterval(172_800))
        )
        await center.pauseNextAdd()

        let refresh = Task {
            try await manager.refreshAll()
        }
        await center.waitForPausedAdd()
        await manager.cancelAll()
        await center.resumePausedAdd()
        _ = try await refresh.value

        #expect((await manager.snapshot()).subscriptions.isEmpty)
        #expect(await center.allRequests().isEmpty)
    }

    @Test @MainActor func coordinatorPrunesSubscriptionsMissingFromVisibleLibrary() async throws {
        let defaults = makeDefaults()
        defer { removeDefaults(defaults) }
        let center = AiringReminderCenterProbe(authorizationStatus: .authorized)
        let manager = makeManager(defaults: defaults, center: center) { _ in
            makeEpisode(
                season: 1,
                number: 1,
                airStamp: now.addingTimeInterval(86_400)
            )
        }
        let coordinator = AiringReminderCoordinator.makeForTesting(manager: manager)
        let retainedIdentity = LibraryEntryIdentity(entryType: .series, tmdbID: 100)
        let missingIdentity = LibraryEntryIdentity(entryType: .series, tmdbID: 200)

        for (identity, showID, title) in [
            (retainedIdentity, 70, "Retained Anime"),
            (missingIdentity, 80, "Missing Anime")
        ] {
            _ = try await manager.enable(
                entryIdentity: identity,
                showID: showID,
                displayTitle: title,
                seasonNumber: nil
            )
        }

        await coordinator.pruneSubscriptions(
            validEntryIdentityRawIDs: Set([retainedIdentity.rawID])
        )

        #expect(Set((await manager.snapshot()).subscriptions.map(\.id)) == Set([retainedIdentity.rawID]))
        #expect(Set(await center.allRequests().map(\.subscriptionID)) == Set([retainedIdentity.rawID]))
    }

    @Test @MainActor func coordinatorCancelAllClearsRefreshFailure() async throws {
        let defaults = makeDefaults()
        defer { removeDefaults(defaults) }
        let center = AiringReminderCenterProbe(authorizationStatus: .authorized)
        let provider = EpisodeProviderProbe(
            nextEpisode: makeEpisode(
                season: 1,
                number: 1,
                airStamp: now.addingTimeInterval(86_400)
            )
        )
        let manager = makeManager(defaults: defaults, center: center) { showID in
            try await provider.nextEpisode(showID: showID)
        }
        let coordinator = AiringReminderCoordinator.makeForTesting(manager: manager)

        _ = try await manager.enable(
            entryIdentity: LibraryEntryIdentity(entryType: .series, tmdbID: 100),
            showID: 70,
            displayTitle: "Cancelable Anime",
            seasonNumber: nil
        )
        await provider.setFails(true)

        #expect(!(await coordinator.refreshAll()))
        #expect(coordinator.lastRefreshFailed)

        await coordinator.cancelAll()

        #expect(!coordinator.lastRefreshFailed)
        #expect(coordinator.snapshot.subscriptions.isEmpty)
    }

    @Test @MainActor func notificationRouteIsClaimedOnlyByTargetSceneUnlessItDisconnected() {
        let defaults = makeDefaults()
        defer { removeDefaults(defaults) }
        let center = AiringReminderCenterProbe(authorizationStatus: .authorized)
        let coordinator = AiringReminderCoordinator.makeForTesting(
            manager: makeManager(defaults: defaults, center: center) { _ in nil }
        )
        let connected: (String) -> Bool = { $0 == "target" }

        coordinator.receiveNotificationRoute(entryIdentityRawID: "entry", targetSceneIdentifier: "target")
        #expect(coordinator.claimPendingRoute(forSceneIdentifier: nil, isSceneConnected: connected) == nil)
        #expect(coordinator.claimPendingRoute(forSceneIdentifier: "other", isSceneConnected: connected) == nil)
        #expect(coordinator.claimPendingRoute(forSceneIdentifier: "target", isSceneConnected: connected) == "entry")
        #expect(coordinator.claimPendingRoute(forSceneIdentifier: "target", isSceneConnected: connected) == nil)

        coordinator.receiveNotificationRoute(entryIdentityRawID: "entry", targetSceneIdentifier: "closed")
        #expect(coordinator.claimPendingRoute(forSceneIdentifier: "other", isSceneConnected: connected) == "entry")
    }

    private func makeManager(
        defaults: UserDefaults,
        center: AiringReminderCenterProbe,
        fetchNextEpisode: @escaping @Sendable (Int) async throws -> TVMazeNextEpisodeAiring?
    ) -> AiringReminderManager {
        AiringReminderManager(
            defaults: defaults,
            notificationCenter: center,
            now: { now },
            fetchNextEpisode: fetchNextEpisode
        )
    }

    private func makeDefaults() -> UserDefaults {
        let suiteName = "AiringReminderManagerTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defaults.set(suiteName, forKey: "AiringReminderManagerTests.SuiteName")
        return defaults
    }

    private func removeDefaults(_ defaults: UserDefaults) {
        guard let suiteName = defaults.string(forKey: "AiringReminderManagerTests.SuiteName") else {
            return
        }
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func makeRequest(
        for subscription: AiringReminderSubscription,
        episode: TVMazeNextEpisodeAiring
    ) -> AiringReminderRequest {
        AiringReminderRequest(
            identifier: "AniShelf.AiringReminder.\(subscription.id.replacingOccurrences(of: ":", with: "-"))",
            title: subscription.displayTitle,
            body: "Test reminder",
            subscriptionID: subscription.id,
            tvMazeShowID: subscription.tvMazeShowID,
            seasonNumber: episode.seasonNumber,
            episodeNumber: episode.episodeNumber,
            airStamp: episode.airStamp,
            fireDate: episode.airStamp.addingTimeInterval(-15 * 60)
        )
    }

    private func waitUntil(
        _ condition: @escaping @Sendable () async -> Bool
    ) async -> Bool {
        for _ in 0..<500 {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(1))
        }
        return false
    }
}

private actor AiringReminderCenterProbe: AiringReminderCenter {
    enum Failure: Error {
        case unavailable
    }

    private var status: AiringReminderAuthorizationStatus
    private let authorizationAfterRequest: AiringReminderAuthorizationStatus
    private let authorizationRequestFails: Bool
    private var requests: [String: AiringReminderRequest] = [:]
    private var requestCount = 0
    private var addFailuresRemaining = 0
    private var pausesNextAdd = false
    private var isAddPaused = false
    private var pausedAddWaiter: CheckedContinuation<Void, Never>?
    private var pausedAddContinuation: CheckedContinuation<Void, Never>?

    init(
        authorizationStatus: AiringReminderAuthorizationStatus,
        authorizationAfterRequest: AiringReminderAuthorizationStatus? = nil,
        authorizationRequestFails: Bool = false
    ) {
        status = authorizationStatus
        self.authorizationAfterRequest = authorizationAfterRequest ?? authorizationStatus
        self.authorizationRequestFails = authorizationRequestFails
    }

    func authorizationStatus() -> AiringReminderAuthorizationStatus {
        status
    }

    func requestAuthorization() throws -> Bool {
        requestCount += 1
        if authorizationRequestFails { throw Failure.unavailable }
        status = authorizationAfterRequest
        return status.allowsScheduling
    }

    func pendingRequests() -> [AiringReminderRequest] {
        requests.values.sorted { $0.fireDate < $1.fireDate }
    }

    func add(_ request: AiringReminderRequest) async throws {
        if pausesNextAdd {
            pausesNextAdd = false
            isAddPaused = true
            pausedAddWaiter?.resume()
            pausedAddWaiter = nil
            await withCheckedContinuation { continuation in
                pausedAddContinuation = continuation
            }
            isAddPaused = false
        }
        if addFailuresRemaining > 0 {
            addFailuresRemaining -= 1
            throw Failure.unavailable
        }
        requests[request.identifier] = request
    }

    func removePendingRequests(withIdentifiers identifiers: [String]) {
        for identifier in identifiers {
            requests.removeValue(forKey: identifier)
        }
    }

    func allRequests() -> [AiringReminderRequest] {
        requests.values.sorted { $0.fireDate < $1.fireDate }
    }

    func authorizationRequestCount() -> Int {
        requestCount
    }

    func failNextAdds(_ count: Int) {
        addFailuresRemaining = count
    }

    func pauseNextAdd() {
        pausesNextAdd = true
    }

    func waitForPausedAdd() async {
        guard !isAddPaused else { return }
        await withCheckedContinuation { continuation in
            pausedAddWaiter = continuation
        }
    }

    func resumePausedAdd() {
        pausedAddContinuation?.resume()
        pausedAddContinuation = nil
    }
}

private actor EpisodeProviderProbe {
    enum Failure: Error {
        case unavailable
    }

    private var storedNextEpisode: TVMazeNextEpisodeAiring?
    private var fails = false
    private var requests = 0

    init(nextEpisode: TVMazeNextEpisodeAiring?) {
        storedNextEpisode = nextEpisode
    }

    func setFails(_ newValue: Bool) {
        fails = newValue
    }

    func setNextEpisode(_ newValue: TVMazeNextEpisodeAiring?) {
        storedNextEpisode = newValue
    }

    func nextEpisode(showID: Int) throws -> TVMazeNextEpisodeAiring? {
        requests += 1
        guard !fails else { throw Failure.unavailable }
        return storedNextEpisode
    }

    func requestCount() -> Int {
        requests
    }
}

private actor ConcurrentEpisodeProviderProbe {
    private let now: Date
    private var activeRequestCount = 0
    private var maximumActiveRequestCount = 0

    init(now: Date) {
        self.now = now
    }

    func nextEpisode(showID: Int) async throws -> TVMazeNextEpisodeAiring? {
        activeRequestCount += 1
        maximumActiveRequestCount = max(maximumActiveRequestCount, activeRequestCount)
        defer { activeRequestCount -= 1 }

        try await Task.sleep(for: .milliseconds(50))
        return makeEpisode(
            season: 1,
            number: 1,
            airStamp: now.addingTimeInterval(86_400 + TimeInterval(showID))
        )
    }

    func maximumConcurrentRequestCount() -> Int {
        maximumActiveRequestCount
    }
}

fileprivate func makeEpisode(
    season: Int?,
    number: Int?,
    airStamp: Date
) -> TVMazeNextEpisodeAiring {
    TVMazeNextEpisodeAiring(
        seasonNumber: season,
        episodeNumber: number,
        airStamp: airStamp
    )
}

struct AiringTimelineContentTests {
    @Test func genericEpisodeTitlesAreDetected() {
        #expect(AiringTimelineContent.genericEpisodeNumber(in: "Episode 10") == 10)
        #expect(AiringTimelineContent.genericEpisodeNumber(in: "episode 3") == 3)
        #expect(AiringTimelineContent.genericEpisodeNumber(in: "第9集") == 9)
        #expect(AiringTimelineContent.genericEpisodeNumber(in: "第 12 話") == 12)
        #expect(AiringTimelineContent.genericEpisodeNumber(in: "第10话") == 10)
        #expect(AiringTimelineContent.isGenericEpisodeTitle("Episode 10"))
        #expect(AiringTimelineContent.isGenericEpisodeTitle(nil) == false)
        #expect(AiringTimelineContent.isGenericEpisodeTitle("") == false)
    }

    @Test func realEpisodeTitlesAreNotTreatedAsGeneric() {
        #expect(AiringTimelineContent.genericEpisodeNumber(in: "Episode 10: The Return") == nil)
        #expect(AiringTimelineContent.genericEpisodeNumber(in: "第9集：迷宫深处的回声") == nil)
        #expect(AiringTimelineContent.genericEpisodeNumber(in: "The Tenth Episode") == nil)
        #expect(AiringTimelineContent.isGenericEpisodeTitle("迷宫深处的回声") == false)
    }
}
