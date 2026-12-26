//
//  WhatsNewModels.swift
//  MyAnimeList
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/5/9.
//

import Foundation
import SwiftUI

struct WhatsNewEntry: Identifiable {
    struct Action: Identifiable {
        enum Kind: Equatable {
            case refreshMetadata
            /// Clears the image cache and prefetches the library again, for releases that change
            /// which image variants are cached.
            case clearImageCache
            case openURL(URL)
        }

        let id: String
        let title: LocalizedStringResource
        let systemImage: String
        let kind: Kind
    }

    let id: String
    let version: String
    let title: LocalizedStringResource
    let summary: LocalizedStringResource
    let highlights: [LocalizedStringResource]
    let primaryAction: Action?
    let secondaryActions: [Action]

    init(
        version: String,
        title: LocalizedStringResource? = nil,
        summary: LocalizedStringResource,
        highlights: [LocalizedStringResource],
        primaryAction: Action? = nil,
        secondaryActions: [Action] = []
    ) {
        self.id = version
        self.version = version
        self.title = title ?? "Version \(version)"
        self.summary = summary
        self.highlights = highlights
        self.primaryAction = primaryAction
        self.secondaryActions = secondaryActions
    }
}

enum WhatsNewRegistry {
    private static let projectURL = URL(string: "https://github.com/samuelhe52/AniShelf")!

