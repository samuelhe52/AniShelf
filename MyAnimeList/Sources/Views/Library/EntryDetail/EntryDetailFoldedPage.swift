//
//  EntryDetailFoldedPage.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/20.
//

#if os(iOS)
    import SwiftUI

    enum ExpandedDetailLayout: Equatable {
        case landscape(bookDivision: CGRect?)
        case portrait(columns: Bool, tabletopDivision: CGRect? = nil)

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
                self =
                    division.width < division.height
                    ? .landscape(bookDivision: division) : .portrait(columns: false, tabletopDivision: division)
            } else if size.width + insets.leading + insets.trailing >= size.height + insets.top + insets.bottom {
                self = .landscape(bookDivision: nil)
            } else {
                // Allow two readable columns, their gutter and the outer margins.
                self = .portrait(columns: size.width >= 800)
            }
        }

        // Rotate and resize with the window. Only crossing a fold within the
        // same orientation needs its own animation.
        func changesPosture(from previous: Self) -> Bool {
            switch (previous, self) {
            case (.landscape(nil), .landscape(.some)), (.landscape(.some), .landscape(nil)),
                (.portrait(_, nil), .portrait(_, .some)), (.portrait(_, .some), .portrait(_, nil)):
                true
            default:
                false
            }
        }
    }

    struct EntryDetailTabletopShortcut: View {
        @Environment(EntryDetailSession.self) private var session
        @Environment(\.entryDetailReveal) private var reveal
        let summary: LandscapeSummary

        var body: some View {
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
    }

    struct EntryDetailBookFeed<Details: View>: View {
        let division: CGRect
        let details: Details

        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                Text(LocalizedStringResource("EntryDetail.details", defaultValue: "Details"))
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                    .padding(.leading, division.width / 2)
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        details
                    }
                    .padding(.leading, division.width / 2)
                    .padding(.trailing, 12)
                    .padding(.bottom, 20)
                }
                .contentMargins(.top, 12, for: .scrollContent)
                .scrollDismissesKeyboard(.interactively)
                .supportedSwipeActionsContainer()
                .preferredNavigationBarScrollEdgeEffect()
                .mask { EntryDetailFeedMask() }
            }
        }
    }

    struct EntryDetailFeedMask: View {
        var body: some View {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                    .frame(height: 12)
                Rectangle()
            }
            // Extend only the mask. ScrollView keeps the bottom inset for the last card.
            .ignoresSafeArea(.container, edges: .bottom)
        }
    }
#endif
