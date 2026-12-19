//
//  EntryDetailLandscapePanel.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/18.
//

#if os(iOS)
    import SwiftUI

    fileprivate enum PanelMetrics {
        // Keep the glass lip compact. The transparent button extends upward
        // over the artwork to preserve a full touch target at the bottom edge.
        static let grabberHeight: CGFloat = 24
        static let touchHeight: CGFloat = 44
        // From the center of the lip a finger can move only 12 pt before
        // leaving the screen. Require two thirds of that distance.
        static let dismissalDistance = grabberHeight / 3
        static let shape = UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30)
    }

    @MainActor @Observable
    final class PanelOffset {
        @ObservationIgnored var isDragging = false
        fileprivate var geometry = PanelGeometry(travel: 0, top: 0)
        fileprivate var isExpanded = false

        var progress: CGFloat {
            geometry.travel > 0 ? max(0, 1 - geometry.top / geometry.travel) : 0
        }
    }

    struct EntryDetailLandscapePanel<Peek: Gesture, Details: View>: View {
        @State private var position = ScrollPosition()
        @State private var atHandle = false
        let offset: PanelOffset
        let peek: Peek
        let details: Details
        let onPullDown: () -> Void

        var body: some View {
            ScrollView {
                VStack(spacing: 0) {
                    // The content margin is already excluded from the container height.
                    Color.clear.containerRelativeFrame(.vertical)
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
                                .padding(.bottom, PanelMetrics.grabberHeight)
                            }
                        } header: {
                            // The scroll margin reserves the grabber's space for
                            // every reveal, including Jump to Episodes and Edit.
                            PanelGrabber(position: $position, offset: offset)
                                .frame(height: 0, alignment: .bottom)
                        }
                    }
                }
            }
            .contentMargins(.top, PanelMetrics.grabberHeight, for: .scrollContent)
            .scrollIndicators(.hidden, axes: .vertical)
            .supportedSwipeActionsContainer()
            .scrollPosition($position)
            .onScrollPhaseChange { previous, phase, context in
                if phase == .interacting {
                    offset.isDragging = true
                } else if phase == .idle {
                    offset.isDragging = false
                }
                if previous == .interacting && (phase == .decelerating || phase == .idle) {
                    // Scroll phase velocity is in points/ms. The spring uses seconds.
                    settle(geometry: context.geometry, velocity: (context.velocity?.dy ?? 0) * 1_000)
                }
            }
            // Only half a handle of screen remains for a downward pull. That
            // is too short for the sheet pan, and a dismiss-disabled compact
            // sheet doesn't report a dismissal attempt. Observe release only
            // for a drag begun at the lowest detent. Scrolling still owns motion.
            .simultaneousGesture(
                DragGesture(minimumDistance: PanelMetrics.dismissalDistance, coordinateSpace: .global).onEnded { drag in
                    if drag.translation.height > PanelMetrics.dismissalDistance,
                        drag.translation.height > abs(drag.translation.width)
                    {
                        onPullDown()
                    }
                },
                isEnabled: atHandle
            )
            .onScrollGeometryChange(for: PanelGeometry.self) { geometry in
                let travel = geometry.containerSize.height
                let y = geometry.contentOffset.y + geometry.contentInsets.top
                return PanelGeometry(travel: travel, top: max(0, travel - y))
            } action: { _, geometry in
                guard geometry.travel > 0, offset.geometry != geometry else { return }
                // During rotation the first layout may still have portrait height.
                if offset.geometry.travel != geometry.travel, !position.isPositionedByUser {
                    position.scrollTo(y: geometry.travel / 2)
                }
                offset.geometry = geometry
                // A programmatic reset during rotation can finish without an
                // idle phase. Derive the detent from the actual resting offset.
                let handleOnly = geometry.top >= geometry.travel
                if handleOnly != atHandle { atHandle = handleOnly }
                let expanded = offset.progress > 0.75  // Closer to full than half.
                if offset.isExpanded != expanded { offset.isExpanded = expanded }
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
                    .frame(height: PanelMetrics.grabberHeight * 2)
                    Rectangle()
                }
            }
            .background { PanelGlass(offset: offset) }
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

        func nearestStop(to projected: CGFloat) -> CGFloat {
            if projected < travel * 0.25 { return 0 }
            return projected < travel * 0.75 ? travel / 2 : travel
        }
    }

    fileprivate struct PanelGlass: View {
        let offset: PanelOffset

        var body: some View {
            Color.clear
                .glassEffect(.regular, in: PanelMetrics.shape)
                .padding(.top, -PanelMetrics.grabberHeight / 4 * offset.progress)
                .overlay(alignment: .top) {
                    Capsule().fill(.secondary).frame(width: 30, height: 4)
                        .frame(height: PanelMetrics.grabberHeight)
                }
                .padding(.top, offset.geometry.top)
                .allowsHitTesting(false)
        }
    }

    fileprivate struct PanelGrabber: View {
        @Binding var position: ScrollPosition
        let offset: PanelOffset

        var body: some View {
            Button {
                guard !offset.isDragging else { return }
                withAnimation(.smooth) {
                    let travel = offset.geometry.travel
                    position.scrollTo(y: offset.isExpanded ? travel / 2 : travel)
                }
            } label: {
                Color.clear
                    .frame(height: PanelMetrics.touchHeight)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(offset.isExpanded ? Text("Collapse Details") : Text("Expand Details"))
        }
    }
#endif
