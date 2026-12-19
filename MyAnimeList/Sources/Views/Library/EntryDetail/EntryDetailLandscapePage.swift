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
        let peeking: GestureState<Bool>
        let metrics: LandscapePanelMetrics
        let hasLeadingControl: Bool
        let artwork: EntryDetailArtwork
        let title: EntryDetailTitleBlock
        let synopsis: String?
        let actions: Actions
        let summary: LandscapeSummary?
        let details: Details
        let onPullDown: () -> Void

        var body: some View {
            let isPeeking = peeking.wrappedValue
            let expanded = metrics == .expanded
            let peek = ArtworkPeek(peeking: peeking)
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: expanded ? 20 : 12) {
                    LandscapeIdentity(offset: offset, title: title, synopsis: synopsis)
                        .allowsHitTesting(false)
                    actions.frame(height: metrics.barHeight)
                }
                .padding(.top, expanded ? 0 : (hasLeadingControl ? toolbarBottom : 30))
                .padding(.bottom, metrics.panelInset + metrics.bottomInset)
                .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .bottomLeading)
                .ignoresSafeArea(.container, edges: expanded ? .bottom : [.top, .bottom])
                .ignoresSafeArea(.keyboard)
                .animation(.smooth, value: hasLeadingControl)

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
            }
            .scenePadding(expanded ? .horizontal : [])
            .padding(.horizontal, hasVerticalBar ? 12 : (expanded ? 24 : 0))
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
                .contentShape(.rect)
                .gesture(peek)
                .ignoresSafeArea()
            }
            .opacity(isPeeking ? 0 : 1)
            .accessibilityHidden(isPeeking)
            .background {
                if expanded {
                    Color.clear.overlay { artwork }.ignoresSafeArea()
                        .accessibilityHidden(true)
                }
            }
            .animation(.smooth(duration: 0.18), value: isPeeking)
        }
    }

    struct DetailPullDown: Gesture {
        let action: () -> Void

        var body: some Gesture {
            DragGesture(minimumDistance: 32, coordinateSpace: .global)
                .onEnded { drag in
                    if drag.translation.height > max(32, abs(drag.translation.width)) {
                        action()
                    }
                }
        }
    }

    struct ArtworkPeek: Gesture {
        let peeking: GestureState<Bool>

        // The second gesture keeps the hold alive until release or cancellation.
        var body: some Gesture {
            LongPressGesture(minimumDuration: 0.4)
                .sequenced(before: DragGesture(minimumDistance: 0))
                .updating(peeking) { phase, peeking, _ in
                    if case .second(true, _) = phase { peeking = true }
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
