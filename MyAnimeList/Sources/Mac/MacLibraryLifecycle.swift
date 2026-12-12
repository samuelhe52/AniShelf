//
//  MacLibraryLifecycle.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/10/15.
//

#if os(macOS)
    import AppKit
    import SwiftUI
    import UserNotifications
    import os

    fileprivate let macLifecycleLogger = Logger(
        subsystem: .bundleIdentifier,
        category: "LibrarySync.MacLifecycle"
    )

    /// The Mac application delegate: CloudKit pushes, airing-reminder notifications, periodic
    /// reminder refresh, and quitting.
    @MainActor
    final class LibrarySyncNotificationBridge: NSObject, NSApplicationDelegate {
        enum SyncResult { case noData, newData, failed }

        static let airingReminderRefreshActivityIdentifier =
            "com.samuelhe.MyAnimeList.airing-reminder-refresh"
        /// Matches the iOS background refresh cadence.
        static let airingReminderRefreshInterval: TimeInterval = 6 * 60 * 60

        private static var syncHandler: (@MainActor () async -> SyncResult)?
        private static var reminderRefreshActivity: NSBackgroundActivityScheduler?
        private static var sleepWakeObservers: [NSObjectProtocol] = []
        private static var activationObservers: [NSObjectProtocol] = []

        static func configureSyncHandler(_ handler: @escaping @MainActor () async -> SyncResult) {
            syncHandler = handler
        }

        /// Pushes pending edits before the Mac sleeps and catches up after it wakes, once per
        /// event and independent of how many windows are open.
        static func configureSleepAndWake(
            willSleep: @escaping @MainActor () -> Void,
            didWake: @escaping @MainActor () -> Void
        ) {
            let center = NSWorkspace.shared.notificationCenter
            sleepWakeObservers.forEach(center.removeObserver)
            sleepWakeObservers = [
                center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
                    MainActor.assumeIsolated { willSleep() }
                },
                center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
                    MainActor.assumeIsolated { didWake() }
                }
            ]
        }

        /// Runs foreground work each time the app becomes active, whether or not any library
        /// window is open; closing the last window keeps the app running (docs-ai 028).
        static func configureActivation(
            didBecomeActive: @escaping @MainActor () -> Void,
            didResignActive: @escaping @MainActor () -> Void
        ) {
            let center = NotificationCenter.default
            activationObservers.forEach(center.removeObserver)
            activationObservers = [
                center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
                    MainActor.assumeIsolated { didBecomeActive() }
                },
                center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
                    MainActor.assumeIsolated { didResignActive() }
                }
            ]
        }

        /// macOS has no BGTaskScheduler; refresh periodically while the app runs instead.
        ///
        /// Notifications already scheduled are delivered even after the app quits.
        static func updateAiringReminderBackgroundRefresh(hasSubscriptions: Bool) {
            reminderRefreshActivity?.invalidate()
            reminderRefreshActivity = nil
            guard hasSubscriptions else { return }

            let activity = NSBackgroundActivityScheduler(
                identifier: airingReminderRefreshActivityIdentifier
            )
            activity.repeats = true
            activity.interval = airingReminderRefreshInterval
            activity.tolerance = airingReminderRefreshInterval / 6
            activity.qualityOfService = .utility
            activity.schedule { completion in
                Task { @MainActor in
                    _ = await AiringReminderCoordinator.shared.refreshAll()
                    completion(.finished)
                }
            }
            reminderRefreshActivity = activity
        }

        func applicationWillFinishLaunching(_ notification: Notification) {
            // Set before launch finishes so a click that launched the app is still delivered.
            UNUserNotificationCenter.current().delegate = self
        }

        func applicationDidFinishLaunching(_ notification: Notification) {
            NSApplication.shared.registerForRemoteNotifications()
        }

        func application(
            _ application: NSApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
        ) {
            macLifecycleLogger.info("Registered for remote notifications with APNs.")
        }

        func application(
            _ application: NSApplication, didFailToRegisterForRemoteNotificationsWithError error: any Error
        ) {
            macLifecycleLogger.error(
                "Failed to register for remote notifications with APNs: \(error.localizedDescription, privacy: .public)"
            )
        }

        func application(_ application: NSApplication, didReceiveRemoteNotification userInfo: [String: Any]) {
            macLifecycleLogger.info("Received remote notification for iCloud library sync.")
            Task { _ = await Self.syncHandler?() }
        }

        /// Closing the last window keeps sync and reminder refresh running; reopen from the Dock.
        func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
            false
        }

        /// Quits without waiting on iCloud: every edit is already in the on-disk dirty queue, which
        /// the next launch uploads.
        ///
        /// One main-queue hop first lets save notifications that background contexts already
        /// posted reach the change recorder; the next launch's baseline would otherwise absorb
        /// those edits without queuing them.
        func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
            DispatchQueue.main.async {
                sender.reply(toApplicationShouldTerminate: true)
            }
            return .terminateLater
        }
    }

    extension LibrarySyncNotificationBridge {
        nonisolated func openAiringReminder(
            entryIdentityRawID: String,
            response: UNNotificationResponse
        ) async {
            await MainActor.run {
                // macOS reports no target scene: the most recently active library window opens
                // the entry, even when hidden or minimized, or a new one does when every library
                // window is closed.
                let window = MacLibraryWindows.frontmost
                AiringReminderCoordinator.shared.receiveNotificationRoute(
                    entryIdentityRawID: entryIdentityRawID,
                    targetSceneIdentifier: window?.sceneIdentifier
                )
                if let window {
                    MacLibraryWindows.bringToFront(window)
                } else {
                    NSApplication.shared.activate()
                    MacLibraryWindows.openNew()
                }
            }
        }
    }

    /// Library windows for app-level events: the one to target, and a way to open one after the
    /// last is closed.
    ///
    /// Which windows are open comes from `AppWindowCoordinator`.
    @MainActor
    enum MacLibraryWindows {
        /// SwiftUI only hands `openWindow` to views, so library windows provide it.
        private static var openWindow: OpenWindowAction?

        static func provideOpenWindow(_ openWindow: OpenWindowAction) {
            self.openWindow = openWindow
        }

        /// The most recently active library window that is still open, even if it is
        /// minimized or the app is hidden.
        static var frontmost: NSWindow? {
            guard let identifier = AppWindowCoordinator.shared.frontmostLibraryWindowID else { return nil }
            return window(with: identifier)
        }

        static func window(with identifier: String) -> NSWindow? {
            NSApplication.shared.windows.first { $0.sceneIdentifier == identifier }
        }

        static func bringToFront(_ window: NSWindow) {
            let app = NSApplication.shared
            if app.isHidden { app.unhide(nil) }
            app.activate()
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        }

        static func openNew() {
            openWindow?(id: MacWindowID.library)
        }
    }

    /// Keeps a library sync operation running while the app is hidden or the Mac idles.
    ///
    /// macOS does not suspend apps like iOS, but App Nap can throttle them and sudden
    /// termination can kill them; the activity assertion prevents both until the work ends.
    @MainActor
    final class LibrarySyncBackgroundExecutionController {
        private var operationTask: Task<Void, Never>?

        func run(
            onExpiration: @escaping @MainActor () -> Void,
            operation: @escaping @MainActor () async -> Void
        ) {
            guard operationTask == nil else { return }
            let activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep, .suddenTerminationDisabled],
                reason: "Finish iCloud Library Sync"
            )
            operationTask = Task { [weak self] in
                await operation()
                ProcessInfo.processInfo.endActivity(activity)
                self?.operationTask = nil
            }
        }
    }
#endif
