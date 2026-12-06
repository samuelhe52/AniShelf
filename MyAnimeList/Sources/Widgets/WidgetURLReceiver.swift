//
//  WidgetURLReceiver.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

#if os(iOS)
    import AppIntents
    import SwiftUI

    struct WidgetURLReceiver: ViewModifier {
        @Environment(\.windowSceneIdentifier) private var sceneIdentifier
        @State private var pendingRoute: WidgetRoute?

        func body(content: Content) -> some View {
            content
                .handlesExternalEvents(preferring: [OpenWidgetTimelineIntent.sceneContentIdentifier], allowing: ["*"])
                .onAppIntentExecution(OpenWidgetTimelineIntent.self) { _ in routeInScene(.timeline) }
                .onOpenURL { url in
                    guard let route = WidgetRoute(url: url) else { return }
                    routeInScene(route)
                }
                .onChange(of: sceneIdentifier) {
                    if let pendingRoute { routeInScene(pendingRoute) }
                }
        }

        private func routeInScene(_ route: WidgetRoute) {
            guard let sceneIdentifier else {
                // A cold launch may deliver the event before the window probe registers this scene.
                pendingRoute = route
                return
            }
            pendingRoute = nil
            WidgetRouteCoordinator.shared.receive(route, target: sceneIdentifier)
        }
    }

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
        func row(in content: AiringTimelineContent?) -> AiringTimelineRow? {
            let id = AiringTimelineRow.ID(
                seriesID: seriesID, seasonNumber: seasonNumber, episodeNumber: episodeNumber
            )
            return content?.days.lazy.flatMap(\.rows).first { $0.id == id && $0.entryID.rawID == entryID }
        }
    }
#endif
