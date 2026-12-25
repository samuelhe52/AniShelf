//
//  EntryOpenInMenu.swift
//  AniShelf
//
//  Created by Claude Code on behalf of Samuel He on 2026/10/20.
//

import DataProvider
import SwiftUI

#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

/// Apps the "Open In" menus can launch.
///
/// Add a case here to offer another app.
///
/// Raw values are persisted by `EntryOpenInSwipeDestination`, so keep them stable.
enum EntryOpenInApp: String, CaseIterable, Identifiable {
    case infuse
    case kazumi
    case bilibili
    case vidhub
    case youtube

    /// VidHub and YouTube are available on iOS first. Keep the Mac list unchanged
    /// until its search hand-off has been validated there as well.
    static var allCases: [Self] {
        #if os(iOS)
            [.infuse, .vidhub, .kazumi, .youtube, .bilibili]
        #else
            [.infuse, .kazumi, .bilibili]
        #endif
    }

    var id: Self { self }

    var name: LocalizedStringResource {
        switch self {
        case .infuse: "Infuse"
        case .kazumi: "Kazumi"
        case .bilibili: "bilibili"
        case .vidhub: "VidHub"
        case .youtube: "YouTube"
        }
    }

    var systemImage: String {
        switch self {
        case .infuse: "play.rectangle"
        case .kazumi, .bilibili, .vidhub, .youtube: "magnifyingglass"
        }
    }

    /// Whether the app (or its web search fallback) is available without an entry-specific link.
    @MainActor
    var isInstalled: Bool {
        #if os(iOS)
            switch self {
            case .vidhub:
                guard let url = EntryOpenInLinks.vidhubLaunchURL else { return false }
                return EntryOpenInLinks.hasHandler(for: url)
            case .bilibili, .youtube:
                // The search link falls back to the website when the app is missing.
                return true
            default:
                break
            }
        #endif
        #if os(macOS)
            let urlString = self == .bilibili ? "https://search.bilibili.com" : "\(rawValue)://"
        #else
            let urlString = "\(rawValue)://"
        #endif
        guard let url = URL(string: urlString) else { return false }
        return EntryOpenInLinks.hasHandler(for: url)
    }
}

/// What a list row's Open swipe action does: ask with the alert, or open one app directly.
///
/// Stored by raw value, so cases can be added later; a value that no longer decodes
/// reads as the `.ask` default.
enum EntryOpenInSwipeDestination: Hashable, CaseIterable, RawRepresentable {
    case ask
    case app(EntryOpenInApp)

    static var allCases: [Self] { [.ask] + EntryOpenInApp.allCases.map(Self.app) }

    init?(rawValue: String) {
        if rawValue == "ask" {
            self = .ask
        } else if let app = EntryOpenInApp(rawValue: rawValue) {
            self = .app(app)
        } else {
            return nil
        }
    }

    var rawValue: String {
        switch self {
        case .ask: "ask"
        case .app(let app): app.rawValue
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .ask: EntryOpenInL10n.askEveryTime
        case .app(let app): app.name
        }
    }
}

enum EntryOpenInChoice {
    static func swipeDestination(
        default destination: EntryOpenInSwipeDestination, entryID: LibraryEntryIdentity,
        defaults: UserDefaults = .standard
    ) -> EntryOpenInSwipeDestination {
        guard defaults.bool(forKey: .libraryOpenInRememberLastChoice),
            let rawValue = defaults.dictionary(forKey: .libraryOpenInLastChoice)?[entryID.rawID] as? String,
            let app = EntryOpenInApp(rawValue: rawValue)
        else { return destination }
        return .app(app)
    }

    static func recordSuccessfulOpen(
        _ app: EntryOpenInApp, entryID: LibraryEntryIdentity, defaults: UserDefaults = .standard
    ) {
        guard defaults.bool(forKey: .libraryOpenInRememberLastChoice) else { return }
        var choices = defaults.dictionary(forKey: .libraryOpenInLastChoice) as? [String: String] ?? [:]
        choices[entryID.rawID] = app.rawValue
        defaults.set(choices, forKey: .libraryOpenInLastChoice)
    }
}

