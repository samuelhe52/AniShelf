//
//  AiringEpisodeNotification.swift
//  AniShelf
//
//  Created by DeepSeek Harness on behalf of Samuel He on 2026/12/2.
//

import Foundation
import UserNotifications

/// A notification action that opens the airing timeline's episode detail card.
enum AiringEpisodeNotification {
    static let categoryIdentifier = "AniShelf.AiringEpisode"
    static let viewDetailsActionIdentifier = "AniShelf.AiringEpisode.ViewDetails"

    static var category: UNNotificationCategory {
        UNNotificationCategory(
            identifier: categoryIdentifier,
            actions: [],
            intentIdentifiers: [],
            options: []
        )
    }

    static func register() {
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    /// The season/episode label and air time carried in the notification subtitle. It must
    /// distinguish seasons, unlike a bare "Episode 10".
    static func subtitle(
        seasonNumber: Int?,
        episodeNumber: Int?,
        airDate: Date? = nil
    ) -> String {
        let label: String
        if let seasonNumber, let episodeNumber {
            label = String(format: "S%02dE%02d", seasonNumber, episodeNumber)
        } else if let episodeNumber {
            label = String(format: "E%02d", episodeNumber)
        } else {
            label = String(localized: "New episode")
        }
        guard let airDate else { return label }
        return label + " · " + airDate.formatted(.dateTime.hour().minute())
    }

    /// The notification body describes the timing relative to the reminder setting.
    static func timingBody(timingOffsetMinutes: Int) -> String {
        if timingOffsetMinutes == 0 {
            return String(localized: "New episode is airing now.")
        }
        if timingOffsetMinutes < 0 {
            return String.localizedStringWithFormat(
                String(localized: "New episode airs in %lld minutes."),
                Int64(abs(timingOffsetMinutes))
            )
        }
        return String.localizedStringWithFormat(
            String(localized: "New episode aired %lld minutes ago."),
            Int64(timingOffsetMinutes)
        )
    }

    static func body(
        timingOffsetMinutes: Int,
        synopsis: String? = nil,
        includesSynopsis: Bool = false
    ) -> String {
        let timing = timingBody(timingOffsetMinutes: timingOffsetMinutes)
        guard includesSynopsis,
            let synopsis,
            !synopsis.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return timing
        }
        return timing + "\n\n" + synopsis.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Parses the route carried by an airing-episode notification. The content is optional:
    /// real reminder requests normally have only the entry, episode, and air time; a debug
    /// simulation can carry the card content as well.
    static func route(from request: UNNotificationRequest) -> AiringEpisodeNotificationRoute? {
        let content = request.content
        guard content.categoryIdentifier == categoryIdentifier else { return nil }
        let payload = content.userInfo
        guard
            let entryIdentityRawID = payload[AiringEpisodePayloadKey.entryIdentityRawID] as? String,
            let airStamp = payload[AiringEpisodePayloadKey.airStamp] as? Double
        else { return nil }

        let episodeTitle = payload[AiringEpisodePayloadKey.episodeTitle] as? String
        let overview = payload[AiringEpisodePayloadKey.overview] as? String
        let stillPath = payload[AiringEpisodePayloadKey.stillPath] as? String
        let languageCode = payload[AiringEpisodePayloadKey.languageCode] as? String
        let hasContent =
            episodeTitle?.isEmpty == false
            || overview?.isEmpty == false
            || stillPath?.isEmpty == false
        let cardContent =
            hasContent
            ? AiringTimelineContent(
                title: episodeTitle,
                overview: overview,
                stillPath: stillPath,
                languageCode: languageCode
            )
            : nil

        return AiringEpisodeNotificationRoute(
            entryIdentityRawID: entryIdentityRawID,
            seasonNumber: payload[AiringEpisodePayloadKey.seasonNumber] as? Int,
            episodeNumber: payload[AiringEpisodePayloadKey.episodeNumber] as? Int,
            airDate: Date(timeIntervalSince1970: airStamp),
            content: cardContent
        )
    }

    static func payload(for item: AiringTimelineItem) -> [AnyHashable: Any] {
        var payload: [AnyHashable: Any] = [
            AiringEpisodePayloadKey.entryIdentityRawID: item.identity.rawID,
            AiringEpisodePayloadKey.airStamp: item.airDate.timeIntervalSince1970,
        ]
        payload[AiringEpisodePayloadKey.seasonNumber] = item.seasonNumber
        payload[AiringEpisodePayloadKey.episodeNumber] = item.episodeNumber
        if let title = item.content?.title {
            payload[AiringEpisodePayloadKey.episodeTitle] = title
        }
        if let overview = item.content?.overview {
            payload[AiringEpisodePayloadKey.overview] = overview
        }
        if let stillPath = item.content?.stillPath {
            payload[AiringEpisodePayloadKey.stillPath] = stillPath
        }
        if let languageCode = item.content?.languageCode {
            payload[AiringEpisodePayloadKey.languageCode] = languageCode
        }
        return payload
    }

    #if !os(macOS) && DEBUG
        /// Schedules a visible local notification five seconds from now, for checking the
        /// long-press action in the simulator.
        @MainActor
        static func scheduleTestNotification(
            for item: AiringTimelineItem,
            timingOffsetMinutes: Int,
            showSynopsis: Bool
        ) async -> Bool {
            let center = UNUserNotificationCenter.current()
            var settings = await center.notificationSettings()
            if settings.authorizationStatus == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
                settings = await center.notificationSettings()
            }
            guard
                settings.authorizationStatus == .authorized
                    || settings.authorizationStatus == .provisional
            else { return false }

            let notification = UNMutableNotificationContent()
            notification.title = item.displayTitle
            notification.subtitle = subtitle(
                seasonNumber: item.seasonNumber,
                episodeNumber: item.episodeNumber,
                airDate: item.airDate
            )
            notification.body = body(
                timingOffsetMinutes: timingOffsetMinutes,
                synopsis: item.content?.overview,
                includesSynopsis: showSynopsis
            )
            notification.sound = .default
            notification.categoryIdentifier = categoryIdentifier
            notification.userInfo = payload(for: item)

            let delay =
                ProcessInfo.processInfo.environment["ANISHELF_AIRING_NOTIFICATION_DELAY"]
                .flatMap(Double.init) ?? 5
            let request = UNNotificationRequest(
                identifier: "AniShelf.AiringEpisode.Test.\(UUID().uuidString)",
                content: notification,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
            )
            do {
                try await center.add(request)
                return true
            } catch {
                return false
            }
        }
    #endif
}

/// A route that the notification action hands to the library window.
struct AiringEpisodeNotificationRoute: Identifiable, Equatable {
    let id = UUID()
    let entryIdentityRawID: String
    let seasonNumber: Int?
    let episodeNumber: Int?
    let airDate: Date
    let content: AiringTimelineContent?
}

enum AiringEpisodePayloadKey {
    static let entryIdentityRawID = "entryIdentityRawID"
    static let seasonNumber = "seasonNumber"
    static let episodeNumber = "episodeNumber"
    static let airStamp = "airStamp"
    static let episodeTitle = "episodeTitle"
    static let overview = "overview"
    static let stillPath = "stillPath"
    static let languageCode = "languageCode"
}