    private static let entriesByVersion: [String: WhatsNewEntry] = [
        "1.54": .init(
            version: "1.54",
            title: "Built-in release notes",
            summary: "AniShelf can now show selected update notes after launch and reopen them later from Settings.",
            highlights: [
                "Important release notes can now appear once after you update the app.",
                "The current release note stays available from Settings whenever this version includes one.",
                "This page can also trigger a full metadata refresh if you want to update existing entries right away."
            ],
            primaryAction: .init(
                id: "refresh-metadata",
                title: "Refresh Metadata",
                systemImage: "arrow.clockwise",
                kind: .refreshMetadata
            ),
            secondaryActions: [
                .init(
                    id: "project-github",
                    title: "AniShelf on GitHub",
                    systemImage: "arrow.up.right.square",
                    kind: .openURL(projectURL)
                )
            ]
        ),
        "1.60": .init(
            version: "1.60",
            summary:
                "This version includes multiple bug fixes and improvements. It is recommended that existing users perform a metadata refresh by tapping the action button below, as this version includes important optimizations for metadata retrieval.",
            highlights: [
                "Optimized the Details page UI: added Staff information, added an overscroll zoom effect for posters.",
                "Fixed a crash issue when converting to an animation series.",
                "Added a setting option to open the details page with a single click."
            ],
            primaryAction: .init(
                id: "refresh-metadata",
                title: "Refresh Metadata",
                systemImage: "arrow.clockwise",
                kind: .refreshMetadata
            ),
            secondaryActions: [
                .init(
                    id: "project-github",
                    title: "AniShelf on GitHub",
                    systemImage: "arrow.up.right.square",
                    kind: .openURL(projectURL)
                )
            ]
        ),
        "1.70": .init(
            version: "1.70",
            summary:
                "This version includes multiple bug fixes and improvements. It is recommended that existing users perform a metadata refresh by tapping the action button below, as this version includes important optimizations for metadata retrieval.",
            highlights: [
                "Added a rating feature: you can now rate anime in your library from 1 to 5.",
                "Added TV anime / movie filtering.",
                "Added multi-format export: you can now export your library in formats such as txt, csv, and xlsx.",
                "Added grouped display: entries can now be grouped and sorted by watch status, rating, or favorite status.",
                "Added bulk-add support: you can trigger it from the top-right button on the search screen.",
                "Fixed an issue with Staff display on the details page.",
                "Fixed an issue where some entries could not be updated after changing metadata language and refreshing metadata."
            ],
            primaryAction: .init(
                id: "refresh-metadata",
                title: "Refresh Metadata",
                systemImage: "arrow.clockwise",
                kind: .refreshMetadata
            ),
            secondaryActions: [
                .init(
                    id: "project-github",
                    title: "AniShelf on GitHub",
                    systemImage: "arrow.up.right.square",
                    kind: .openURL(projectURL)
                )
            ]
        ),
        "1.72": .init(
            version: "1.72",
            summary:
                "This version includes multiple bug fixes and improvements. It is recommended that existing users perform a metadata refresh by tapping the action button below, as this version includes important optimizations for metadata retrieval.",
            highlights: [
                "Added an option in settings to enable the rating feature, allowing the rating module to be shown or hidden on the details page.",
                "Allowed showing or hiding start/end dates for individual entries in entry detail sheet.",
                "Fixed bugs related to default poster selection."
            ],
            primaryAction: .init(
                id: "refresh-metadata",
                title: "Refresh Metadata",
                systemImage: "arrow.clockwise",
                kind: .refreshMetadata
            ),
            secondaryActions: [
                .init(
                    id: "project-github",
                    title: "AniShelf on GitHub",
                    systemImage: "arrow.up.right.square",
                    kind: .openURL(projectURL)
                )
            ]
        ),
        "1.81": .init(
            version: "1.81",
            summary:
                "This version includes multiple bug fixes and improvements.",
            highlights: [
                "Ratings are now shown directly in List and Gallery views.",
                "Optimized backup file size.",
                "Added sorting by name (A–Z)."
            ],
            primaryAction: nil,
            secondaryActions: [
                .init(
                    id: "project-github",
                    title: "AniShelf on GitHub",
                    systemImage: "arrow.up.right.square",
                    kind: .openURL(projectURL)
                )
            ]
        ),
        "1.90": .init(
            version: "1.90",
            summary:
                "This version includes multiple UX optimizations and feature improvements. It is recommended that existing users perform an info refresh by tapping the action button below so existing entries can pick up the latest metadata improvements.",
            highlights: [
                "Added optional episode-level progress tracking. To use this feature, enable it in settings.",
                "Improved watch status switching and date selection UX.",
                "Library overview now supports tap-to-toggle watched time, planned time, and total time.",
                "TMDb Proxy is now disabled by default, with improved search error UX."
            ],
            primaryAction: .init(
                id: "refresh-metadata",
                title: "Refresh Metadata",
                systemImage: "arrow.clockwise",
                kind: .refreshMetadata
            ),
            secondaryActions: [
                .init(
                    id: "project-github",
                    title: "AniShelf on GitHub",
                    systemImage: "arrow.up.right.square",
                    kind: .openURL(projectURL)
                )
            ]
        ),
        "1.91": .init(
            version: "1.91",
            summary:
                "This version includes feature updates and visual improvements.",
            highlights: [
                "On the details page, long-press an episode to view that episode's staff.",
                "On the details page, the Episodes section now shows watch progress.",
                "Added a tipping option in Settings (tips are available only in the App Store version). Thanks for your support!",
                "Updated the icon shown when loading fails."
            ],
            primaryAction: nil,
            secondaryActions: [
                .init(
                    id: "project-github",
                    title: "AniShelf on GitHub",
                    systemImage: "arrow.up.right.square",
                    kind: .openURL(projectURL)
                )
            ]
        ),
        "1.92": .init(
            version: "1.92",
            summary:
                "This version adds iCloud sync and includes UI improvements.",
            highlights: [
                "Added iCloud sync for your library and user settings. Turn it on manually in Settings.",
                "Improved the rating UI.",
                "Fixed an occasional scrolling jitter issue on the poster selection page."
            ],
            primaryAction: nil,
            secondaryActions: [
                .init(
                    id: "project-github",
                    title: "AniShelf on GitHub",
                    systemImage: "arrow.up.right.square",
                    kind: .openURL(projectURL)
                )
            ]
        ),
        "1.93": .init(
            version: "1.93",
            summary:
                "This version includes bug fixes and search improvements.",
            highlights: [
                "Batch search now supports adding by TMDb ID.",
                "Fixed a problem where info refresh could hang the app.",
                "Fixed an issue where adding certain anime could fail and occasionally crash the app.",
                "Fixed an issue where deleted entries could sometimes reappear after sync."
            ],
            primaryAction: nil,
            secondaryActions: [
                .init(
                    id: "project-github",
                    title: "AniShelf on GitHub",
                    systemImage: "arrow.up.right.square",
                    kind: .openURL(projectURL)
                )
            ]
        ),
        "1.94": .init(
            version: "1.94",
            summary:
                "This release fixes data correctness issues. Existing users should perform an info refresh by tapping the action button below so their library metadata can be corrected.",
            highlights: [
                "Fixed an issue where iCloud sync could fail when the library became very large.",
                "Reduced disk usage. Existing users can optionally clear cache and reload metadata from Settings to reclaim more storage.",
                "Added a Settings option to cache large Gallery posters (off by default)."
            ],
            primaryAction: .init(
                id: "refresh-metadata",
                title: "Refresh Metadata",
                systemImage: "arrow.clockwise",
                kind: .refreshMetadata
            ),
            secondaryActions: [
                .init(
                    id: "project-github",
                    title: "AniShelf on GitHub",
                    systemImage: "arrow.up.right.square",
                    kind: .openURL(projectURL)
                )
            ]
        ),
        "1.95": .init(
            version: "1.95",
            summary:
                "This release adds thoughtful review prompts and improves the reliability of TMDb artwork and setup.",
            highlights: [
                "AniShelf can now ask for an App Store review after sustained, meaningful use, without interrupting what you are doing.",
                "TMDb logos now support SVG artwork for sharper images.",
                "Improved TMDb API key handling at launch to avoid unnecessary setup prompts."
            ],
            primaryAction: nil,
            secondaryActions: [
                .init(
                    id: "project-github",
                    title: "AniShelf on GitHub",
                    systemImage: "arrow.up.right.square",
                    kind: .openURL(projectURL)
                )
            ]
        ),
        "1.96": .init(
            version: "1.96",
            summary: "This release improves AniShelf on iPad and larger displays.",
            highlights: [
                "AniShelf now adapts to resizable iPad windows for a more natural large-screen experience.",
                "Added a Dark Mode app icon."
            ],
            primaryAction: nil,
            secondaryActions: [
                .init(
                    id: "project-github",
                    title: "AniShelf on GitHub",
                    systemImage: "arrow.up.right.square",
                    kind: .openURL(projectURL)
                )
            ]
        ),
        "1.97": .init(
            version: "1.97",
            summary:
                "This release updates AniShelf for iOS 27 and makes sharing more flexible across iPhone and iPad.",
            highlights: [
                "Updated AniShelf for iOS 27, refined styling throughout the app, and added a soft navigation bar edge option available only on iOS 27.",
                "Enhanced sharing customization with image size, rounded corner, and export format controls.",
                "Optimized sharing for iPad windows, with wide layouts showing the preview, poster picker, and controls together."
            ],
            primaryAction: nil,
            secondaryActions: [
                .init(
                    id: "project-github",
                    title: "AniShelf on GitHub",
                    systemImage: "arrow.up.right.square",
                    kind: .openURL(projectURL)
                )
            ]
        ),
        "1.98": .init(
            version: "1.98",
            summary:
                "This release enriches entry details and makes previous updates easier to revisit. Existing users should perform an info refresh by tapping the action below so production company information can be added to existing entries.",
            highlights: [
                "Added production companies to entry details, with an option to show them instead of runtime for series and seasons.",
                "TMDb status labels now follow your selected metadata language.",
                "Open What's New from Settings to browse notes from previous releases."
            ],
            primaryAction: .init(
                id: "refresh-metadata",
                title: "Refresh Metadata",
                systemImage: "arrow.clockwise",
                kind: .refreshMetadata
            ),
            secondaryActions: [
                .init(
                    id: "project-github",
                    title: "AniShelf on GitHub",
                    systemImage: "arrow.up.right.square",
                    kind: .openURL(projectURL)
                )
            ]
        ),
        "1.99": .init(
            version: "1.99",
            summary:
                "This release adds broadcast airtimes and episode reminders, and improves iCloud Sync reliability.",
            highlights: [
                "View broadcast airtimes for eligible anime.",
                "Set reminders for each new episode as it airs.",
                "Improved iCloud Sync reliability and added Rebuild iCloud Sync in Settings to resolve certain persistent issues.",
                "Fixed a bug that could cause a crash at launch."
            ],
            primaryAction: nil,
            secondaryActions: [
                .init(
                    id: "project-github",
                    title: "AniShelf on GitHub",
                    systemImage: "arrow.up.right.square",
                    kind: .openURL(projectURL)
                )
            ]
        ),
        "1.100.0": .init(
            version: "1.100.0",
            summary:
                "This release adds flexible reminder timing and improves library performance and upgrade reliability.",
            highlights: [
                "Choose a custom reminder time before or after airtime for each anime.",
                "Airtime reminders are now more accurate overall.",
                "Selecting and deleting multiple library entries is now smoother and more efficient.",
                "Multiple performance improvements."
            ],
            primaryAction: nil,
            secondaryActions: [
                .init(
                    id: "project-github",
                    title: "AniShelf on GitHub",
                    systemImage: "arrow.up.right.square",
                    kind: .openURL(projectURL)
                )
            ]
        ),
        "1.101.0": .init(
            version: "1.101.0",
            summary:
                "This release adds multiple windows on iPad and Mac, fixes a macOS 27 search crash, and improves iCloud Sync and episode tracking.",
            highlights: [
                "Open multiple AniShelf windows on iPad and Mac, and search and browse your library independently in each window.",
                "Fixed a crash when tapping the search field on macOS 27.",
                "Improved iCloud Sync stability.",
                "Fixed automatic episode count updates for airing anime and improved some watch progress displays."
            ],
            primaryAction: nil,
            secondaryActions: [
                .init(
                    id: "project-github",
                    title: "AniShelf on GitHub",
                    systemImage: "arrow.up.right.square",
                    kind: .openURL(projectURL)
                )
            ]
        ),
        "1.102.0": .init(
            version: "1.102.0",
            summary:
                "This release adds rewatch tracking and improves iCloud Sync reliability.",
            highlights: [
                "Track each anime's rewatch status and completed rewatch count.",
                "Fixed iCloud Sync getting stuck during preparation and improved recovery after turning sync off and on again.",
                "Fixed missing information in season entries after deleting their series.",
                "Fixed episode progress resets being overwritten by older progress from other devices.",
                "Added website and privacy policy links to the About page in Settings."
            ],
            primaryAction: nil,
            secondaryActions: [
                .init(
                    id: "project-github",
                    title: "AniShelf on GitHub",
                    systemImage: "arrow.up.right.square",
                    kind: .openURL(projectURL)
                )
            ]
        ),
        "1.103.0": .init(
            version: "1.103.0",
            summary:
                "This release adds custom library categories and a default poster language preference, redesigns Settings, and improves iCloud Sync.",
            highlights: [
                "Create custom library categories and add anime to multiple categories in bulk, with iCloud sync and backup support.",
                "Added an optional sticky category strip for quick switching and drag reordering.",
                "Use posters that match the anime info language by default.",
                "Improved animations when entering and leaving multi-select mode in List view.",
                "Redesigned Settings with controls grouped by function.",
                "Improved library search and the API key entry interface.",
                "Improved iCloud Sync error messages and handling."
            ],
            primaryAction: nil,
            secondaryActions: [
                .init(
                    id: "project-github",
                    title: "AniShelf on GitHub",
                    systemImage: "arrow.up.right.square",
                    kind: .openURL(projectURL)
                )
            ]
        ),
        "1.104.0": .init(
            version: "1.104.0",
            summary:
                "This release brings AniShelf to macOS natively, adds half-star ratings and Open In shortcuts, and improves window and foldable layouts.",
            highlights: [
                "Added a native macOS app with a redesigned desktop interface and interactions.",
                "Rate anime in half-star increments, such as 4.5 stars, and drag to adjust your score.",
                "Open entries in Infuse, Kazumi, or bilibili from the detail page, and set up quick access with a swipe in List view.",
                "Each window now keeps its own category, filters, sorting, and view mode without affecting other windows.",
                "Added support for iPhone Duo.",
                "Improved library search and poster loading, and fixed library rows not updating after episode progress changes."
            ],
            primaryAction: nil,
            secondaryActions: [
                .init(
                    id: "project-github",
                    title: "AniShelf on GitHub",
                    systemImage: "arrow.up.right.square",
                    kind: .openURL(projectURL)
                )
            ]
        ),
        "1.109.1": .init(
            version: "1.109.1",
            summary: "This update brings widgets to your Mac and fixes a crash in Open In.",
            highlights: [
                "Fixed a crash when choosing an app from Open In on Mac.",
                "Improved Timeline stability when the date changes.",
                "Add widgets to your Mac desktop to see upcoming episodes, watch progress, and picks from your library.",
                "Refresh metadata for a single entry from its details page.",
                "See season and episode numbers together in Timeline, Up Next, and airing reminders."
            ],
            secondaryActions: [
                .init(
                    id: "project-github",
                    title: "AniShelf on GitHub",
                    systemImage: "arrow.up.right.square",
                    kind: .openURL(projectURL)
                )
            ]
        ),
        "1.109.0": .init(
            version: "1.109.0",
            summary: "Bring your library to your Home Screen and explore it in new ways.",
            highlights: [
                "Add widgets for upcoming episodes, watch progress, and picks from your library on iPhone, iPad, and Mac.",
                "Explore CoverFlow and entry details in an immersive landscape layout on iPhone.",
                "Expand entry details on iPad and iPhone Duo for more room to browse and edit.",
                "Refresh metadata for a single entry from its details page.",
                "See season and episode numbers together in Timeline, Up Next, and airing reminders.",
                "Enjoy improved artwork framing, haptics, and metadata updates."
            ],
            primaryAction: nil,
            secondaryActions: [
                .init(
                    id: "project-github",
                    title: "AniShelf on GitHub",
                    systemImage: "arrow.up.right.square",
                    kind: .openURL(projectURL)
                )
            ]
        ),
        "1.108.0": .init(
            version: "1.108.0",
            summary:
                "This release adds the Timeline, CoverFlow for Gallery, reduces image cache size, plus many more features & optimizations. We recommend that existing users clear and reload the image cache below to reclaim storage.",
            highlights: [
                "Gallery now features a CoverFlow design, with the classic design available in Settings.",
                "The new Timeline shows airing times for anime in your library and lets you set reminders.",
                "Bookmark individual episodes.",
                "Library search now shows matching content in results.",
                "Choose multiple categories when adding anime from TMDb.",
                "Press and hold an airing reminder notification to see more information.",
                "Added clear app icons and reduced image cache storage usage."
            ],
            primaryAction: nil,
            secondaryActions: [
                .init(
                    id: "clear-image-cache",
                    title: "Clear Image Cache and Prefetch",
                    systemImage: "photo.stack",
                    kind: .clearImageCache
                ),
                .init(
                    id: "project-github",
                    title: "AniShelf on GitHub",
                    systemImage: "arrow.up.right.square",
                    kind: .openURL(projectURL)
                )
            ]
        ),
        "1.107.0": .init(
            version: "1.107.0",
            summary:
                "This release adds a Mac screen saver and new smart category providers.",
            highlights: [
                "Added a Mac screen saver with several built-in styles and customizable layouts.",
                "Install or update the screen saver from Settings.",
                "Smart categories now support Alibaba Cloud Bailian and DeepSeek."
            ],
            primaryAction: nil,
            secondaryActions: [
                .init(
                    id: "project-github",
                    title: "AniShelf on GitHub",
                    systemImage: "arrow.up.right.square",
                    kind: .openURL(projectURL)
                )
            ]
        ),
        "1.106.0": .init(
            version: "1.106.0",
            summary:
                "This version includes feature updates and visual improvements.",
            highlights: [
                "Choose a category when adding anime, and set a default category.",
                "Remember the last app used to open each anime.",
                "Added a dark app icon on macOS and improved responsiveness when selecting library entries and viewing details.",
                "Fixed the transition animation when leaving multi-select mode."
            ],
            primaryAction: nil,
            secondaryActions: [
                .init(
                    id: "project-github",
                    title: "AniShelf on GitHub",
                    systemImage: "arrow.up.right.square",
                    kind: .openURL(projectURL)
                )
            ]
        ),
        "1.105.0": .init(
            version: "1.105.0",
            summary:
                "This release adds episode notes and smart categories, improves library performance, and makes image caching more efficient. We recommend existing users to clear and reload the image cache below to reclaim disk space.",
            highlights: [
                "Add notes for individual episodes. Existing notes are kept under Overall.",
                "Create smart categories by describing what you want, then review and select matches. Supports Apple Intelligence, OpenAI, and OpenRouter.",
                "Choose the new cinematic detail header in macOS settings.",
                "Improved List view performance for large libraries, category switching, poster loading, and Batch Add.",
                "Fixed performance issues on macOS."
            ],
            primaryAction: .init(
                id: "refresh-metadata",
                title: "Refresh Metadata",
                systemImage: "arrow.clockwise",
                kind: .refreshMetadata
            ),
            secondaryActions: [
                .init(
                    id: "clear-image-cache",
                    title: "Clear Image Cache and Prefetch",
                    systemImage: "photo.stack",
                    kind: .clearImageCache
                ),
                .init(
                    id: "project-github",
                    title: "AniShelf on GitHub",
                    systemImage: "arrow.up.right.square",
                    kind: .openURL(projectURL)
                )
            ]
        )
    ]

    static func currentEntry(for version: String) -> WhatsNewEntry? {
        entriesByVersion[version]
    }

    static func pastEntries(before version: String) -> [WhatsNewEntry] {
        entriesByVersion.values
            .filter {
                $0.version.compare(version, options: .numeric) == .orderedAscending
            }
            .sorted {
                $0.version.compare($1.version, options: .numeric) == .orderedDescending
            }
    }
}
