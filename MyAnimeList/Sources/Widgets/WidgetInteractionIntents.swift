//
//  WidgetInteractionIntents.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

#if os(iOS)
    import AppIntents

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
