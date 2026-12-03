//
//  LibrarySyncNotificationBridge+AiringReminders.swift
//  AniShelf
//
//  Created by Claude Code on behalf of Samuel He on 2026/10/16.
//

import UserNotifications

/// Airing-reminder notification handling shared by the iOS and Mac app delegates. Each
/// platform supplies `openAiringReminder(entryIdentityRawID:response:)` to pick the window.
extension LibrarySyncNotificationBridge: UNUserNotificationCenterDelegate {
    nonisolated static func airingReminderRoute(
        requestIdentifier: String,
        userInfo: [AnyHashable: Any]
    ) -> String? {
        guard requestIdentifier.hasPrefix(AiringReminderManager.requestIdentifierPrefix) else {
            return nil
        }
        return userInfo[AiringReminderPayloadKey.subscriptionID] as? String
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        if notification.request.content.categoryIdentifier
            == AiringEpisodeNotification.categoryIdentifier
        {
            return [.banner, .list, .sound]
        }
        guard
            notification.request.identifier.hasPrefix(
                AiringReminderManager.requestIdentifierPrefix
            )
        else {
            return []
        }
        return [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let request = response.notification.request

        if response.actionIdentifier == AiringEpisodeNotification.viewDetailsActionIdentifier,
            let route = AiringEpisodeNotification.route(from: request)
        {
            await openAiringEpisodeDetails(route: route, response: response)
            return
        }

        if let route = AiringEpisodeNotification.route(from: request) {
            // Long-pressing shows the rich episode card. Tapping the notification opens the
            // full native episode detail page.
            await openAiringEpisodeDetails(route: route, response: response)
            return
        }

        guard
            let entryIdentityRawID = Self.airingReminderRoute(
                requestIdentifier: request.identifier,
                userInfo: request.content.userInfo
            )
        else {
            return
        }
        await openAiringReminder(entryIdentityRawID: entryIdentityRawID, response: response)
    }
}
