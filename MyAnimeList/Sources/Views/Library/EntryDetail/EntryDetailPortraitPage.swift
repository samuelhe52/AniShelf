//
//  EntryDetailPortraitPage.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/19.
//

#if os(iOS)
    import SwiftUI

    /// The expanded inspector in a tall window.
    ///
    /// The Episodes shortcut and the notes caret share one scroll view across both columns.
    struct EntryDetailPortraitPage<Actions: View, Controls: View, Reference: View>: View {
        @Environment(\.dynamicTypeSize) private var typeSize
        @Namespace private var fold
        @Namespace private var offscreen
        @State private var feedScrolled = false
        @State private var editorOnTop = false
        @State private var topInset: CGFloat = 0
        @State private var showsTitle = false
        @State private var heroHeight: CGFloat = 0
        @Binding var peeking: Bool
        let artwork: EntryDetailArtwork
        let title: EntryDetailTitleBlock
        let actions: Actions
        let columns: Bool
        let tabletopDivision: CGRect?
        let summary: LandscapeSummary?
        let controls: Controls
        let reference: Reference

        // Once the artwork has scrolled away, dissolve between pages instead of
        // flying the offscreen header through the full scroll distance.
        private var pageGeometry: Namespace.ID { showsTitle ? offscreen : fold }

        // Keep the backdrop from flashing through both pages midway through a fold.
        private var handoff: AnyTransition {
            .asymmetric(
                insertion: .opacity.animation(.easeOut(duration: 0.24)),
                removal: .opacity.animation(.easeIn(duration: 0.32))
            )
        }

        var body: some View {
            ZStack(alignment: .top) {
                if let division = tabletopDivision {
                    tabletop(division)
                        .transition(handoff)
                } else {
                    page
                        .transition(handoff)
                }
            }
            // Measure in both postures. On a first launch in tabletop the
            // incoming scroll view needs its toolbar inset before it appears.
            .onGeometryChange(for: CGFloat.self) {
                $0.safeAreaInsets.top
            } action: {
                topInset = $0
            }
            .animation(.smooth(duration: 0.18), value: peeking)
        }

        private var page: some View {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    hero
                        .onGeometryChange(for: CGFloat.self) {
                            $0.size.height
                        } action: {
                            heroHeight = $0
                        }
                        .padding(.top, -topInset)
                    sections
                        .matchedGeometryEffect(id: "details", in: pageGeometry, properties: .position, anchor: .top)
                        .frame(maxWidth: EntryDetailView.maximumContentWidth)
                        .padding(.horizontal, columns ? 24 : 8)
                        .scenePadding(.horizontal)
                        .padding(.vertical, 32)
                        .opacity(peeking ? 0 : 1)
                }
            }
            .supportedSwipeActionsContainer()
            // Extend just the artwork behind the toolbar. Keep the native content
            // inset so programmatic reveals land below the navigation title.
            .onScrollGeometryChange(for: Bool.self) { geometry in
                let scrolled = geometry.contentOffset.y + geometry.contentInsets.top
                return heroHeight > 0 && scrolled + geometry.contentInsets.top >= heroHeight
            } action: { _, visible in
                showsTitle = visible
            }
            .preferredNavigationBarScrollEdgeEffect()
            .navigationTitle(showsTitle ? title.displayTitle : "")
            .inlineNavigationTitle()
            .scrollEdgeEffectHidden(!showsTitle, for: .top)
            .accessibilityHidden(peeking)
        }

        private func tabletop(_ division: CGRect) -> some View {
            VStack(spacing: 0) {
                if !editorOnTop {
                    tabletopHeader(division)
                }
                // Keep the same scroll view and first responder while the
                // software keyboard occupies the lower half.
                ScrollView(showsIndicators: false) {
                    sections
                        .matchedGeometryEffect(
                            id: feedScrolled ? "scrolled" : "details", in: fold, properties: .position, anchor: .top
                        )
                        .padding(.horizontal, 24)
                        .padding(.bottom, 20)
                }
                .contentMargins(.top, 12, for: .scrollContent)
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    geometry.contentOffset.y + geometry.contentInsets.top > geometry.containerSize.height / 2
                } action: { _, scrolled in
                    feedScrolled = scrolled
                }
                .scrollDismissesKeyboard(.interactively)
                .supportedSwipeActionsContainer()
                .preferredNavigationBarScrollEdgeEffect()
                .mask { EntryDetailFeedMask() }
                .frame(maxHeight: editorOnTop ? division.minY : .infinity)
            }
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
            .onGeometryChange(for: Bool.self) { [division] geometry in
                geometry.size.height - division.maxY < 200
            } action: {
                editorOnTop = $0
            }
            .navigationTitle(editorOnTop ? title.displayTitle : "")
            .inlineNavigationTitle()
        }

        private func tabletopHeader(_ division: CGRect) -> some View {
            VStack(spacing: 0) {
                title
                    .matchedGeometryEffect(id: "title", in: fold, properties: .position, anchor: .bottomLeading)
                    .frame(maxWidth: 420, alignment: .leading)
                    .allowsHitTesting(false)
                    .padding(.horizontal, 28)
                    .padding(.bottom, division.height / 2 + 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: division.midY, alignment: .bottom)
                    .opacity(peeking ? 0 : 1)
                    .background {
                        EntryDetailPortraitArtwork(artwork: artwork, isPeeking: peeking)
                            .matchedGeometryEffect(id: "artwork", in: fold, anchor: .top)
                            .contentShape(.rect)
                            .gesture(ArtworkPeek(peeking: $peeking))
                            .ignoresSafeArea(.container, edges: [.horizontal, .top])
                    }
                HStack(spacing: 12) {
                    if let summary { EntryDetailTabletopShortcut(summary: summary) }
                    Spacer(minLength: 0)
                    actions.fixedSize(horizontal: true, vertical: false)
                        .matchedGeometryEffect(id: "actions", in: fold, properties: .position)
                }
                .padding(.horizontal, 24)
                .padding(.top, division.height / 2)
                .padding(.bottom, 8)
            }
        }

        private var hero: some View {
            let stacked = typeSize.isAccessibilitySize
            let layout =
                stacked
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
                : AnyLayout(HStackLayout(alignment: .bottom, spacing: 20))
            // Keep a 16:9 minimum. Large text can take the space it needs below the toolbar.
            return ZStack(alignment: .bottom) {
                Color.clear.aspectRatio(16 / 9, contentMode: .fit)
                layout {
                    title
                        .matchedGeometryEffect(
                            id: "title", in: pageGeometry, properties: .position, anchor: .bottomLeading
                        )
                        .frame(maxWidth: stacked ? .infinity : 420, alignment: .leading)
                        .allowsHitTesting(false)
                    if !stacked { Spacer(minLength: 0) }
                    actions.fixedSize(horizontal: true, vertical: false)
                        .matchedGeometryEffect(id: "actions", in: pageGeometry, properties: .position)
                        .frame(maxWidth: stacked ? .infinity : nil, alignment: .trailing)
                }
                .frame(maxWidth: EntryDetailView.maximumContentWidth)
                .padding(.horizontal, columns ? 24 : 8)
                .scenePadding(.horizontal)
                .padding(.top, topInset + 12)
                .padding(.bottom, 32)
                .opacity(peeking ? 0 : 1)
            }
            .background {
                EntryDetailPortraitArtwork(artwork: artwork, isPeeking: peeking)
                    .matchedGeometryEffect(id: "artwork", in: pageGeometry, anchor: .top)
                    .visualEffect { [inset = topInset] content, geometry in
                        // Grow only the image, keeping its lower edge attached to the page.
                        let pull = max(0, geometry.frame(in: .scrollView).minY + inset)
                        return content.scaleEffect(1 + pull / max(1, geometry.size.height), anchor: .bottom)
                    }
                    .contentShape(.rect)
                    .gesture(ArtworkPeek(peeking: $peeking))
            }
        }

        @ViewBuilder
        private var sections: some View {
            if columns {
                HStack(alignment: .top, spacing: 28) {
                    VStack(alignment: .leading, spacing: 20) {
                        reference
                    }
                    .frame(maxWidth: .infinity)
                    // A short cast row must not stretch to the editor's height
                    // while the lazy episode list is still measuring.
                    .fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 20) {
                        controls
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .containerRelativeFrame(.horizontal) { width, _ in
                        min(400, max(340, width * 0.36))
                    }
                    .visualEffect { content, geometry in
                        // The scroll bounds already exclude the toolbar. If the keyboard
                        // shortens them, let the top scroll away until the notes fit.
                        let viewport = geometry.bounds(of: .scrollView) ?? .zero
                        let top = min(16, viewport.height - geometry.size.height - 16)
                        return content.offset(y: max(0, viewport.minY + top))
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 20) {
                    controls
                    reference
                }
            }
        }
    }

    /// Blend the image into the page separately from the scrim under the white title.
    ///
    /// The scrim extends over the first row to soften the edge in light mode.
    fileprivate struct EntryDetailPortraitArtwork: View {
        @Environment(\.dynamicTypeSize) private var typeSize
        let artwork: EntryDetailArtwork
        let isPeeking: Bool

        var body: some View {
            Color.clear
                .overlay { artwork }
                .clipped()
                .mask {
                    LinearGradient(
                        colors: [
                            .black, .black.opacity(0.92), .black.opacity(0.55),
                            .black.opacity(0.12), .clear
                        ],
                        startPoint: UnitPoint(x: 0.5, y: 0.70), endPoint: .bottom
                    )
                    .background(.black.opacity(isPeeking ? 1 : 0))
                }
                .overlay {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: typeSize.isAccessibilitySize ? 0 : 0.34),
                            .init(color: .black.opacity(0.46), location: 0.64),
                            .init(color: .black.opacity(0.66), location: 0.74),
                            .init(color: .black.opacity(0.69), location: 0.78),
                            .init(color: .black.opacity(0.68), location: 0.81),
                            .init(color: .black.opacity(0.55), location: 0.85),
                            .init(color: .black.opacity(0.1), location: 0.95),
                            .init(color: .clear, location: 1)
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                    .padding(.bottom, -80)
                    .opacity(isPeeking ? 0 : 1)
                    .allowsHitTesting(false)
                }
                .accessibilityHidden(true)
        }
    }

    struct EntryDetailBackdrop: View {
        let artwork: EntryDetailArtwork

        var body: some View {
            Color(uiColor: .systemGroupedBackground)
                .overlay { artwork.blur(radius: 64, opaque: true).opacity(0.28) }
                .clipped()
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
#endif
