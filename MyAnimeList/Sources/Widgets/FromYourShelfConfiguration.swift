//
//  FromYourShelfConfiguration.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

#if os(iOS)
    import AppIntents
    import Foundation

    struct FromYourShelfConfiguration: WidgetConfigurationIntent {
        static let title: LocalizedStringResource = "From Your Shelf"

        @Parameter(title: "Category") var category: ShelfWidgetCategory?
        @Parameter(title: "Status", default: .all) var status: ShelfWidgetStatus
        @Parameter(title: "Entry Type", default: .all) var entryType: ShelfWidgetEntryType
        @Parameter(title: "Favorites Only", default: false) var favoritesOnly: Bool
        @Parameter(title: "Rotation", default: .hour) var rotation: ShelfWidgetRotation
        @Parameter(title: "Show Memories", default: true) var showMemories: Bool
    }

    struct ThreePicksConfiguration: WidgetConfigurationIntent {
        static let title: LocalizedStringResource = "Three Picks"

        @Parameter(title: "Category") var category: ShelfWidgetCategory?
        @Parameter(title: "Status", default: .all) var status: ShelfWidgetStatus
        @Parameter(title: "Entry Type", default: .all) var entryType: ShelfWidgetEntryType
        @Parameter(title: "Favorites Only", default: false) var favoritesOnly: Bool
        @Parameter(title: "Rotation", default: .hour) var rotation: ShelfWidgetRotation
    }

    protocol ShelfWidgetConfiguration: WidgetConfigurationIntent {
        static var threePicks: Bool { get }
        var category: ShelfWidgetCategory? { get }
        var status: ShelfWidgetStatus { get }
        var entryType: ShelfWidgetEntryType { get }
        var favoritesOnly: Bool { get }
        var rotation: ShelfWidgetRotation { get }
        var showMemories: Bool { get }
    }

    extension FromYourShelfConfiguration: ShelfWidgetConfiguration {
        static let threePicks = false
    }

    extension ThreePicksConfiguration: ShelfWidgetConfiguration {
        static let threePicks = true
        var showMemories: Bool { false }
    }

    extension ShelfWidgetConfiguration {
        var filter: ShelfWidgetFilter {
            ShelfWidgetFilter(
                categoryID: category?.id == ShelfWidgetCategory.allID ? nil : category?.id,
                status: status, entryType: entryType, favoritesOnly: favoritesOnly
            )
        }
    }

    extension ShelfWidgetStatus: AppEnum {
        static let typeDisplayRepresentation: TypeDisplayRepresentation = "Status"
        static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
            .all: "All Statuses",
            .planToWatch: "Plan to Watch",
            .watching: "Watching",
            .watched: "Watched",
            .dropped: "Dropped"
        ]
    }

    extension ShelfWidgetEntryType: AppEnum {
        static let typeDisplayRepresentation: TypeDisplayRepresentation = "Entry Type"
        static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
            .all: "All",
            .movies: "Movies",
            .series: "Series"
        ]
    }

    enum ShelfWidgetRotation: String, AppEnum {
        case fiveMinutes
        case fifteenMinutes
        case halfHour
        case hour
        case threeHours
        case sixHours
        case twelveHours
        case day

        static let typeDisplayRepresentation: TypeDisplayRepresentation = "Rotation"
        static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
            .fiveMinutes: "Every 5 Minutes",
            .fifteenMinutes: "Every 15 Minutes",
            .halfHour: "Every 30 Minutes",
            .hour: "Every Hour",
            .threeHours: "Every 3 Hours",
            .sixHours: "Every 6 Hours",
            .twelveHours: "Every 12 Hours",
            .day: "Every Day"
        ]

        var interval: TimeInterval {
            switch self {
            case .fiveMinutes: 300
            case .fifteenMinutes: 900
            case .halfHour: 1_800
            case .hour: 3_600
            case .threeHours: 10_800
            case .sixHours: 21_600
            case .twelveHours: 43_200
            case .day: 86_400
            }
        }
    }

    struct ShelfWidgetCategory: AppEntity {
        static let allID = "all"
        static let typeDisplayRepresentation: TypeDisplayRepresentation = "Category"
        static let defaultQuery = Query()

        let id: String
        let name: String?

        var displayRepresentation: DisplayRepresentation {
            if id == Self.allID { return "All Categories" }
            if let name { return DisplayRepresentation(title: "\(name)") }
            return "Unavailable Category"
        }

        struct Query: EntityQuery {
            func entities(for identifiers: [String]) async throws -> [ShelfWidgetCategory] {
                let categories = categoriesByID
                return identifiers.map { ShelfWidgetCategory(id: $0, name: categories[$0]) }
            }

            func suggestedEntities() async throws -> [ShelfWidgetCategory] {
                [ShelfWidgetCategory(id: allID, name: nil)]
                    + categories.map {
                        ShelfWidgetCategory(id: $0.id, name: $0.name)
                    }
            }

            func defaultResult() async -> ShelfWidgetCategory? {
                ShelfWidgetCategory(id: allID, name: nil)
            }

            private var categories: [FromYourShelfSnapshot.Category] {
                WidgetSnapshotFiles.shared.flatMap(FromYourShelfSnapshot.read)?.categories ?? []
            }

            private var categoriesByID: [String: String] {
                Dictionary(categories.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
            }
        }
    }
#endif
