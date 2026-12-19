//
//  WidgetURLReceiver.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

import Observation
import SwiftUI

#if os(iOS)
    import AppIntents
#endif

#if os(iOS) || !ANISHELF_LAB
    struct WidgetURLReceiver: ViewModifier {
        let isLibraryFixture: Bool
        @Environment(\.windowSceneIdentifier) private var sceneIdentifier
        @State private var pendingRoute: WidgetRoute?

        func body(content: Content) -> some View {
            content
                #if os(iOS)
                    .handlesExternalEvents(
                        preferring: [OpenWidgetTimelineIntent.sceneContentIdentifier], allowing: ["*"]
                    )
                    .onAppIntentExecution(OpenWidgetTimelineIntent.self) { _ in routeInScene(.timeline) }
                #else
                    .handlesExternalEvents(
                        preferring: AppWindowCoordinator.shared.isFrontmostLibraryWindow(sceneIdentifier)
                            ? ["anishelf://"] : [],
                        allowing: ["*"]
                    )
                #endif
                .onOpenURL { url in
                    guard let route = WidgetRoute(url: url) else { return }
                    routeInScene(route)
                }
                .onChange(of: sceneIdentifier) {
                    if let pendingRoute { routeInScene(pendingRoute) }
                }
        }

        private func routeInScene(_ route: WidgetRoute) {
            // Installed widgets still refer to the real library during a synthetic launch.
            guard !isLibraryFixture else { return }
            guard let sceneIdentifier else {
                // A cold launch may deliver the event before the window probe registers this scene.
                pendingRoute = route
                return
            }
            pendingRoute = nil
            #if os(macOS)
                if let window = MacLibraryWindows.window(with: sceneIdentifier) {
                    MacLibraryWindows.bringToFront(window)
                }
            #endif
            WidgetRouteCoordinator.shared.receive(route, target: sceneIdentifier)
        }
    }

    /// The library may appear after the URL was delivered, for example after checking the API key.
    struct WidgetRouteHandler: ViewModifier {
        @Environment(\.windowSceneIdentifier) private var sceneIdentifier
        private let routes = WidgetRouteCoordinator.shared
        let open: (WidgetRouteCoordinator.Request) -> Void

        func body(content: Content) -> some View {
            content
                .onChange(of: routes.pending, initial: true) { claim() }
                .onChange(of: sceneIdentifier) { claim() }
                .onChange(of: AppWindowCoordinator.shared.registeredWindowIDs) {
                    // Let a disconnected scene leave the platform's list before falling back.
                    Task { @MainActor in claim() }
                }
        }

        private func claim() {
            #if os(macOS)
                guard let sceneIdentifier else { return }
            #endif
            if let request = routes.claim(for: sceneIdentifier, isSceneConnected: WindowScenes.canReceiveRoute) {
                open(request)
            }
        }
    }
#endif

@MainActor @Observable
final class WidgetRouteCoordinator {
    static let shared = WidgetRouteCoordinator()

    struct Request: Equatable {
        let token = UUID()
        let route: WidgetRoute
        let target: String?
    }

    private(set) var pending: Request?

    func receive(_ route: WidgetRoute, target: String?) {
        pending = Request(route: route, target: target)
    }

    func claim(
        for scene: String?, isSceneConnected: (String) -> Bool
    ) -> Request? {
        guard let pending else { return nil }
        if let target = pending.target, isSceneConnected(target), scene != target { return nil }
        if let scene, !isSceneConnected(scene) { return nil }
        self.pending = nil
        return pending
    }
}

extension WidgetRoute.Episode {
    @MainActor
    func resolve(in store: LibraryStore) async -> AiringTimelineRow? {
        let timeline = AiringTimelineStore.shared
        if let row = row(in: timeline.content) { return row }
        let query = store.airingTimelineQuery(entries: store.airingTimelineEntries)
        await timeline.open(query: query, fetcher: store.infoFetcher)
        guard !Task.isCancelled else { return nil }
        // The page or foreground refresh can already own the requests this open skipped.
        let waitingForRow = Observations {
            timeline.isRefreshing && row(in: timeline.content) == nil
        }
        for await waiting in waitingForRow where !waiting {
            break
        }
        return row(in: timeline.content)
    }

    func row(in content: AiringTimelineContent?) -> AiringTimelineRow? {
        let id = AiringTimelineRow.ID(
            seriesID: seriesID, seasonNumber: seasonNumber, episodeNumber: episodeNumber
        )
        return content?.days.lazy.flatMap(\.rows).first { $0.id == id && $0.entryID.rawID == entryID }
    }
}
