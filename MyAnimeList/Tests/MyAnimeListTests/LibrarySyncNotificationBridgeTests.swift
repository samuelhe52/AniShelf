//
//  LibrarySyncNotificationBridgeTests.swift
//  MyAnimeListTests
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/5/31.
//

// The iOS delegate bridge (UIKit background tasks and fetch results); the Mac bridge differs.
#if !os(macOS)
    import Testing
    import UIKit

    @testable import MyAnimeList

    @Suite(.serialized)
    @MainActor
    struct LibrarySyncNotificationBridgeTests {
        @Test func remoteNotificationWaitsForAsyncSyncResult() async throws {
            let bridge = LibrarySyncNotificationBridge()
            let previousHandler = bridge.onSyncRequested
            defer { bridge.onSyncRequested = previousHandler }
            let sync = SyncTestSuspension<UIBackgroundFetchResult>(onTimeout: .failed)
            var completionResult: UIBackgroundFetchResult?

            bridge.onSyncRequested = {
                await sync.pause("the remote notification sync")
            }

            bridge.application(
                UIApplication.shared,
                didReceiveRemoteNotification: [:],
                fetchCompletionHandler: { result in
                    completionResult = result
                }
            )

            try await waitForSyncTestCondition("the remote notification sync to pause") { sync.isWaiting }
            #expect(completionResult == nil)

            sync.resume(returning: .failed)
            try await waitForSyncTestCondition("the remote notification completion") { completionResult != nil }

            #expect(completionResult == .failed)
        }

        @Test func remoteNotificationWithoutSyncHandlerReportsNoData() async throws {
            let bridge = LibrarySyncNotificationBridge()
            let previousHandler = bridge.onSyncRequested
            defer { bridge.onSyncRequested = previousHandler }
            bridge.onSyncRequested = nil
            var completionResult: UIBackgroundFetchResult?

            bridge.application(
                UIApplication.shared,
                didReceiveRemoteNotification: [:],
                fetchCompletionHandler: { result in
                    completionResult = result
                }
            )

            try await waitForSyncTestCondition("the remote notification completion") { completionResult != nil }

            #expect(completionResult == .noData)
        }

        @Test func airingReminderRouteAcceptsOnlyAniShelfAiringReminderRequests() {
            let payload: [AnyHashable: Any] = [
                AiringReminderPayloadKey.subscriptionID: "season:100:2:200"
            ]

            #expect(
                LibrarySyncNotificationBridge.airingReminderRoute(
                    requestIdentifier: "AniShelf.AiringReminder.season-100-2-200.501",
                    userInfo: payload
                ) == "season:100:2:200"
            )
            #expect(
                LibrarySyncNotificationBridge.airingReminderRoute(
                    requestIdentifier: "CloudKit.Remote",
                    userInfo: payload
                ) == nil
            )
            #expect(
                LibrarySyncNotificationBridge.airingReminderRoute(
                    requestIdentifier: "AniShelf.AiringReminder.series-100.501",
                    userInfo: [:]
                ) == nil
            )
        }

        @Test func backgroundSyncExecutionEndsAfterOperationCompletes() async throws {
            let identifier = UIBackgroundTaskIdentifier(rawValue: 42)
            var beginCount = 0
            var endedIdentifiers: [UIBackgroundTaskIdentifier] = []
            let operation = SyncTestSuspension<Void>()
            let controller = LibrarySyncBackgroundExecutionController(
                beginBackgroundTask: { _, _ in
                    beginCount += 1
                    return identifier
                },
                endBackgroundTask: { endedIdentifiers.append($0) }
            )

            controller.run(
                onExpiration: {},
                operation: {
                    await operation.pause("the protected background sync")
                }
            )
            try await waitForSyncTestCondition("the protected background sync to pause") { operation.isWaiting }

            #expect(beginCount == 1)
            #expect(endedIdentifiers.isEmpty)

            operation.resume()
            try await waitForSyncTestCondition("the background task to end") { !endedIdentifiers.isEmpty }

            #expect(endedIdentifiers == [identifier])
        }

        @Test func backgroundSyncExecutionFailedAcquisitionCancelsWithoutRunningOperation() {
            var expirationActionCount = 0
            var endedIdentifiers: [UIBackgroundTaskIdentifier] = []
            var operationStarted = false
            let controller = LibrarySyncBackgroundExecutionController(
                beginBackgroundTask: { _, _ in .invalid },
                endBackgroundTask: { endedIdentifiers.append($0) }
            )

            controller.run(
                onExpiration: {
                    expirationActionCount += 1
                },
                operation: {
                    operationStarted = true
                }
            )
            #expect(expirationActionCount == 1)
            #expect(!operationStarted)
            #expect(endedIdentifiers.isEmpty)
        }

        @Test func backgroundSyncExecutionExpirationCancelsAndEndsOperation() async throws {
            let identifier = UIBackgroundTaskIdentifier(rawValue: 43)
            var expirationHandler: LibrarySyncBackgroundExecutionController.ExpirationHandler?
            var expirationActionCount = 0
            var endedIdentifiers: [UIBackgroundTaskIdentifier] = []
            var operationStarted = false
            var operationObservedCancellation = false
            let controller = LibrarySyncBackgroundExecutionController(
                beginBackgroundTask: { _, handler in
                    expirationHandler = handler
                    return identifier
                },
                endBackgroundTask: { endedIdentifiers.append($0) }
            )

            controller.run(
                onExpiration: {
                    expirationActionCount += 1
                },
                operation: {
                    operationStarted = true
                    do {
                        try await Task.sleep(nanoseconds: 1_000_000_000)
                    } catch {
                        operationObservedCancellation = Task.isCancelled
                    }
                }
            )
            try await waitForSyncTestCondition("the protected background sync to start") { operationStarted }

            expirationHandler?()
            try await waitForSyncTestCondition("the background sync to observe cancellation") {
                operationObservedCancellation
            }

            #expect(expirationActionCount == 1)
            #expect(operationObservedCancellation)
            #expect(endedIdentifiers == [identifier])
        }
    }
#endif
