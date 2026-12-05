//
//  EntryDetailAiringReminderMenu.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/8/21.
//

import DataProvider
import SwiftUI

#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

struct EntryDetailAiringReminderContext {
    let entryIdentity: LibraryEntryIdentity
    let displayTitle: String
    let seasonNumber: Int?
    let resolvedShow: TVMazeShow?

    @MainActor
    func enable() async -> AiringReminderEnableResult? {
        guard let resolvedShow else { return nil }
        return await AiringReminderCoordinator.shared.enable(
            entryIdentity: entryIdentity,
            showID: resolvedShow.id,
            displayTitle: displayTitle,
            seasonNumber: seasonNumber
        )
    }

    @MainActor
    func disable() async {
        await AiringReminderCoordinator.shared.disable(entryIdentityRawID: entryIdentity.rawID)
    }
}

struct EntryDetailAiringReminderMenu: View {
    private let airingReminders = AiringReminderCoordinator.shared

    let context: EntryDetailAiringReminderContext
    let onPresentTiming: (AiringReminderSubscription) -> Void

    var body: some View {
        let hasReminder = airingReminders.snapshot.subscription(for: context.entryIdentity.rawID) != nil
        Menu {
            EntryDetailAiringReminderMenuItems(context: context, onPresentTiming: onPresentTiming)
        } label: {
            Label(
                EntryDetailL10n.notifications,
                systemImage: hasReminder ? "bell.badge.fill" : "bell"
            )
        }
    }
}

/// The reminder menu's items, for menus that draw their own label.
struct EntryDetailAiringReminderMenuItems: View {
    @Environment(\.openURL) private var openURL
    private let airingReminders = AiringReminderCoordinator.shared

    let context: EntryDetailAiringReminderContext
    let onPresentTiming: (AiringReminderSubscription) -> Void

    private var hasReminder: Bool {
        subscription != nil
    }

    private var subscription: AiringReminderSubscription? {
        airingReminders.snapshot.subscription(
            for: context.entryIdentity.rawID
        )
    }

    private var nextReminder: ScheduledAiringReminder? {
        airingReminders.snapshot.reminders(
            for: context.entryIdentity.rawID
        ).first
    }

    private var notificationPermissionIsDenied: Bool {
        airingReminders.snapshot.authorizationStatus == .denied
    }

    var body: some View {
        subscriptionStatus
        nextEpisodeStatus

        if notificationPermissionIsDenied {
            openNotificationSettingsButton
        }

        Divider()

        if hasReminder {
            Button {
                if let subscription { onPresentTiming(subscription) }
            } label: {
                Label("Reminder Timing", systemImage: "clock")
                if let subscription { Text(subscription.timingLabel) }
            }
            .disabled(airingReminders.isRefreshing)
            removeReminderButton
        } else {
            setReminderButton
        }
    }

    private var subscriptionStatus: some View {
        Button(action: {}) {
            Label(
                hasReminder ? EntryDetailL10n.active : EntryDetailL10n.inactive,
                systemImage: hasReminder ? "checkmark.circle.fill" : "circle"
            )
        }
        .tint(hasReminder ? .green : .primary)
        .disabled(!hasReminder)
        .keepsMenuPresentedAfterAction()
    }

    private var nextEpisodeStatus: some View {
        Button(action: {}) {
            Label(EntryDetailL10n.nextEpisode, systemImage: "calendar.badge.clock")
            if notificationPermissionIsDenied {
                Text(EntryDetailL10n.notificationsDisabled)
            } else if let nextReminder {
                Text(verbatim: nextReminder.airStamp.formatted(date: .abbreviated, time: .shortened))
            } else {
                Text(EntryDetailL10n.notSet)
            }
        }
        .disabled(!hasReminder)
        .keepsMenuPresentedAfterAction()
    }

    private var openNotificationSettingsButton: some View {
        Button {
            #if os(macOS)
                guard
                    let settingsURL = URL(
                        string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")
                else { return }
            #else
                guard let settingsURL = URL(string: UIApplication.openSettingsURLString) else { return }
            #endif
            openURL(settingsURL)
        } label: {
            Label(EntryDetailL10n.openNotificationSettings, systemImage: "gear")
        }
    }

    private var setReminderButton: some View {
        Button {
            Task { _ = await context.enable() }
        } label: {
            Label(EntryDetailL10n.enable, systemImage: "bell.badge")
        }
        .disabled(context.resolvedShow == nil || airingReminders.isRefreshing)
        .keepsMenuPresentedAfterAction()
    }

    private var removeReminderButton: some View {
        Button(
            EntryDetailL10n.disable,
            systemImage: "bell.slash",
            role: .destructive
        ) {
            Task { await context.disable() }
        }
        .tint(.red)
        .disabled(airingReminders.isRefreshing)
        .keepsMenuPresentedAfterAction()
    }
}