/// Opens an entry destination, preparing search-only destinations first.
@MainActor
enum EntryOpenInLauncher {
    static func open(
        _ app: EntryOpenInApp,
        links: EntryOpenInLinks,
        entryID: LibraryEntryIdentity,
        using openURL: OpenURLAction
    ) {
        guard let url = links.launchURL(for: app) else { return }

        #if os(iOS)
            if app == .vidhub, let query = links.searchQuery {
                UIPasteboard.general.string = query
                ToastCenter.global.completionState = .completed(
                    "Copied the title. Paste it in VidHub to search."
                )
                Task { @MainActor in
                    // Let the toast appear before VidHub takes over the screen.
                    try? await Task.sleep(for: .milliseconds(500))
                    openURL(url) { accepted in
                        if accepted {
                            EntryOpenInChoice.recordSuccessfulOpen(app, entryID: entryID)
                        }
                    }
                }
                return
            }
        #endif

        openURL(url) { accepted in
            if accepted {
                EntryOpenInChoice.recordSuccessfulOpen(app, entryID: entryID)
            }
        }
    }
}

/// Destinations offered by the "Open In" menus on entry details and library context menus.
struct EntryOpenInLinks: Equatable {
    var infuseURL: URL?
    var kazumiURL: URL?
    var bilibiliURL: URL?
    var bilibiliAppURL: URL?
    var youtubeURL: URL?
    var youtubeAppURL: URL?
    var searchQuery: String?
    var homepageURL: URL?

    init(
        infuseURL: URL?,
        kazumiURL: URL?,
        bilibiliURL: URL? = nil,
        bilibiliAppURL: URL? = nil,
        homepageURL: URL?,
        youtubeURL: URL? = nil,
        youtubeAppURL: URL? = nil,
        searchQuery: String? = nil
    ) {
        self.infuseURL = infuseURL
        self.kazumiURL = kazumiURL
        self.bilibiliURL = bilibiliURL
        self.bilibiliAppURL = bilibiliAppURL
        self.youtubeURL = youtubeURL
        self.youtubeAppURL = youtubeAppURL
        self.searchQuery = searchQuery
        self.homepageURL = homepageURL
    }

    init(entry: AnimeEntry, homepageURL: URL?) {
        let query = Self.searchTitle(for: entry).trimmingCharacters(in: .whitespacesAndNewlines)
        self.init(
            infuseURL: Self.infuseURL(type: entry.type, tmdbID: entry.tmdbID),
            kazumiURL: Self.kazumiURL(query: query),
            bilibiliURL: Self.bilibiliURL(query: query),
            bilibiliAppURL: Self.bilibiliAppURL(query: query),
            homepageURL: homepageURL,
            youtubeURL: Self.youtubeURL(query: query),
            youtubeAppURL: Self.youtubeAppURL(query: query),
            searchQuery: query.isEmpty ? nil : query
        )
    }

    /// Infuse resolves library items by TMDB ID and shows a placeholder page for titles it doesn't have.
    static func infuseURL(type: AnimeType, tmdbID: Int) -> URL? {
        switch type {
        case .movie:
            URL(string: "infuse://movie/\(tmdbID)")
        case .series:
            URL(string: "infuse://series/\(tmdbID)")
        case .season(let seasonNumber, let parentSeriesID):
            URL(string: "infuse://series/\(parentSeriesID)-\(seasonNumber)")
        }
    }

    /// Kazumi looks titles up on Bangumi, which AniShelf has no IDs for, so it opens a title search instead.
    static func kazumiURL(query: String) -> URL? {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = "kazumi"
        components.host = "search"
        components.queryItems = [URLQueryItem(name: "query", value: query)]
        // URLComponents leaves `+` literal, but Kazumi's Dart parser decodes it as a space.
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }

    /// Search Chinese/Japanese catalogs with a translated series title before falling back to the display name.
    static func searchTitle(for entry: AnimeEntry) -> String {
        let series = entry.parentSeriesEntry ?? entry
        for languageKey in ["zh-CN", "ja-JP"] {
            if let title = series.nameTranslations[languageKey], !title.isEmpty {
                return title
            }
        }
        return entry.displayName
    }

    static func bilibiliURL(query: String) -> URL? {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "search.bilibili.com"
        components.path = "/all"
        components.queryItems = [URLQueryItem(name: "keyword", value: query)]
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }

    /// bilibili's app scheme is used when installed; its website search is the fallback.
    static func bilibiliAppURL(query: String) -> URL? {
        #if os(iOS)
            let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !query.isEmpty else { return nil }
            var components = URLComponents()
            components.scheme = "bilibili"
            components.host = "search"
            components.path = "/"
            components.queryItems = [URLQueryItem(name: "keyword", value: query)]
            components.percentEncodedQuery = components.percentEncodedQuery?
                .replacingOccurrences(of: "+", with: "%2B")
            return components.url
        #else
            return nil
        #endif
    }

