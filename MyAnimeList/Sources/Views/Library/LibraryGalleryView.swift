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
        @AppStorage(.libraryGalleryWatchDatesEnabled) private var watchDatesEnabled = false
        /// Room for the `AnimeEntryDates` pill and its gap to the poster.
        @ScaledMetric(relativeTo: .caption2) private var watchDatesHeight: CGFloat = 84
        let bookmark: LibraryScrollBookmark
        let scrollInputs: LibraryScrollInputs
        let detailActions: LibraryEntryDetailActions
        let windowWidth: CGFloat
        let phonePagingWidth: CGFloat?
        let isLandscapePhone: Bool
        let isImmersive: Bool
        let toggleImmersion: (() -> Void)?
        let limitsPosterBias: Bool
        /// The aligned card; the gallery's own position, which the bookmark follows.
        @State private var currentEntryID: LibraryEntryIdentity?
        @State private var isSwiping = false
        @State private var selectionFeedback = false
        /// Holds the content where it was when the inspector resizes the Gallery, then eases to 0.
        @State private var inspectorShift: CGFloat = 0

        init(
            bookmark: LibraryScrollBookmark,
            scrollInputs: LibraryScrollInputs,
            displayIDs: [LibraryEntryIdentity],
            detailActions: LibraryEntryDetailActions,
            windowSize: CGSize,
            isLandscapePhone: Bool,
            isImmersive: Bool,
            toggleImmersion: (() -> Void)?,
            limitsPosterBias: Bool
        ) {
            self.bookmark = bookmark
            self.scrollInputs = scrollInputs
            self.detailActions = detailActions
            self.windowWidth = windowSize.width
            self.phonePagingWidth =
                UIDevice.current.userInterfaceIdiom == .phone && !limitsPosterBias
                ? max(windowSize.width, windowSize.height) : nil
            self.isLandscapePhone = isLandscapePhone
            self.isImmersive = isImmersive
            self.toggleImmersion = toggleImmersion
            self.limitsPosterBias = limitsPosterBias
            // Start on the bookmarked card, so the first frame does not show the first one.
            self._currentEntryID = State(initialValue: bookmark.target(in: displayIDs) ?? displayIDs.first)
        }

        var body: some View {
            if !scope.displayItems.isEmpty {
                libraryContent
            } else {
                Color.clear.overlay { Text(emptyLibraryResource) }
            }
        }

        private var libraryContent: some View {
            VStack(spacing: 8) {
                GeometryReader { geometry in
                    let size = geometry.size
                    let padding: CGFloat = isImmersive ? 18 : 0
                    let height = max(0, size.height - padding)
                    let layout = shelfLayout(width: size.width, height: height)
                    if phonePagingWidth != nil {
                        let midY = geometry.frame(in: .global).midY
                        AnimatedShelf(
                            targetMidY: midY, targetWideFraction: layout.wideFraction,
                            midY: midY, height: height, layout: layout, topPadding: padding
                        ) { layout, height in
                            // Keep the drawing and hit area as wide as the scroll viewport.
                            shelf(layout: layout, size: CGSize(width: layout.viewportWidth, height: height))
                        }
                        // The spring can still be running when the phone turns back. Finish
                        // with the window so the next turn starts at the current poster size.
                        .animation(.easeInOut(duration: 0.3), value: size.height)
                        // Anchor the resizing shelf to the middle of the space above the caption.
                        // Its height and the rotating window can update on different frames.
                        .geometryGroup()
                        .frame(width: size.width, height: size.height)
                        .highPriorityGesture(immersionGesture, isEnabled: toggleImmersion != nil)
                    } else {
                        shelf(layout: layout, size: size)
                    }
                }
                GalleryCaption(entry: currentEntry, isImmersive: isImmersive)
                    .accessibilityActions {
                        if let toggleImmersion {
                            if isImmersive {
                                Button("Exit Immersive Mode", action: toggleImmersion)
                            } else {
                                Button("Enter Immersive Mode", action: toggleImmersion)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
            }
            .offset(x: inspectorShift)
            // The inspector column sets the Gallery's final width in one step, then slides in
            // over it. Without this the carousel would jump to the new center at once.
            .onGeometryChange(for: ViewportWidths.self) { proxy in
                ViewportWidths(gallery: proxy.size.width, window: windowWidth)
            } action: { old, new in
                // Window resizes reflow the layout; only follow the inspector opening or closing.
                // That changes the width by the whole column (at least 400 pt), while dragging
                // the column's edge moves it a few points per frame within 400–520 pt; sliding
                // after every step of a drag makes the carousel flicker.
                guard
                    phonePagingWidth == nil,
                    old.window == new.window,
                    abs(old.gallery - new.gallery) >= Self.inspectorToggleMinimumWidthChange
                else { return }
                inspectorShift += (old.gallery - new.gallery) / 2
                Task { @MainActor in
                    withAnimation(.smooth(duration: 0.4)) { inspectorShift = 0 }
                }
            }
        }

        private var immersionGesture: some Gesture {
            MagnifyGesture(minimumScaleDelta: 0.02)
                .onEnded { value in
                    if isImmersive ? value.magnification < 0.9 : value.magnification > 1.1 {
                        toggleImmersion?()
                    }
                }
        }

        private func shelfLayout(width: CGFloat, height: CGFloat) -> LibraryGalleryLayoutPolicy.Layout {
            LibraryGalleryLayoutPolicy().layout(
                for: .init(
                    // During rotation the outer window can resize before the shelf. Never combine
                    // the landscape width with a portrait height (or vice versa).
                    availableSize: CGSize(width: phonePagingWidth == nil ? windowWidth : width, height: height),
                    phonePagingWidth: phonePagingWidth,
                    dynamicTypeSize: dynamicTypeSize,
                    headerHeight: watchDatesEnabled ? watchDatesHeight : 0,
                    limitsPosterBias: limitsPosterBias,
                    isImmersive: isImmersive
                )
            )
        }

        private func shelf(layout: LibraryGalleryLayoutPolicy.Layout, size: CGSize) -> some View {
            galleryViewport(layout: layout, size: size)
                .overlay(alignment: .top) {
                    if layout.showsHeader, let entry = currentEntry {
                        AnimeEntryDates(entry: entry, maximumWidth: layout.cardSize.width)
                            .frame(height: layout.headerHeight, alignment: .top)
                            .offset(y: layout.headerTop(in: size.height))
                            // Swipes that start on the dates still scroll the posters.
                            .allowsHitTesting(false)
                    }
                }
        }

        // Repack the neighbors at each intermediate card size instead of animating them
        // to or from the 10,000 pt parking offset.
        @Animatable
        fileprivate struct AnimatedShelf<Content: View>: View {
            let targetMidY: CGFloat
            let targetWideFraction: CGFloat
            var midY: CGFloat
            var height: CGFloat
            var layout: LibraryGalleryLayoutPolicy.Layout
            var topPadding: CGFloat
            let content: (LibraryGalleryLayoutPolicy.Layout, CGFloat) -> Content

            var body: some View {
                // Include the first frame, before the fraction leaves its old endpoint.
                let rotating = layout.wideFraction != targetWideFraction
                content(layout, height)
                    .frame(height: height)
                    .padding(.top, topPadding)
                    // Rotation already animates the center. Only immersive mode's bar change jumps.
                    .offset(y: rotating ? 0 : midY - targetMidY)
                    .transaction { if rotating || midY != targetMidY { $0.animation = nil } }
            }
        }

        /// Below the inspector's 400 pt minimum column width, above its 120 pt resize range.
        private static let inspectorToggleMinimumWidthChange: CGFloat = 200

        private struct ViewportWidths: Equatable {
            var gallery: CGFloat
            var window: CGFloat
        }

        /// The view's bounds widened on both sides.
        ///
        /// A clip shape, not a mask, keeps the carousel out of offscreen rendering.
        /// At an overhang of 0 it matches `.clipped()`.
        private struct HorizontallyExtendedRect: Shape {
            var overhang: CGFloat

            var animatableData: CGFloat {
                get { overhang }
                set { overhang = newValue }
            }

            func path(in rect: CGRect) -> Path {
                Path(rect.insetBy(dx: -overhang, dy: 0))
            }
        }

        private var currentEntry: AnimeEntry? {
            currentEntryID.flatMap { scope.displayedEntry(for: $0) }
        }

        private func galleryViewport(layout: LibraryGalleryLayoutPolicy.Layout, size: CGSize) -> some View {
            let scroll = layout.scrollMetrics(in: size.height)
            return galleryScroll(layout: layout, scroll: scroll)
                // Keep the phone's scroll coordinates fixed. Scale the drag distance instead
                // of moving the selected target while UIKit rotates the window.
                .id(layout.slotWidth)
                // Scale both axes so a lifted poster and its menu preview share
                // an aspect ratio throughout the system transition.
                .frame(width: layout.viewportWidth, height: scroll.slotHeight)
                .scaleEffect(layout.pagingScale)
                .frame(width: size.width, height: size.height)
                // Only the inspector needs horizontal clipping. On phones the window clips
                // the shelf; a second clip can cut through the center card during rotation.
                .clipShape(HorizontallyExtendedRect(overhang: phonePagingWidth ?? abs(inspectorShift)))
                .contentShape(.interaction, Rectangle())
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
        }

        private func galleryScroll(
            layout: LibraryGalleryLayoutPolicy.Layout,
            scroll: LibraryGalleryLayoutPolicy.ScrollMetrics
        ) -> some View {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(scope.displayItems) { item in
                        AnimeEntryCard(
                            item: item,
                            isCentered: currentEntryID == item.id,
                            layout: layout,
                            scroll: scroll,
                            limitsArtwork: phonePagingWidth != nil,
                            detailActions: detailActions,
                            onToggleFavorite: toggleFavorite,
                            onCenter: {
                                selectionFeedback.toggle()
                                center(item.id)
                            }
                        )
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, max(0, (layout.viewportWidth - layout.slotWidth) / 2), for: .scrollContent)
            .scrollIndicators(.hidden)
            .accessibilityIdentifier("library-gallery")
            .animation(.default, value: scope.groupStrategy)
            .animation(.default, value: scope.sortReversed)
            .animation(.default, value: scope.sortStrategy)
            .animation(.default, value: scope.filters)
            .scrollClipDisabled()
            .scrollEdgeEffectHidden(isLandscapePhone, for: .vertical)
            .coordinateSpace(name: LibraryGalleryLayoutPolicy.viewportSpace)
            .scrollPosition(id: galleryPosition)
            .sensoryFeedback(.selection, trigger: selectionFeedback)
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
            .modifier(GalleryInspectorFollow(entryID: currentEntryID, detailActions: detailActions))
            // One handler for both, so a jump that also leaves a category goes to its entry.
            .onChange(of: scrollInputs) { old, new in
                if new.request != old.request {
                    guard let target = new.request?.entryID, target != currentEntryID else { return }
                    // A search jump (including after an add) changes the scroll binding in
                    // this callback, separately from the animation of the inserted cards.
                    center(target)
                } else if let first = scope.displayIDs.first, first != currentEntryID {
                    bookmark.settle(on: first, order: scope.displayIDs)
                    currentEntryID = first
                }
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
                isSwiping = phase == .interacting || phase == .decelerating
                if phase.isUserScroll { bookmark.userDidScroll() }
            }
        }

        // Only scroll-view writes count as swipes. Search, restoration and list edits
        // write currentEntryID directly, even if they interrupt a decelerating swipe.
        private var galleryPosition: Binding<LibraryEntryIdentity?> {
            Binding(
                get: { currentEntryID },
                set: { id in
                    if isSwiping, let id, let currentEntryID, id != currentEntryID {
                        selectionFeedback.toggle()
                    }
                    currentEntryID = id
                }
            )
        }

        private func center(_ id: LibraryEntryIdentity) {
            bookmark.settle(on: id, order: scope.displayIDs)
            withAnimation(.smooth) { currentEntryID = id }
        }

        private var emptyLibraryResource: LocalizedStringResource {
            "The library is empty."
        }

        private func toggleFavorite(_ entry: AnimeEntry) {
            store.repository.toggleFavorite(entry)
        }

    }

    /// Keep focus live, but don't rebuild the inspector for posters passing through the center.
    struct GalleryInspectorFollow: ViewModifier {
        @Environment(LibraryBrowseScope.self) private var scope
        @Environment(LibraryEntryInteractionState.self) private var interaction
        @State private var isScrolling = false
        @State private var needsUpdate = false

        let entryID: LibraryEntryIdentity?
        let detailActions: LibraryEntryDetailActions

        func body(content: Content) -> some View {
            content
                .onChange(of: entryID) {
                    if isScrolling {
                        needsUpdate = true
                    } else {
                        followSelection()
                    }
                }
                .onScrollPhaseChange { _, phase in
                    isScrolling = phase != .idle
                    if !isScrolling && needsUpdate {
                        needsUpdate = false
                        followSelection()
                    }
                }
        }

        private func followSelection() {
            guard let entryID,
                !interaction.isMultiSelecting,
                interaction.inspectorPresentation != nil,
                interaction.presentedDetailEntryID != entryID,
                let entry = scope.displayedEntry(for: entryID)
            else { return }
            detailActions.open(entry)
        }
    }

    fileprivate struct GalleryCaption: View {
        @AppStorage(.episodeProgressTrackingEnabled) private var tracksEpisodes = false
        @Environment(\.dynamicTypeSize) private var dynamicTypeSize

        let entry: AnimeEntry?
        let isImmersive: Bool

        var body: some View {
            if isImmersive {
                HStack(spacing: 5) {
                    Text(entry?.displayName ?? "").fontWeight(.semibold)
                    if !metadata.isEmpty {
                        Text(verbatim: "· " + metadata)
                            .foregroundStyle(.secondary)
                            .layoutPriority(1)
                    }
                }
                .font(.subheadline)
                .lineLimit(1, reservesSpace: true)
                .accessibilityElement(children: .combine)
            } else {
                standardCaption
                    // Let the reflection clear the returning title.
                    .transition(
                        .asymmetric(
                            insertion: .opacity.animation(.easeOut(duration: 0.18).delay(0.15)),
                            removal: .opacity
                        ))
            }
        }

        private var standardCaption: some View {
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
            switch EpisodeProgressDisplay(entry: entry, tracksEpisodes: tracksEpisodes) {
            case .progress(let watched, let count?):
                String(localized: "\(watched) / \(count) episodes")
            case .progress(let watched, nil):
                String(localized: "Watched through episode \(watched)")
            case .total(let count):
                String(localized: "\(count) episodes")
            case nil:
                nil
            }
        }
    }
#endif
