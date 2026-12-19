//
//  EntryDetailLandscapePage.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/18.
//

#if os(iOS)
    import SwiftUI

    fileprivate let maximumPanelWidth: CGFloat = 480

    struct EntryDetailLandscapePage<Actions: View, Details: View>: View {
        @Environment(\.hasVerticalToolbar) private var hasVerticalBar
        @State private var offset = PanelOffset()
        @State private var toolbarBottom: CGFloat = 0
        @GestureState(resetTransaction: Transaction(animation: .smooth(duration: 0.32)))
        private var artworkPull: CGFloat = 0
        @Binding var peeking: Bool
        let metrics: LandscapePanelMetrics
        let bookDivision: CGRect?
        let hasLeadingControl: Bool
        let artwork: EntryDetailArtwork
        let title: EntryDetailTitleBlock
        let synopsis: String?
        let actions: Actions
        let summary: LandscapeSummary?
        let details: Details
        let onPullDown: () -> Void

        var body: some View {
            let expanded = metrics == .expanded
            let isBook = bookDivision != nil
            let peek = ArtworkPeek(peeking: $peeking)
            HStack(alignment: .bottom, spacing: isBook ? 0 : 16) {
                VStack(alignment: .leading, spacing: expanded ? 20 : 12) {
                    LandscapeIdentity(offset: offset, title: title, synopsis: synopsis)
                        .allowsHitTesting(false)
                    actions.frame(height: metrics.barHeight)
                }
                .padding(.top, expanded ? 0 : (hasLeadingControl ? toolbarBottom : 30))
                .padding(.leading, isBook ? 28 : 0)
                .padding(.trailing, (bookDivision?.width ?? 0) / 2)
                .padding(.bottom, metrics.panelInset + metrics.bottomInset)
                .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .bottomLeading)
                .frame(width: bookDivision?.midX)
                .ignoresSafeArea(.container, edges: expanded ? .bottom : [.top, .bottom])
                .ignoresSafeArea(.keyboard)
                .animation(.smooth, value: hasLeadingControl)
                .opacity(peeking ? 0 : 1)
                .accessibilityHidden(peeking)

                if let division = bookDivision {
                    EntryDetailBookFeed(division: division, details: details)
                        .transition(.opacity)
                } else {
                    // Keep the scroll view below the navigation bar so the sheet's
                    // pan recognizer cannot take a drag starting on the grabber.
                    EntryDetailLandscapePanel(
                        offset: offset, metrics: metrics, peek: peek, summary: summary,
                        details: details, onPullDown: onPullDown
                    )
                    .containerRelativeFrame(.horizontal) { [hasVerticalBar] width, _ in
                        min(width / 2, expanded && hasVerticalBar ? 398 : maximumPanelWidth)
                    }
                    .padding(.bottom, metrics.panelInset)
                    .ignoresSafeArea(.container, edges: .bottom)
                    .opacity(peeking ? 0 : 1)
                    .accessibilityHidden(peeking)
                    .transition(.opacity)
                }
            }
            .scenePadding(expanded && !isBook ? .horizontal : [])
            .padding(.horizontal, isBook ? 0 : (hasVerticalBar ? 12 : (expanded ? 24 : 0)))
            .onChange(of: isBook) {
                // The panel starts at the bar when it returns after a fold.
                if isBook { offset = PanelOffset() }
            }
            .onGeometryChange(for: CGFloat.self) { row in
                expanded ? 0 : row.frame(in: .global).minY
            } action: {
                toolbarBottom = $0
            }
            .background {
                EllipticalGradient(
                    colors: [.black.opacity(0.78), .black.opacity(0.55), .clear],
                    center: UnitPoint(x: 0.12, y: 0.83),
                    startRadiusFraction: 0.08, endRadiusFraction: 0.5
                )
                .overlay { BackdropDim(offset: offset) }
                .opacity(peeking ? 0 : 1)
                .contentShape(.rect)
                .gesture(peek)
                .simultaneousGesture(
                    DragGesture().updating($artworkPull) { drag, pull, _ in
                        // Match the initial resistance of the panel's scroll view.
                        pull = max(0, drag.translation.height) / 2
                    },
                    isEnabled: expanded && !peeking
                )
                .ignoresSafeArea()
            }
            .background {
                if expanded {
                    LandscapeArtwork(artwork: artwork, bookDivision: bookDivision, offset: offset, pull: $artworkPull)
                }
            }
            .animation(.smooth(duration: 0.18), value: peeking)
        }
    }

    /// Center the same artwork on the leading page or the full display as the hinge opens.
    fileprivate struct LandscapeArtwork: View {
        let artwork: EntryDetailArtwork
        let bookDivision: CGRect?
        let offset: PanelOffset
        let pull: GestureState<CGFloat>

        var body: some View {
            GeometryReader { geometry in
                let leading = geometry.safeAreaInsets.leading
                let width = leading + geometry.size.width + geometry.safeAreaInsets.trailing
                let hinge = bookDivision.map { leading + $0.midX }
                // A drag above the resting bar belongs to the transparent part
                // of its scroll view. The rest of the poster receives the drag directly.
                let distance = max(pull.wrappedValue, offset.overscroll)
                Color.clear
                    .overlay { artwork }
                    .clipped()
                    .scaleEffect(1 + distance / (max(1, geometry.size.height) + 4 * distance))
                    .modifier(BookReveal(width: width, hinge: hinge))
                    .ignoresSafeArea()
            }
            .ignoresSafeArea(.keyboard)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
        }
    }

    /// Keep the fade at its full width until it has passed the edge of the display.
    fileprivate nonisolated struct BookReveal: ViewModifier, Animatable {
        private let width: CGFloat
        private let halfFade: CGFloat = 88
        private var edge: CGFloat

        init(width: CGFloat, hinge: CGFloat?) {
            self.width = width
            edge = hinge ?? width + halfFade
        }

        var animatableData: CGFloat {
            get { edge }
            set { edge = newValue }
        }

        func body(content: Content) -> some View {
            // Center the image on the leading page, then let it catch up to the
            // mask before the trailing edge of the image would become visible.
            let end = edge + halfFade
            let shift = min(0, max((edge - width) / 2, end - width))
            content
                .offset(x: shift)
                .mask(alignment: .leading) {
                    HStack(spacing: 0) {
                        Rectangle()
                        LinearGradient(
                            colors: [.black, .black.opacity(0.86), .black.opacity(0.42), .black.opacity(0.08), .clear],
                            startPoint: .leading, endPoint: .trailing
                        )
                        .frame(width: 2 * halfFade)
                    }
                    .frame(width: end)
                }
        }
    }

    /// A single hold recognizes a peek without preempting a scroll that starts on the artwork.
    struct ArtworkPeek: UIGestureRecognizerRepresentable {
        @Binding var peeking: Bool

        func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
            let press = UILongPressGestureRecognizer()
            press.minimumPressDuration = 0.4
            return press
        }

        func handleUIGestureRecognizerAction(_ press: UILongPressGestureRecognizer, context: Context) {
            switch press.state {
            case .began: peeking = true
            case .ended, .cancelled, .failed: peeking = false
            default: break
            }
        }
    }

    fileprivate struct LandscapeIdentity: View {
        let offset: PanelOffset
        let title: EntryDetailTitleBlock
        let synopsis: String?

        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                title.layoutPriority(1)
                if let synopsis, !synopsis.isEmpty, !offset.isExpanded {
                    Text(synopsis)
                        .font(.body)
                        .lineSpacing(3)
                        .lineLimit(3)
                        .foregroundStyle(.white)
                }
            }
            .frame(maxWidth: maximumPanelWidth, alignment: .leading)
            .shadow(color: .black.opacity(0.4), radius: 4, y: 1)
            .animation(.smooth(duration: 0.24), value: offset.isExpanded)
        }
    }

    fileprivate struct BackdropDim: View {
        let offset: PanelOffset

        var body: some View {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.3),
                    .init(color: .black.opacity(0.12), location: 0.48),
                    .init(color: .black.opacity(0.6), location: 1)
                ],
                startPoint: .leading, endPoint: .trailing
            )
            .opacity(offset.progress)
        }
    }
#endif
