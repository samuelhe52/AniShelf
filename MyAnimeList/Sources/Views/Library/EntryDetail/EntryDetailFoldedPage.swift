//
//  EntryDetailFoldedPage.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/20.
//

#if os(iOS)
    import SwiftUI

    enum ExpandedDetailLayout: Equatable {
        case landscape
        case portrait(columns: Bool)
        case folded(CGRect)

        init(geometry: GeometryProxy) {
            let division: CGRect?
            if #available(iOS 27.1, *) {
                division = geometry.reservedRegions(kind: .division).first?.frame
            } else {
                division = nil
            }
            self.init(size: geometry.size, insets: geometry.safeAreaInsets, division: division)
        }

        init(size: CGSize, insets: EdgeInsets = EdgeInsets(), division: CGRect? = nil) {
            // A division already includes the margins reserved for interactive content.
            // Its coordinates are relative to the safe content, even with a side toolbar.
            if let division,
                division.width < division.height
                    ? division.minX > 0 && division.maxX < size.width
                    : division.minY > 0 && division.maxY < size.height
            {
                self = .folded(division)
            } else if size.width + insets.leading + insets.trailing >= size.height + insets.top + insets.bottom {
                self = .landscape
            } else {
                // Allow two readable columns, their gutter and the outer margins.
                self = .portrait(columns: size.width >= 800)
            }
        }
    }

    /// The active division separates the artwork from a permanently visible detail feed.
    struct EntryDetailFoldedPage<Actions: View, Details: View>: View {
        @Environment(EntryDetailSession.self) private var session
        @Environment(\.entryDetailReveal) private var reveal
        @State private var editorOnTop = false
        let division: CGRect
        let peeking: GestureState<Bool>
        let artwork: EntryDetailArtwork
        let title: EntryDetailTitleBlock
        let actions: Actions
        let summary: LandscapeSummary?
        let details: Details

        private var isBook: Bool { division.width < division.height }

        var body: some View {
            Group {
                if isBook {
                    HStack(spacing: 0) {
                        hero
                            .frame(width: division.midX)
                            .ignoresSafeArea(.keyboard)
                        VStack(alignment: .leading, spacing: 8) {
                            Text(LocalizedStringResource("EntryDetail.details", defaultValue: "Details"))
                                .font(.title2.bold())
                                .accessibilityAddTraits(.isHeader)
                                .padding(.leading, division.width / 2)
                            feed
                        }
                    }
                } else {
                    VStack(spacing: 0) {
                        if !editorOnTop {
                            hero.frame(height: division.midY)
                            actionStrip
                                .padding(.top, division.height / 2)
                                .padding(.bottom, 8)
                        }
                        // Keep the same scroll view and first responder while the
                        // software keyboard occupies the lower half.
                        feed.frame(maxHeight: editorOnTop ? division.minY : .infinity)
                    }
                    .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
                    .onGeometryChange(for: Bool.self) { [division] geometry in
                        geometry.size.height - division.maxY < 200
                    } action: {
                        editorOnTop = $0
                    }
                }
            }
            .background { EntryDetailBackdrop(artwork: artwork) }
            .navigationTitle(!isBook && editorOnTop ? title.displayTitle : "")
            .inlineNavigationTitle()
            .animation(.smooth(duration: 0.18), value: peeking.wrappedValue)
        }

        private var hero: some View {
            VStack(alignment: .leading, spacing: 20) {
                title
                    .frame(maxWidth: 420, alignment: .leading)
                    .allowsHitTesting(false)
                if isBook { actions }
            }
            .padding(.leading, 28)
            .padding(.trailing, isBook ? division.width / 2 : 28)
            .padding(.bottom, isBook ? 8 : division.height / 2 + 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .opacity(peeking.wrappedValue ? 0 : 1)
            .background {
                Color.clear
                    .overlay { artwork }
                    .clipped()
                    .overlay {
                        LinearGradient(
                            colors: [.clear, .black.opacity(0.86)],
                            startPoint: UnitPoint(x: 0.5, y: 0.32), endPoint: .bottom
                        )
                        .opacity(peeking.wrappedValue ? 0 : 1)
                    }
                    .contentShape(.rect)
                    .gesture(ArtworkPeek(peeking: peeking))
                    .ignoresSafeArea(.container, edges: isBook ? [.leading, .vertical] : [.horizontal, .top])
                    .accessibilityHidden(true)
            }
        }

        private var actionStrip: some View {
            HStack(spacing: 12) {
                if let summary {
                    Button {
                        summary.open(in: session, reveal: reveal)
                    } label: {
                        HStack(spacing: 10) {
                            LandscapeSummaryLabel(summary: summary, showsUnit: true)
                                .font(.headline)
                            Image(systemName: "chevron.right")
                                .font(.caption.bold())
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                        .frame(minHeight: 36)
                    }
                    .buttonStyle(.glass)
                    .accessibilityHint(summary.hint)
                }
                Spacer(minLength: 0)
                actions.fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 24)
        }

        private var feed: some View {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    details
                }
                .padding(.leading, isBook ? division.width / 2 : 24)
                .padding(.trailing, isBook ? 12 : 24)
                .padding(.bottom, 20)
            }
            .contentMargins(.top, 12, for: .scrollContent)
            .scrollDismissesKeyboard(.interactively)
            .supportedSwipeActionsContainer()
            .preferredNavigationBarScrollEdgeEffect()
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: 12)
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 12)
                }
            }
        }
    }
#endif
