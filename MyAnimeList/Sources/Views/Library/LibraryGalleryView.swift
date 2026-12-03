//
//  LibraryGalleryView.swift
//  MyAnimeList
//
//  Created by Samuel He on 2025/5/25.
//

import DataProvider
import Foundation
import SwiftUI

// The Mac has no Gallery; see `MacLibraryView.libraryViewStyle`.
#if !os(macOS)
    struct LibraryGalleryView: View {
        @Environment(LibraryStore.self) private var store
        @Environment(LibraryBrowseScope.self) private var scope
        @Environment(LibraryEntryInteractionState.self) var interaction
        @Environment(\.dynamicTypeSize) private var dynamicTypeSize
        @AppStorage(.libraryGalleryWatchDatesEnabled) private var watchDatesEnabled = true
        /// Room for the `AnimeEntryDates` pill and its gap to the poster.
        @ScaledMetric(relativeTo: .caption2) private var watchDatesHeight: CGFloat = 72
        let bookmark: LibraryScrollBookmark
        let scrollInputs: LibraryScrollInputs
        let detailActions: LibraryEntryDetailActions
        /// The aligned card; the gallery's own position, which the bookmark follows.
        @State private var currentEntryID: LibraryEntryIdentity?

        init(
            bookmark: LibraryScrollBookmark,
            scrollInputs: LibraryScrollInputs,
            displayIDs: [LibraryEntryIdentity],
            detailActions: LibraryEntryDetailActions
        ) {
            self.bookmark = bookmark
            self.scrollInputs = scrollInputs
            self.detailActions = detailActions
            // Start on the bookmarked card, so the first frame does not show the first one.
            self._currentEntryID = State(initialValue: bookmark.target(in: displayIDs) ?? displayIDs.first)
        }

        var body: some View {
            Group {
                if !scope.displayItems.isEmpty {
                    libraryContent
                } else {
                    Color.clear
                        .overlay {
                            Text(emptyLibraryResource)
                        }
                }
            }
        }

        private var libraryContent: some View {
            VStack(spacing: 8) {
                GeometryReader { geometry in
                    let layout = LibraryGalleryLayoutPolicy().layout(
                        for: .init(
                            availableSize: geometry.size,
                            dynamicTypeSize: dynamicTypeSize,
                            headerHeight: watchDatesEnabled ? watchDatesHeight : 0
                        )
                    )
                    galleryScroll(layout: layout, size: geometry.size)
                        // A reflow changes the slot stride. Restore the selected ID in the new layout.
                        .id(layout.slotWidth)
                        .overlay(alignment: .top) {
                            if layout.showsHeader, let entry = currentEntry {
                                AnimeEntryDates(entry: entry)
                                    .frame(height: layout.headerHeight, alignment: .top)
                                    .offset(y: layout.headerTop(in: geometry.size.height))
                                    // Swipes that start on the dates still scroll the posters.
                                    .allowsHitTesting(false)
                            }
                        }
                }
                GalleryCaption(entry: currentEntry)
                    .padding(.horizontal, 16)
            }
        }

        private var currentEntry: AnimeEntry? {
            currentEntryID.flatMap { scope.displayedEntry(for: $0) }
        }

        private func galleryScroll(layout: LibraryGalleryLayoutPolicy.Layout, size: CGSize) -> some View {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(scope.displayItems) { item in
                        AnimeEntryCard(
                            item: item,
                            isCentered: currentEntryID == item.id,
                            layout: layout,
                            viewportWidth: size.width,
                            slotHeight: size.height,
                            detailActions: detailActions,
                            onToggleFavorite: toggleFavorite,
                            onCenter: {
                                bookmark.settle(on: item.id, order: scope.displayIDs)
                                withAnimation(.smooth) { currentEntryID = item.id }
                            }
                        )
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, max(0, (size.width - layout.slotWidth) / 2), for: .scrollContent)
            .scrollIndicators(.hidden)
            .accessibilityIdentifier("library-gallery")
            .animation(.default, value: scope.groupStrategy)
            .animation(.default, value: scope.sortReversed)
            .animation(.default, value: scope.sortStrategy)
            .animation(.default, value: scope.filters)
            .scrollClipDisabled()
            .clipped()
            .coordinateSpace(name: LibraryGalleryLayoutPolicy.viewportSpace)
            .overlay(alignment: .trailing) {
                if interaction.inspectorPresentation != nil {
                    LinearGradient(
                        colors: [.clear, Color.platformSystemBackground],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: 36)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .scrollPosition(id: $currentEntryID)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
            // Hold the restored card until the user swipes.
            .onAppear {
                if currentEntryID == nil { currentEntryID = scope.displayIDs.first }
                bookmark.settle(on: currentEntryID, order: scope.displayIDs)
            }
            .onChange(of: currentEntryID, initial: true) { _, entryID in
                guard let entryID,
                    let entry = scope.displayedEntry(for: entryID)
                else { return }
                bookmark.record(entryID, order: scope.displayIDs)
                interaction.focus(entry)
            }
            // One handler for both, so a jump that also leaves a category goes to its entry.
            .onChange(of: scrollInputs) { old, new in
                let target = new.request != old.request ? new.request?.entryID : scope.displayIDs.first
                guard let target, target != currentEntryID else { return }
                bookmark.settle(on: target, order: scope.displayIDs)
                currentEntryID = target
            }
            // When the aligned card is deleted or leaves the list, align its nearest neighbor.
            // Settle rather than record: a restore may still hold the bookmark, and a held
            // bookmark left on the removed card would restore elsewhere after a second removal.
            .onChange(of: scope.displayIDs) { old, new in
                guard let currentEntryID, !new.contains(currentEntryID) else { return }
                let neighbor = LibraryScrollBookmark.nearest(to: currentEntryID, in: old, surviving: new)
                bookmark.settle(on: neighbor, order: new)
                self.currentEntryID = neighbor
            }
            .onScrollPhaseChange { _, phase in
                if phase.isUserScroll { bookmark.userDidScroll() }
            }
        }

        private var emptyLibraryResource: LocalizedStringResource {
            "The library is empty."
        }

        private func toggleFavorite(_ entry: AnimeEntry) {
            store.repository.toggleFavorite(entry)
        }

    }

    fileprivate struct GalleryCaption: View {
        @AppStorage(.episodeProgressTrackingEnabled) private var tracksEpisodes = false
        @Environment(\.dynamicTypeSize) private var dynamicTypeSize
        @AppStorage(.libraryGalleryWatchDatesEnabled) private var watchDatesEnabled = true
        /// Room for the `AnimeEntryDates` pill and its gap to the poster.
        @ScaledMetric(relativeTo: .caption2) private var watchDatesHeight: CGFloat = 72

        let entry: AnimeEntry?

        var body: some View {
            VStack(spacing: 3) {
                Text(entry?.displayName ?? "")
                    .font(.headline)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1, reservesSpace: true)
                Text(metadata)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1, reservesSpace: true)
            }
            .multilineTextAlignment(.center)
            .accessibilityElement(children: .combine)
        }

        private var metadata: String {
            guard let entry else { return "" }
            let year = entry.onAirDate?.formatted(.dateTime.year())
            return [year, episodeText(for: entry)].compactMap { $0 }.joined(separator: " · ")
        }

        private func episodeText(for entry: AnimeEntry) -> String? {
            guard entry.type != .movie else { return nil }
            let count = entry.detail?.episodeCount
            guard tracksEpisodes else {
                return count.map { String(localized: "\($0) episodes") }
            }

            let summaries = entry.episodeProgressSeasonOptions.map(entry.episodeProgressSummary(forSeason:))
            let watched = summaries.reduce(0) { $0 + $1.watchedThroughEpisode }
            if let count, count > 0 {
                return String(localized: "\(watched) / \(count) episodes")
            }
            if watched > 0 {
                return String(localized: "Watched through episode \(watched)")
            }
            return nil
        }
    }
#endif