    /// VidHub has no documented search URL scheme. Copy the title and open the app
    /// so the title can be pasted into its search field.
    static var vidhubLaunchURL: URL? {
        URL(string: "open-vidhub://")
    }

    static func youtubeURL(query: String) -> URL? {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "www.youtube.com"
        components.path = "/results"
        components.queryItems = [URLQueryItem(name: "search_query", value: query)]
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }

    /// YouTube's app scheme needs three slashes, and falls back to the web URL when
    /// the app isn't installed.
    static func youtubeAppURL(query: String) -> URL? {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = "youtube"
        components.host = ""
        components.path = "/results"
        components.queryItems = [URLQueryItem(name: "search_query", value: query)]
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }

    func url(for app: EntryOpenInApp) -> URL? {
        switch app {
        case .infuse: infuseURL
        case .kazumi: kazumiURL
        case .bilibili: bilibiliURL
        case .vidhub: searchQuery == nil ? nil : Self.vidhubLaunchURL
        case .youtube: youtubeURL
        }
    }

    /// The URL to actually open. Use an app's scheme when it is installed; otherwise
    /// use the web search link so the destination still works without the app.
    @MainActor
    func launchURL(for app: EntryOpenInApp) -> URL? {
        if app == .bilibili, let bilibiliAppURL, EntryOpenInLinks.hasHandler(for: bilibiliAppURL) {
            return bilibiliAppURL
        }
        if app == .youtube, let youtubeAppURL, EntryOpenInLinks.hasHandler(for: youtubeAppURL) {
            return youtubeAppURL
        }
        return url(for: app)
    }

    @MainActor
    func isAvailable(_ app: EntryOpenInApp) -> Bool {
        guard let url = launchURL(for: app) else { return false }
        return EntryOpenInLinks.hasHandler(for: url)
    }

    var hasAppLinks: Bool {
        EntryOpenInApp.allCases.contains { url(for: $0) != nil }
    }

    var isEmpty: Bool {
        !hasAppLinks && homepageURL == nil
    }

    /// iOS only answers for schemes listed under `LSApplicationQueriesSchemes` in Info.plist.
    @MainActor
    static func hasHandler(for url: URL) -> Bool {
        #if os(macOS)
            NSWorkspace.shared.urlForApplication(toOpen: url) != nil
        #else
            UIApplication.shared.canOpenURL(url)
        #endif
    }
}

enum EntryOpenInL10n {
    static let openIn: LocalizedStringResource = "Open In"
    /// Swipe actions size to their labels, so the swipe uses a short label.
    static let open: LocalizedStringResource = "Open"
    static let homepage: LocalizedStringResource = "Homepage"
    static let notInstalled: LocalizedStringResource = "Not Installed"
    static let askEveryTime: LocalizedStringResource = "Ask Every Time"
    static let systemImage = "arrow.up.forward.app"
}

/// Menu items for every available link.
///
/// Apps that aren't installed stay listed but disabled, so people can discover them.
struct EntryOpenInMenuItems: View {
    let links: EntryOpenInLinks
    let entryID: LibraryEntryIdentity

    var body: some View {
        ForEach(EntryOpenInApp.allCases) { app in
            if links.url(for: app) != nil {
                AppItem(app: app, links: links, entryID: entryID)
            }
        }

        if let homepageURL = links.homepageURL {
            if links.hasAppLinks {
                Divider()
            }

            Link(destination: homepageURL) {
                Label(EntryOpenInL10n.homepage, systemImage: "safari")
            }
        }
    }

    private struct AppItem: View {
        @Environment(\.openURL) private var openURL

        let app: EntryOpenInApp
        let links: EntryOpenInLinks
        let entryID: LibraryEntryIdentity

        var body: some View {
            let isInstalled = links.isAvailable(app)
            Button {
                EntryOpenInLauncher.open(app, links: links, entryID: entryID, using: openURL)
            } label: {
                Label {
                    Text(app.name)
                    if !isInstalled {
                        Text(EntryOpenInL10n.notInstalled)
                    }
                } icon: {
                    Image(systemName: app.systemImage)
                }
            }
            .disabled(!isInstalled)
        }
    }
}

/// A pending choice from a list row's Open In swipe action.
///
/// A plain button preserves native swipe sizing. The alert keeps unavailable apps
/// visible as disabled choices, unlike the confirmation dialog.
struct EntryOpenInRequest: Identifiable {
    let id = UUID()
    let entryID: LibraryEntryIdentity
    let title: String
    let links: EntryOpenInLinks

