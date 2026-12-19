//
//  EntryDetailLandscapePanel.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/18.
//

#if os(iOS)
    import SwiftUI

    enum LandscapePanelMetrics: Sendable {
        case compact, expanded

        var barHeight: CGFloat { self == .expanded ? 56 : 48 }
        var panelInset: CGFloat { self == .expanded ? 24 : 0 }
        var bottomInset: CGFloat { self == .expanded ? 28 : 36 }
        static let grabberHeight: CGFloat = 24

        // Both the spacer and scroll geometry already exclude the fixed top margin.
        func travel(in height: CGFloat) -> CGFloat {
            max(0, height - bottomInset - barHeight + Self.grabberHeight)
        }

        // The transparent space above the resting bar belongs to the poster in full screen.
        func acceptsPullDown(at y: CGFloat, travel: CGFloat) -> Bool {
            self == .compact || (travel...(travel + barHeight)).contains(y)
        }

        // The software keyboard can leave less travel than the usual fade.
        // At full expansion the editor must remain visible and interactive.
        static func reveal(at distance: CGFloat, travel: CGFloat) -> CGFloat {
            guard travel > 0 else { return 0 }
            return min(1, max(0, distance / min(travel, 2 * Self.compact.bottomInset)))
        }
    }

    @MainActor @Observable
    final class PanelOffset {
        @ObservationIgnored var isDragging = false
        fileprivate var geometry = PanelGeometry(travel: 0, top: 0)
        // The header and cards finish their transition near the bottom.
        // Scrolling the remaining distance only updates the glass and the dim.
        fileprivate var reveal: CGFloat = 0
        private(set) var isExpanded = false
        fileprivate var isReturning = false

        fileprivate func update(_ geometry: PanelGeometry) {
            self.geometry = geometry
            if reveal != geometry.reveal { reveal = geometry.reveal }
            let expanded = progress > 0.5
            if isExpanded != expanded { isExpanded = expanded }
        }

        var progress: CGFloat {
            geometry.travel > 0 ? max(0, 1 - geometry.top / geometry.travel) : 0
        }

        var overscroll: CGFloat { max(0, geometry.top - geometry.travel) }
    }

    struct EntryDetailLandscapePanel<Details: View>: View {
        @Environment(EntryDetailSession.self) private var session
        @Environment(\.entryDetailReveal) private var reveal
        @State private var position = ScrollPosition()
        @State private var atBar = true
        let offset: PanelOffset
        let metrics: LandscapePanelMetrics
        let peek: ArtworkPeek
        let summary: LandscapeSummary?
        let details: Details
        let onPullDown: () -> Void

        var body: some View {
            ScrollView {
                VStack(spacing: 0) {
                    Color.clear
                        .containerRelativeFrame(.vertical) { [metrics] height, _ in metrics.travel(in: height) }
                        .contentShape(.rect)
                        .gesture(peek)

                    LazyVStack(spacing: 0, pinnedViews: .sectionHeaders) {
                        Section {
                            ZStack(alignment: .top) {
                                // Leave room to expand even when metadata is missing.
                                Color.clear.containerRelativeFrame(.vertical)
                                VStack(alignment: .leading, spacing: 20) {
                                    details
                                }
                                .padding(.horizontal, 12)
                                .padding(.bottom, LandscapePanelMetrics.grabberHeight)
                            }
                            .modifier(CardReveal(offset: offset))
                        } header: {
                            // The scroll margin reserves the grabber's space for
                            // every reveal, including Jump to Episodes and Edit.
                            PanelHeader(
                                offset: offset,
                                bar: LandscapeSummaryBar(
                                    summary: summary, metrics: metrics, onSummary: openSummary, expand: toggle
                                ),
                                toggle: toggle
                            )
                            .frame(height: 0)
                        }
                    }
                }
            }
            .contentMargins(.top, LandscapePanelMetrics.grabberHeight, for: .scrollContent)
            .scrollIndicators(.hidden, axes: .vertical)
            .supportedSwipeActionsContainer()
            .scrollPosition($position)
            // After a deep scroll, resizing offscreen rows can otherwise drag
            // the collapsed panel back to a previously visible episode.
            .transaction {
                if atBar { $0.scrollContentOffsetAdjustmentBehavior = .disabled }
            }
            .onDisappear { offset.isReturning = false }
            .onScrollPhaseChange { previous, phase, context in
                if phase == .interacting {
                    offset.isReturning = false
                    offset.isDragging = true
                } else if phase == .idle {
                    offset.isDragging = false
                }
                if previous == .interacting && (phase == .decelerating || phase == .idle) {
                    // Scroll phase velocity is in points/ms. The spring uses seconds.
                    settle(geometry: context.geometry, velocity: (context.velocity?.dy ?? 0) * 1_000)
                }
            }
            // A pull starting further up can collapse the panel, but only a
            // separate pull from the bar may attempt to dismiss the entry.
            .simultaneousGesture(pullDown, isEnabled: atBar)
            .onScrollGeometryChange(for: PanelGeometry.self) { [metrics] geometry in
                let travel = metrics.travel(in: geometry.containerSize.height)
                let y = geometry.contentOffset.y + geometry.contentInsets.top
                return PanelGeometry(
                    travel: travel, top: max(0, travel - y),
                    isDeep: y > travel + 2 * geometry.containerSize.height
                )
            } action: { _, geometry in
                guard geometry.travel > 0, offset.geometry != geometry else { return }
                let collapsed = geometry.top >= geometry.travel
                // Animate the glass on the way back without scrolling past
                // every intervening row and starting its artwork load.
                if offset.geometry.isDeep && collapsed {
                    withAnimation(.smooth(duration: 0.32)) { offset.update(geometry) }
                } else {
                    offset.update(geometry)
                }
                if collapsed != atBar { atBar = collapsed }
            }
            .preferredNavigationBarScrollEdgeEffect()
            .mask {
                VStack(spacing: 0) {
                    // Ease the fade across two handle heights so card edges
                    // and text disappear gradually as they pass under the lip.
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black.opacity(0.08), location: 0.2),
                            .init(color: .black.opacity(0.66), location: 0.5),
                            .init(color: .black.opacity(0.95), location: 0.8),
                            .init(color: .black, location: 1)
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                    .frame(height: LandscapePanelMetrics.grabberHeight * 2)
                    Rectangle()
                    if metrics == .expanded {
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: 16)
                    }
                }
            }
            .clipShape(.rect(cornerRadius: metrics == .expanded ? 30 : 0))
            .background { PanelGlass(offset: offset, metrics: metrics) }
        }

        private var pullDown: some Gesture {
            DragGesture(minimumDistance: 32)
                .onEnded { drag in
                    guard drag.translation.height > max(32, abs(drag.translation.width)) else { return }
                    if metrics.acceptsPullDown(at: drag.startLocation.y, travel: offset.geometry.travel) {
                        onPullDown()
                    }
                }
        }

        private func openSummary(_ summary: LandscapeSummary) {
            guard !offset.isDragging, !offset.isReturning else { return }
            summary.open(in: session, reveal: reveal)
        }

        private func toggle() {
            guard !offset.isDragging, !offset.isReturning else { return }
            if offset.isExpanded { PlaceholderTextEditor.dismissKeyboard() }
            if offset.geometry.isDeep {
                withAnimation(.easeOut(duration: 0.11), completionCriteria: .removed) {
                    offset.isReturning = true
                } completion: {
                    guard offset.isReturning else { return }
                    position.scrollTo(y: 0)
                    withAnimation(.easeIn(duration: 0.16)) { offset.isReturning = false }
                }
                return
            }
            withAnimation(.smooth(duration: 0.4)) {
                position.scrollTo(y: offset.isExpanded ? 0 : offset.geometry.travel)
            }
        }

        private func settle(geometry: ScrollGeometry, velocity: CGFloat) {
            let stops = offset.geometry
            let y = geometry.contentOffset.y + geometry.contentInsets.top
            guard y >= 0 else { return }
            // Leave ordinary scrolling alone unless its momentum would carry
            // the content back into the detents.
            if y >= stops.travel {
                let rate = UIScrollView.DecelerationRate.normal.rawValue
                let restingY = y + velocity / 1_000 * rate / (1 - rate)
                guard restingY < stops.travel else { return }
            }
            let target = stops.nearestStop(to: y + velocity * 0.15)
            let distance = target - y
            guard distance != 0 else { return }
            // A spring's initial velocity is in multiples of the remaining distance per second.
            let spring = Animation.interpolatingSpring(
                duration: 0.38, bounce: 0.12, initialVelocity: velocity / distance)
            // During the phase callback UIKit is still choosing its deceleration
            // target. A synchronous scroll there jumps straight to the destination.
            Task { @MainActor in
                withAnimation(spring) { position.scrollTo(y: target) }
            }
        }
    }

    fileprivate struct PanelGeometry: Equatable {
        let travel: CGFloat
        let top: CGFloat
        var isDeep = false

        // Morph the bottom edge and crossfade the two sets of controls
        // over the first part of the drag. No scroll insets change.
        var reveal: CGFloat {
            LandscapePanelMetrics.reveal(at: travel - top, travel: travel)
        }

        func nearestStop(to projected: CGFloat) -> CGFloat {
            projected < travel / 2 ? 0 : travel
        }
    }

    fileprivate struct CardReveal: ViewModifier {
        let offset: PanelOffset

        func body(content: Content) -> some View {
            let reveal = offset.reveal
            content
                .opacity(offset.isReturning ? 0 : max(0, reveal * 2 - 1))
                .allowsHitTesting(reveal == 1 && !offset.isReturning)
                .accessibilityHidden(reveal < 1 || offset.isReturning)
        }
    }

    fileprivate struct PanelGlass: View {
        let offset: PanelOffset
        let metrics: LandscapePanelMetrics

        var body: some View {
            let geometry = offset.geometry
            // The glass reaches the bottom before the cards fade in.
            let folded = max(0, 1 - geometry.reveal * 2)
            let pull = offset.overscroll
            let radius = metrics == .expanded ? 30 : metrics.barHeight / 2 * folded
            Color.clear
                .glassEffect(
                    .regular,
                    in: UnevenRoundedRectangle(
                        topLeadingRadius: 30, bottomLeadingRadius: radius,
                        bottomTrailingRadius: radius, topTrailingRadius: 30
                    )
                )
                .padding(.top, -6 * offset.progress)
                .overlay(alignment: .top) {
                    Capsule().fill(.secondary).frame(width: 32, height: 4)
                        .frame(height: LandscapePanelMetrics.grabberHeight)
                        .opacity(1 - folded)
                }
                .padding(.top, geometry.top)
                .padding(.bottom, metrics.bottomInset * folded - pull)
                .allowsHitTesting(false)
        }
    }

    fileprivate struct PanelHeader: View {
        let offset: PanelOffset
        let bar: LandscapeSummaryBar
        let toggle: () -> Void

        var body: some View {
            let reveal = offset.reveal
            ZStack {
                bar
                    // The zero-height header is centered a grabber height below the glass edge.
                    .offset(y: bar.metrics.barHeight / 2 - LandscapePanelMetrics.grabberHeight)
                    .opacity(max(0, 1 - reveal * 2))
                    .allowsHitTesting(reveal < 0.5)
                    .accessibilityHidden(reveal >= 0.5)
                Button(action: toggle) {
                    Color.clear.frame(height: 44).contentShape(.rect)
                }
                .offset(y: -LandscapePanelMetrics.grabberHeight / 2)
                .accessibilityLabel(offset.isExpanded ? Text("Collapse Details") : Text("Expand Details"))
                .allowsHitTesting(reveal >= 0.5)
                .accessibilityHidden(reveal < 0.5)
            }
            .buttonStyle(.plain)
        }
    }
#endif
