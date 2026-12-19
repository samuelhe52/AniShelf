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
        @State private var header = HeaderPosition()
        @State private var heroHeight: CGFloat = 0
        let peeking: GestureState<Bool>
        let artwork: EntryDetailArtwork
        let title: EntryDetailTitleBlock
        let actions: Actions
        let columns: Bool
        let controls: Controls
        let reference: Reference
        let onPullDown: () -> Void

        private struct HeaderPosition: Equatable {
            var inset: CGFloat = 0
            var atTop = true
            var showsTitle = false
        }

        var body: some View {
            let isPeeking = peeking.wrappedValue
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    hero
                        .onGeometryChange(for: CGFloat.self) {
                            $0.size.height
                        } action: {
                            heroHeight = $0
                        }
                        .padding(.top, -header.inset)
                    sections
                        .frame(maxWidth: EntryDetailView.maximumContentWidth)
                        .padding(.horizontal, columns ? 24 : 8)
                        .scenePadding(.horizontal)
                        .padding(.vertical, 32)
                        .opacity(isPeeking ? 0 : 1)
                }
            }
            .supportedSwipeActionsContainer()
            .background { EntryDetailBackdrop(artwork: artwork) }
            // Extend just the artwork behind the toolbar. Keep the native content
            // inset so programmatic reveals land below the navigation title.
            .onScrollGeometryChange(for: HeaderPosition.self) { geometry in
                let inset = geometry.contentInsets.top
                let scrolled = geometry.contentOffset.y + inset
                return HeaderPosition(
                    inset: inset, atTop: scrolled <= 0,
                    showsTitle: heroHeight > 0 && scrolled + inset >= heroHeight
                )
            } action: { _, position in
                header = position
            }
            .preferredNavigationBarScrollEdgeEffect()
            .navigationTitle(header.showsTitle ? title.displayTitle : "")
            .inlineNavigationTitle()
            .scrollEdgeEffectHidden(!header.showsTitle, for: .top)
            .accessibilityHidden(isPeeking)
            .animation(.smooth(duration: 0.18), value: isPeeking)
        }

        private var hero: some View {
            let isPeeking = peeking.wrappedValue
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
                        .frame(maxWidth: stacked ? .infinity : 420, alignment: .leading)
                        .allowsHitTesting(false)
                    if !stacked { Spacer(minLength: 0) }
                    actions.fixedSize(horizontal: true, vertical: false)
                        .frame(maxWidth: stacked ? .infinity : nil, alignment: .trailing)
                }
                .frame(maxWidth: EntryDetailView.maximumContentWidth)
                .padding(.horizontal, columns ? 24 : 8)
                .scenePadding(.horizontal)
                .padding(.top, header.inset + 12)
                .padding(.bottom, 32)
                .opacity(isPeeking ? 0 : 1)
            }
            .background {
                Color.clear
                    .overlay { artwork }
                    .clipped()
                    .accessibilityHidden(true)
                    .overlay {
                        LinearGradient(
                            colors: [.clear, .black.opacity(0.82)],
                            startPoint: stacked ? .top : .center, endPoint: .bottom
                        )
                        .opacity(isPeeking ? 0 : 1)
                    }
                    .contentShape(.rect)
                    .gesture(ArtworkPeek(peeking: peeking))
                    .simultaneousGesture(DetailPullDown(action: onPullDown), isEnabled: header.atTop && !isPeeking)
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