    init(entry: AnimeEntry) {
        entryID = entry.libraryIdentity
        title = entry.displayName
        links = EntryOpenInLinks(entry: entry, homepageURL: entry.linkToDetails)
    }
}

extension View {
    /// Shows the Open In alert when `request` belongs to
    /// `entryID`.
    func entryOpenInAlert(
        request: Binding<EntryOpenInRequest?>,
        entryID: LibraryEntryIdentity
    ) -> some View {
        modifier(EntryOpenInAlertModifier(request: request, entryID: entryID))
    }
}

fileprivate struct EntryOpenInAlertModifier: ViewModifier {
    @Environment(\.openURL) private var openURL
    @Binding var request: EntryOpenInRequest?
    let entryID: LibraryEntryIdentity

    func body(content: Content) -> some View {
        let presentedRequest = request?.entryID == entryID ? request : nil
        let isPresented = Binding(
            get: { presentedRequest != nil && request?.id == presentedRequest?.id },
            set: { isPresented in
                if !isPresented, request?.id == presentedRequest?.id {
                    request = nil
                }
            }
        )

        content.alert(
            Text(EntryOpenInL10n.openIn),
            isPresented: isPresented,
            presenting: presentedRequest
        ) { request in
            actions(for: request)
        } message: { request in
            Text(verbatim: request.title)
        }
    }

    @ViewBuilder
    private func actions(for request: EntryOpenInRequest) -> some View {
        ForEach(EntryOpenInApp.allCases) { app in
            appButton(app: app, links: request.links)
        }
        if let homepageURL = request.links.homepageURL {
            Button {
                openURL(homepageURL)
            } label: {
                Text(EntryOpenInL10n.homepage)
            }
            .keyboardShortcut(nil)
        }
        Button("Cancel", role: .cancel) {}
            .keyboardShortcut(.cancelAction)
    }

    @ViewBuilder
    private func appButton(app: EntryOpenInApp, links: EntryOpenInLinks) -> some View {
        if links.url(for: app) != nil {
            Button {
                EntryOpenInLauncher.open(app, links: links, entryID: entryID, using: openURL)
            } label: {
                Text(app.name)
            }
            .disabled(!links.isAvailable(app))
            .keyboardShortcut(nil)
        }
    }
}

/// A list row's Open In swipe action.
///
/// It opens the default swipe destination directly when that app can open the entry, and otherwise
/// hands the request to its alert.
struct EntryOpenInSwipeButton: View {
    @Environment(\.openURL) private var openURL
    @AppStorage(.libraryOpenInSwipeDestination)
    private var destination: EntryOpenInSwipeDestination = .ask

    let entry: AnimeEntry
    let action: (EntryOpenInRequest) -> Void

    var body: some View {
        Button {
            let request = EntryOpenInRequest(entry: entry)
            let effectiveDestination = EntryOpenInChoice.swipeDestination(
                default: destination, entryID: request.entryID
            )
            if case .app(let app) = effectiveDestination,
                request.links.isAvailable(app)
            {
                EntryOpenInLauncher.open(
                    app, links: request.links, entryID: request.entryID, using: openURL
                )
            } else {
                action(request)
            }
        } label: {
            Label(EntryOpenInL10n.open, systemImage: EntryOpenInL10n.systemImage)
        }
    }
}

/// The "Open In" submenu for library context menus.
struct EntryOpenInSubmenu: View {
    let entry: AnimeEntry

    var body: some View {
        let links = EntryOpenInLinks(entry: entry, homepageURL: entry.linkToDetails)
        if !links.isEmpty {
            Menu {
                EntryOpenInMenuItems(links: links, entryID: entry.libraryIdentity)
            } label: {
                Label(EntryOpenInL10n.openIn, systemImage: EntryOpenInL10n.systemImage)
            }
        }
    }
}

/// The "Open In" button in the entry detail quick actions row.
struct EntryDetailOpenInMenu: View {
    @Environment(\.popupPanelStyle) private var panelStyle

    let links: EntryOpenInLinks
    let entryID: LibraryEntryIdentity

    var body: some View {
        if !links.isEmpty {
            Menu {
                EntryOpenInMenuItems(links: links, entryID: entryID)
            } label: {
                PopupActionButtonLabel(systemImage: EntryOpenInL10n.systemImage)
            }
            .popupActionButtonChrome()
            .menuIndicator(panelStyle == .grouped ? .hidden : .automatic)
            .accessibilityLabel(Text(EntryOpenInL10n.openIn))
            .macHelp(Text(EntryOpenInL10n.openIn))
        }
    }
}
