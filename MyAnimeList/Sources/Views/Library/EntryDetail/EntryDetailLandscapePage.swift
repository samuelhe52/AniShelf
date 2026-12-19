//
//  EntryDetailLandscapePage.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/18.
//

#if os(iOS)
    import SwiftUI

    struct EntryDetailLandscapePage<Actions: View, Details: View>: View {
        @State private var offset = PanelOffset()
        @State private var toolbarBottom: CGFloat = 0
        let peeking: GestureState<Bool>
        let hasLeadingControl: Bool
        let title: EntryDetailTitleBlock
        let actions: Actions
        let summary: LandscapeSummary?
        let details: Details
        let onPullDown: () -> Void

        var body: some View {
            let isPeeking = peeking.wrappedValue
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    title
                        .allowsHitTesting(false)
                    Spacer(minLength: 0)
                    actions.frame(height: LandscapePanelMetrics.barHeight)
                }
                .padding(.top, hasLeadingControl ? toolbarBottom : 30)
                .padding(.bottom, LandscapePanelMetrics.bottomInset)
                .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
                .ignoresSafeArea(.container, edges: [.top, .bottom])
                .ignoresSafeArea(.keyboard)
                .animation(.smooth, value: hasLeadingControl)

                // Keep the scroll view below the navigation bar so the sheet's
                // pan recognizer cannot take a drag starting on the grabber.
                EntryDetailLandscapePanel(
                    offset: offset, peek: peek, summary: summary, details: details,
                    onPullDown: onPullDown
                )
                .containerRelativeFrame(.horizontal) { width, _ in width / 2 }
                .ignoresSafeArea(.container, edges: .bottom)
            }
            // Measure the system bar on the safe-area-respecting row. Only
            // the leading column draws into that space when there is no X.
            .onGeometryChange(for: CGFloat.self) { row in
                row.frame(in: .global).minY
            } action: {
                toolbarBottom = $0
            }
            .opacity(isPeeking ? 0 : 1)
            .accessibilityHidden(isPeeking)
            .background {
                Color.clear
                    // White metadata can fall directly on bright artwork.
                    .overlay {
                        EllipticalGradient(
                            colors: [.black.opacity(0.72), .black.opacity(0.54), .clear],
                            center: UnitPoint(x: 0.12, y: 0.28),
                            startRadiusFraction: 0.1, endRadiusFraction: 0.49
                        )
                        .opacity(isPeeking ? 0 : 1)
                    }
                    .overlay { BackdropDim(offset: offset).opacity(isPeeking ? 0 : 1) }
                    .contentShape(.rect)
                    .gesture(peek)
                    .ignoresSafeArea()
            }
            .animation(.smooth(duration: 0.18), value: isPeeking)
        }

        // The second gesture keeps the hold alive until release or cancellation.
        private var peek: some Gesture {
            LongPressGesture(minimumDuration: 0.4)
                .sequenced(before: DragGesture(minimumDistance: 0))
                .updating(peeking) { phase, peeking, _ in
                    if case .second(true, _) = phase { peeking = true }
                }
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
