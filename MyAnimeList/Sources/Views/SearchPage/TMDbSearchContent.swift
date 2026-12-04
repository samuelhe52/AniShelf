//
//  TMDbSearchContent.swift
//  MyAnimeList
//
//  Created by Samuel He on 2025/10/5.
//

import Collections
import DataProvider
import SwiftUI

/// View responsible for displaying TMDb search results and handling TMDb-specific interactions.
struct TMDbSearchContent: View {
    @Environment(TMDbSearchService.self) private var tmdbSearchService: TMDbSearchService
    @Binding var language: Language
    @Binding var categoryIDs: Set<LibraryCategory.ID>

    let onRetry: () -> Void
    let onDuplicateTapped: (LibraryEntryIdentity) -> Void
    let checkDuplicate: (LibraryEntryIdentity) -> Bool

    var body: some View {
        VStack {
            switch tmdbSearchService.status {
            case .loaded:
                #if os(macOS)
                    // The Mac search page shows the language beside its search field, and an
                    // empty state centered in the sheet rather than as a list row.
                    if hasNoResults {
                        noResultsView
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        List {
                            results
                        }
                        .scrollContentBackground(.hidden)
                    }
                #else
                    List {
                        languagePicker
                            .listRowBackground(Color.clear)
                        results
                    }
                    .scrollContentBackground(.hidden)
                #endif
            case .loading:
                Spacer()
                ProgressView()
                Spacer()
            case .error(let error):
                Spacer()
                VStack {
                    Button("Reload", systemImage: "arrow.clockwise.circle", action: onRetry)
                        .padding(.bottom)
                    Group {
                        Text("An error occurred while loading results.")
                        Text("Check your internet connection.")
                        Text("Error: \(error.localizedDescription)")
                    }
                    .font(.footnote)
                    tmdbProxyTip
                        .padding(.top, 4)
                }
                .multilineTextAlignment(.center)
                Spacer()
            }
        }
        .listStyle(.inset)
        .safeAreaInset(edge: .bottom) {
            submitMenu
                .offset(y: -30)
        }
        .animation(.default, value: tmdbSearchService.status)
    }

    @ViewBuilder
    private var languagePicker: some View {
        Picker("Language", selection: $language) {
            ForEach(Language.allCases, id: \.rawValue) { language in
                Text(language.localizedStringResource).tag(language)
            }
        }
    }

    private var hasNoResults: Bool {
        tmdbSearchService.movieResults.isEmpty && tmdbSearchService.seriesResults.isEmpty
    }

    private var noResultsView: some View {
        ContentUnavailableView(
            "No Results",
            systemImage: "magnifyingglass",
            description: Text("Try a different search term")
        )
    }

    @ViewBuilder
    private var results: some View {
        if hasNoResults {
            noResultsView
                .listRowBackground(Color.clear)
        } else {
            seriesResults
            movieResults
        }
    }

    private var alreadyAddedMessage: LocalizedStringKey { "Already in library." }

    private var tmdbProxyTip: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(tmdbProxyNoticeResource)
                .font(.caption2)
                .fixedSize(horizontal: false, vertical: true)

            InfoTip(
                title: tmdbProxyTipTitleResource,
                message: tmdbProxyTipMessageResource,
                iconFont: .caption2
            )
        }
        .foregroundStyle(.secondary)
    }

    private var tmdbProxyNoticeResource: LocalizedStringResource {
        "Check if Use TMDb Proxy is turned off in Settings."
    }

    private var tmdbProxyTipTitleResource: LocalizedStringResource {
        "TMDb Proxy troubleshooting"
    }

    private var tmdbProxyTipMessageResource: LocalizedStringResource {
        "If you use a VPN or another network proxy, turning off Use TMDb Proxy in Settings may help."
    }

    @ViewBuilder private var seriesResults: some View {
        if !tmdbSearchService.seriesResults.isEmpty {
            Section("TV Series") {
                ForEach(tmdbSearchService.seriesResults.prefix(8), id: \.libraryIdentity) { series in
                    let isDuplicate = checkDuplicate(
                        LibraryEntryIdentity(entryType: .series, tmdbID: series.tmdbID)
                    )
                    SeriesResultItem(
                        series: series,
                        selectionState: tmdbSearchService.seriesSelectionState(
                            for: series,
                            context: .regular
                        ),
                        isSeriesSelected: tmdbSearchService.isRegistered(info: series),
                        onSeriesSelectionChanged: { isSelected in
                            tmdbSearchService.setSelection(
                                isSelected,
                                for: series,
                                context: .regular
                            )
                        },
                        onSelectionModeChanged: { mode in
                            Task {
                                await tmdbSearchService.setSeriesSelectionMode(
                                    mode,
                                    for: series,
                                    language: language,
                                    context: .regular
                                )
                            }
                        },
                        onSeasonSelectionChanged: { season, isSelected in
                            tmdbSearchService.setSeasonSelection(
                                isSelected,
                                for: season,
                                context: .regular
                            )
                        }
                    )
                    .indicateAlreadyAdded(
                        added: isDuplicate,
                        message: alreadyAddedMessage
                    )
                    .onTapGesture {
                        if isDuplicate { onDuplicateTapped(series.libraryIdentity) }
                    }
                    .listRowBackground(Color.clear)
                }
            }
        }
    }

    @ViewBuilder private var movieResults: some View {
        if !tmdbSearchService.movieResults.isEmpty {
            Section("Movies") {
                ForEach(tmdbSearchService.movieResults.prefix(8), id: \.libraryIdentity) { movie in
                    let isDuplicate = checkDuplicate(
                        LibraryEntryIdentity(entryType: .movie, tmdbID: movie.tmdbID)
                    )
                    MovieResultItem(
                        movie: movie,
                        isSelected: tmdbSearchService.isRegistered(info: movie),
                        onSelectionChanged: { isSelected in
                            tmdbSearchService.setSelection(
                                isSelected,
                                for: movie,
                                context: .regular
                            )
                        }
                    )
                    .indicateAlreadyAdded(
                        added: isDuplicate,
                        message: alreadyAddedMessage
                    )
                    .onTapGesture {
                        if isDuplicate { onDuplicateTapped(movie.libraryIdentity) }
                    }
                    .listRowBackground(Color.clear)
                }
            }
        }
    }

    @ViewBuilder
    private var submitMenu: some View {
        if tmdbSearchService.registeredCount != 0 {
            HStack(spacing: 12) {
                SearchAddCategoryPicker(categoryIDs: $categoryIDs)
                Button("Add to Library") {
                    tmdbSearchService.submit()
                }
                .buttonStyle(.glassProminent)
                .fixedSize(horizontal: true, vertical: false)
                .shadow(color: .blue, radius: 5)
            }
            .padding(.horizontal, 20)
            .transition(.opacity.animation(.interactiveSpring(duration: 0.3)))
        }
    }

}

struct AlreadyAddedIndicatorModifier: ViewModifier {
    var added: Bool
    var message: LocalizedStringKey

    func body(content: Content) -> some View {
        if added {
            content
                .blur(radius: 3)
                .disabled(true)
                .overlay {
                    Text(message)
                        .multilineTextAlignment(.center)
                        .padding(10)
                        .glassEffect(.regular)
                        .shadow(radius: 5)
                        .font(.callout)
                }
        } else {
            content
        }
    }
}

extension View {
    func indicateAlreadyAdded(
        added: Bool = false,
        message: LocalizedStringKey
    ) -> some View {
        modifier(AlreadyAddedIndicatorModifier(added: added, message: message))
    }
}
