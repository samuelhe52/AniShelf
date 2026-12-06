//
//  WidgetInteractionIntents.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

#if os(iOS)
    import AppIntents

    /// Installed by the app at startup, including a headless launch for a widget action.
    @MainActor
    enum WidgetIntentActions {
        static var recordEpisode: ((String, Int, Int) async throws -> Void)?
    }

    @available(iOS 27.0, *)
    struct AddWidgetEpisodeIntent: AppIntent {
        static let title: LocalizedStringResource = "Add One Episode"
        static let isDiscoverable = false
        static var supportedModes: IntentModes { .background }
        static var allowedExecutionTargets: IntentExecutionTargets { .main }

        @Parameter(title: "Library Entry") var entryID: String
        @Parameter(title: "Season Number") var season: Int
        @Parameter(title: "Episode Number") var episode: Int

        init() {}

        init(entryID: String, season: Int, episode: Int) {
            self.entryID = entryID
            self.season = season
            self.episode = episode
        }

        @MainActor
        func perform() async throws -> some IntentResult {
            guard let recordEpisode = WidgetIntentActions.recordEpisode else {
                throw AppIntentError.Unrecoverable.featureCurrentlyRestricted
            }
            try await recordEpisode(entryID, season, episode)
            return .result()
        }
    }

    enum WidgetOpenDestination: String, AppEnum {
        case timeline

        static let typeDisplayRepresentation: TypeDisplayRepresentation = "AniShelf Screen"
        static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [.timeline: "Timeline"]
    }

    struct OpenWidgetTimelineIntent: OpenIntent, TargetContentProvidingIntent {
        static let title: LocalizedStringResource = "Open Timeline"
        static let isDiscoverable = false
        static let sceneContentIdentifier = "OpenWidgetTimelineIntent"
        static var supportedModes: IntentModes { .foreground }

        @available(iOS 27.0, *)
        static var allowedExecutionTargets: IntentExecutionTargets { .main }

        @Parameter(title: "Screen") var target: WidgetOpenDestination

        var contentIdentifier: String { Self.sceneContentIdentifier }

        init() {}

        init(target: WidgetOpenDestination) {
            self.target = target
        }

    }
#endif
