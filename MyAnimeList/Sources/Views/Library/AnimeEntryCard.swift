//
//  AnimeEntryCard.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2025/3/30.
//

import DataProvider
import Kingfisher
import SwiftUI

#if !os(macOS)
    struct AnimeEntryCard: View {
        @AppStorage(.libraryOpenDetailWithSingleTap) private var openDetailWithSingleTap = false
        @Environment(\.libraryEntryDetailActivation) private var detailActivation
        @Environment(LibraryEntryInteractionState.self) private var interaction
        @State private var imageLoaded = false
        @State private var nearCenter = false

        let item: LibraryEntryDisplayItem
        let isCentered: Bool
        let layout: LibraryGalleryLayoutPolicy.Layout
        let scroll: LibraryGalleryLayoutPolicy.ScrollMetrics
        let limitsArtwork: Bool
        let detailActions: LibraryEntryDetailActions
        let onToggleFavorite: (AnimeEntry) -> Void
        let onCenter: () -> Void

        private var entry: AnimeEntry { item.entry }
        private var snapshot: LibraryEntrySnapshot { item.snapshot }
        /// One inset for every badge, sized to clear the poster corner radius.
        private let badgeInset: CGFloat = 12
        private var posterShape: RoundedRectangle { RoundedRectangle(cornerRadius: layout.cornerRadius) }
        private var menuShape: RoundedRectangle { RoundedRectangle(cornerRadius: scroll.cornerRadius) }

        var body: some View {
            let layout = layout
            if limitsArtwork {
                // The phone's scroll view spans its long edge even in portrait. Keep the
                // targets, but mount artwork only when a slot crosses the preload boundary.
                Color.clear
                    .frame(width: layout.slotWidth, height: scroll.slotHeight)
                    .overlay {
                        if isCentered || nearCenter {
                            // Keep the projection and artwork together through rotation.
                            artwork.geometryGroup()
                        }
                    }
                    .onGeometryChange(for: Bool.self) { proxy in
                        abs(Self.distance(of: proxy, layout: layout)) < layout.artworkRadius
                    } action: {
                        nearCenter = $0
                    }
            } else {
                artwork.frame(width: layout.slotWidth, height: scroll.slotHeight)
            }
        }

        private var artwork: some View {
            let anchor = UnitPoint(x: 0.5, y: layout.cardSize.height / 2 / max(1, layout.renderedHeight))
            let layout = layout

            return VStack(spacing: scroll.reflectionGap) {
                poster
                reflection
            }
            .frame(width: scroll.posterSize.width, height: scroll.renderedHeight)
            // Continuous motion stays render-only. Park hidden cards outside the viewport
            // so the transformed posters are the only touch targets.
            .visualEffect { content, proxy in
                let pose = layout.pose(at: Self.distance(of: proxy, layout: layout))
                return
                    content
                    .rotation3DEffect(
                        .radians(pose.angle), axis: (x: 0, y: 1, z: 0), anchor: anchor,
                        perspective: layout.perspective
                    )
                    .scaleEffect(pose.scale, anchor: anchor)
                    .offset(x: pose.offset)
                    .opacity(pose.opacity)
            }
            .offset(y: scroll.posterOffset)
        }

        private var poster: some View {
            posterImage(loaded: $imageLoaded)
                .overlay {
                    posterShape
                        .fill(.clear)
                        .contentShape(posterShape)
                        .onTapGesture(count: tapCount, perform: activate)
                        .accessibilityLabel(snapshot.title)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { activate() }
                }
                .overlay {
                    // Keep the centered overlay mounted across the size threshold so it
                    // fades while its corners continue to follow the resizing poster.
                    if isCentered || layout.showsPosterBadges {
                        let interactive = isCentered && layout.showsPosterBadges
                        let layout = layout
                        decorations
                            .allowsHitTesting(interactive)
                            .accessibilityHidden(!interactive)
                            .animation(.easeInOut(duration: 0.2)) { badges in
                                badges.opacity(layout.showsPosterBadges ? 1 : 0)
                            }
                            .visualEffect { content, proxy in
                                let distance = Self.distance(of: proxy, layout: layout)
                                return content.opacity(max(0, 1 - abs(distance) * 2))
                            }
                    }
                }
                // The menu lifts the poster out of its ancestors during highlight and
                // dismissal. Include the paging correction in both the source and its
                // bounds. The separate preview is already in screen coordinates.
                .scaleEffect(scroll.posterScale)
                .frame(width: scroll.posterSize.width, height: scroll.posterSize.height)
                .contentShape(.contextMenuPreview, menuShape)
                .contextMenu {
                    if isCentered { contextMenu }
                } preview: {
                    EntryContextMenuPreview(snapshot: snapshot)
                        .frame(
                            width: min(layout.cardSize.width, 160),
                            height: min(layout.cardSize.height, 240)
                        )
                }
        }

        private var reflection: some View {
            Color.clear
                .frame(height: scroll.reflectionHeight)
                .overlay(alignment: .top) {
                    // The main image has populated the Kingfisher memory cache before
                    // the reflection appears, so both copies share the decoded bitmap.
                    if imageLoaded {
                        posterImage(loaded: .constant(true))
                            .scaleEffect(x: scroll.posterScale, y: -scroll.posterScale)
                            .frame(width: scroll.posterSize.width, height: scroll.posterSize.height)
                    }
                }
                .clipped()
                .mask {
                    LinearGradient(
                        stops: [.init(color: .black.opacity(0.27), location: 0), .init(color: .clear, location: 1)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }

        private func posterImage(loaded: Binding<Bool>) -> some View {
            KFImageView(
                image: snapshot.displayPosterImage(.posterFull),
                diskCacheExpiration: .longTerm,
                imageLoaded: loaded
            )
            .scaledToFill()
            .frame(width: layout.cardSize.width, height: layout.cardSize.height)
            .background(Color.platformSecondarySystemFill)
            .clipShape(posterShape)
            .accessibilityHidden(true)
        }

        private var decorations: some View {
            Color.clear
                .overlay(alignment: .topLeading) { statusIndicator }
                .overlay(alignment: .topTrailing) { favoriteIndicator }
                .overlay(alignment: .bottom) { progressBar }
                .overlay(alignment: .bottomLeading) { scoreBadge }
                .clipShape(posterShape)
        }

        private var tapCount: Int {
            !isCentered || detailActivation.usesSingleTap(userPreference: openDetailWithSingleTap) ? 1 : 2
        }

        private func activate() {
            if isCentered {
                detailActions.open(entry)
            } else {
                onCenter()
            }
        }

        /// The signed distance of the slot from the viewport center, in slots.
        ///
        /// Effects read layout geometry, so the transforms applied to this card do not feed back into it.
        nonisolated private static func distance(
            of geometry: GeometryProxy,
            layout: LibraryGalleryLayoutPolicy.Layout
        ) -> CGFloat {
            (geometry.frame(in: .named(LibraryGalleryLayoutPolicy.viewportSpace)).midX - layout.viewportWidth / 2)
                / layout.slotWidth
        }

        @ViewBuilder
        private var contextMenu: some View {
            ControlGroup {
                interaction.actions.editButton(for: entry, editEntry: detailActions.edit)
                interaction.actions.shareButton(for: entry)
            }
            interaction.actions.categoriesMenu(for: entry)
            interaction.actions.switchPosterButton(for: entry)
            interaction.actions.savePosterButton(for: entry)
            interaction.actions.deleteButton(for: entry)
        }

        private var statusIndicator: some View {
            LibraryWatchStatusIndicator(
                status: snapshot.watchStatus,
                diameter: 14,
                strokeColor: .white.opacity(0.9),
                strokeWidth: 2
            )
            .padding(badgeInset)
        }

        private var scoreBadge: some View {
            LibraryScoreBadge(score: snapshot.score, style: .posterOverlay)
                .padding(badgeInset)
        }

        private var progressBar: some View {
            LibraryPosterEpisodeProgressBar(fractionCompleted: snapshot.episodeProgressFraction)
        }

        private var favoriteIndicator: some View {
            LibraryFavoriteToggle(
                entry: entry,
                displayedIsFavorite: snapshot.isFavorite,
                onToggleFavorite: onToggleFavorite
            ) { isFavorite in
                LibraryFavoriteSymbol(
                    isFavorite: isFavorite,
                    font: .system(size: 15, weight: .bold),
                    emptyColor: .white.opacity(0.9),
                    shadowColor: .black.opacity(0.16),
                    shadowRadius: 4,
                    shadowYOffset: 1
                )
                // Padding inside the label places the heart like the other badges and
                // makes the inset around it part of the tap target.
                .padding(badgeInset)
                .contentShape(.rect)
            }
        }
    }

#endif
