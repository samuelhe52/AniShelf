//
//  WidgetComponents.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

import AppIntents
import ImageIO
import SubjectFrame
import SwiftUI
import WidgetKit

struct WidgetArtworkConfiguration: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Artwork"

    @Parameter(title: "Always Show in Full Color", default: false) var fullColorArtwork: Bool

    static var parameterSummary: some ParameterSummary {
        When(widgetFamily: .oneOf, [.systemSmall, .systemMedium, .systemLarge]) {
            Summary { \.$fullColorArtwork }
        } otherwise: {
            // Lock Screen accessories don't show artwork.
            Summary()
        }
    }
}

enum WidgetTypesetting {
    // WidgetKit can lay out text under the device language while drawing in the app's language.
    // Keep its measurements and glyph fallback in the same script, including on the Home Screen.
    static let language = Locale.Language(identifier: Bundle.main.preferredLocalizations.first ?? "en")
}

enum WidgetEntryPresentation {
    case live
    case preview
    case placeholder

    var isLive: Bool { self == .live }

    var redaction: RedactionReasons { self == .placeholder ? .placeholder : [] }
}

struct WidgetHeading: View {
    let title: LocalizedStringResource
    let icon: String

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: icon)
                .foregroundStyle(.blue)
                .widgetAccentable()
        }
        .font(.caption.weight(.semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .accessibilityAddTraits(.isHeader)
    }
}

struct WidgetEmptyState: View {
    let title: LocalizedStringResource
    let icon: String
    let message: LocalizedStringResource
    let recovery: LocalizedStringResource
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !textSize.isAccessibilitySize {
                WidgetHeading(title: title, icon: icon)
                    .padding(.bottom, 6)
            }
            Text(message)
                .font(.headline)
                .lineLimit(textSize.isAccessibilitySize ? 2 : 3)
                .layoutPriority(1)
            Text(recovery)
                .font(.caption)
                .widgetSecondaryText()
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }
}

extension EnvironmentValues {
    /// How many lines a small widget's title may take under an artwork band.
    @Entry var widgetBandTitleLines = 1
    @Entry var widgetHasArtworkScrim = false
    @Entry var widgetFullColorArtwork = false

    var widgetIsInStandBy: Bool {
        // A vibrant widget on the Mac desktop can also have its background removed.
        #if os(iOS)
            !showsWidgetContainerBackground && widgetRenderingMode != .accented
        #else
            false
        #endif
    }
}

extension EdgeInsets {
    /// A medium list sits 4 pt closer to the top and bottom edges. The heading's and the
    /// last row's line boxes already add that space, and it lets three rows keep a clear
    /// gap under the heading.
    func forList(in family: WidgetFamily) -> EdgeInsets {
        guard family == .systemMedium else { return self }
        return EdgeInsets(top: top - 4, leading: leading, bottom: bottom - 4, trailing: trailing)
    }
}

struct WidgetSecondaryTextStyle: ViewModifier {
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.widgetHasArtworkScrim) private var hasArtworkScrim

    @ViewBuilder
    func body(content: Content) -> some View {
        if hasArtworkScrim {
            content.foregroundStyle(.white.opacity(0.82))
        } else {
            content.foregroundStyle(renderingMode == .fullColor ? .secondary : .primary)
        }
    }
}

extension View {
    func widgetSecondaryText() -> some View {
        modifier(WidgetSecondaryTextStyle())
    }
}

struct WidgetArtwork: View {
    enum RoundedCorners {
        case all
        case trailing
        case none
    }

    let filename: String?
    let width: CGFloat
    let height: CGFloat
    var isHero = false
    var hasBottomCaption = false
    var roundedCorners: RoundedCorners = .all
    var fallbackFilename: String?
    @Environment(\.redactionReasons) private var redaction
    @Environment(\.widgetFullColorArtwork) private var fullColorArtwork

    var body: some View {
        let artwork =
            redaction.contains(.placeholder)
            ? nil : filename.flatMap(image) ?? fallbackFilename.flatMap(image)
        let radius = min(16, max(4, min(width, height) * 0.11))
        Color.secondary.opacity(redaction.contains(.placeholder) ? 0.20 : 0.12)
            .frame(width: width, height: height)
            .overlay {
                if let artwork {
                    Image(decorative: artwork.image, scale: 1)
                        .resizable()
                        .widgetAccentedRenderingMode(fullColorArtwork ? .fullColor : .accentedDesaturated)
                        .scaledToFill()
                        .offset(artwork.offset)
                } else if !redaction.contains(.placeholder) {
                    Image(systemName: "film")
                        .font(isHero ? .title3 : .caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .clipShape(
                .rect(
                    topLeadingRadius: roundedCorners == .all ? radius : 0,
                    bottomLeadingRadius: roundedCorners == .all ? radius : 0,
                    bottomTrailingRadius: roundedCorners == .none ? 0 : radius,
                    topTrailingRadius: roundedCorners == .all || roundedCorners == .trailing ? radius : 0
                )
            )
            .accessibilityHidden(true)
    }

    private func image(named name: String) -> (image: CGImage, offset: CGSize)? {
        if let sample = WidgetSampleArtwork(rawValue: name) {
            return sample.image.map { ($0, .zero) }
        }
        guard let url = WidgetSnapshotFiles.shared?.image(name),
            let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        guard isHero, let analysis = ArtworkAnalysis.read(from: source) else { return (image, .zero) }
        let frame = CGSize(width: width, height: height)
        let crop = analysis.crop(
            imageSize: CGSize(width: image.width, height: image.height), frameSize: frame,
            hasBottomCaption: hasBottomCaption
        )
        return (image, crop.offset(in: frame))
    }
}

/// WidgetKit tints ordinary gradients white. Mask a full-color black pixel instead
/// of rasterizing another copy of the artwork for each caption.
struct WidgetArtworkScrim<Shade: View>: View {
    @ViewBuilder var shade: Shade
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        if renderingMode == .accented {
            Image(size: CGSize(width: 1, height: 1), opaque: true) { context in
                context.fill(Path(CGRect(x: 0, y: 0, width: 1, height: 1)), with: .color(.black))
            }
            .resizable()
            .widgetAccentedRenderingMode(.fullColor)
            .mask { ZStack { shade } }
        } else {
            shade
        }
    }
}

struct WidgetArtworkFade: View {
    let textStart: CGFloat

    var body: some View {
        LinearGradient(
            stops: [
                .init(color: .black, location: max(0, textStart - 0.36)),
                .init(color: .black.opacity(0.78), location: max(0, textStart - 0.20)),
                .init(color: .black.opacity(0.18), location: textStart),
                .init(color: .clear, location: 1)
            ],
            startPoint: .top, endPoint: .bottom
        )
    }
}

struct WidgetArtworkBand<Details: View>: View {
    let filename: String?
    var fallbackFilename: String?
    var flexibleHeight = false
    @ViewBuilder var details: Details
    @Environment(\.widgetContentMargins) private var margins
    @Environment(\.widgetIsInStandBy) private var standby
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetFullColorArtwork) private var fullColorArtwork

    private var usesScrim: Bool {
        renderingMode == .fullColor || (family == .systemSmall && renderingMode == .accented && fullColorArtwork)
    }

    var body: some View {
        GeometryReader { bounds in
            if !flexibleHeight && !standby {
                let fullBleed = family == .systemSmall
                WidgetArtworkLayout(maxTextHeight: fullBleed ? nil : bounds.size.height * 0.40 - 10) {
                    GeometryReader { unobscured in
                        if fullBleed {
                            fullBleedArtwork(size: bounds.size, textTop: unobscured.size.height)
                        } else {
                            extendedArtwork(size: bounds.size, textTop: unobscured.size.height)
                        }
                    }
                    extendedDetails(fullBleed: fullBleed)
                }
            } else {
                let bandHeight = bounds.size.height * 0.55
                VStack(alignment: .leading, spacing: flexibleHeight ? 5 : 0) {
                    artwork
                        .frame(
                            minHeight: flexibleHeight ? 100 : bandHeight, maxHeight: flexibleHeight ? nil : bandHeight
                        )
                    details
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(
                            EdgeInsets(
                                top: flexibleHeight ? 0 : margins.top, leading: margins.leading,
                                bottom: margins.bottom, trailing: margins.trailing
                            )
                        )
                        .layoutPriority(1)
                }
            }
        }
    }

    @ViewBuilder
    private func fullBleedArtwork(size: CGSize, textTop: CGFloat) -> some View {
        let textStart = textTop / max(size.height, 1)
        let image = WidgetArtwork(
            filename: filename, width: size.width, height: size.height, isHero: true, hasBottomCaption: true,
            roundedCorners: .none,
            fallbackFilename: fallbackFilename
        )
        if usesScrim {
            image.overlay {
                WidgetArtworkScrim {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: max(0, textStart - 0.36)),
                            .init(color: .black.opacity(0.22), location: max(0, textStart - 0.20)),
                            .init(color: .black.opacity(0.70), location: textStart),
                            .init(color: .black.opacity(0.90), location: 1)
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                }
            }
            .accessibilityHidden(true)
        } else {
            image.mask { WidgetArtworkFade(textStart: textStart) }
        }
    }

    private func extendedDetails(fullBleed: Bool) -> some View {
        details
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(
                EdgeInsets(
                    top: 0, leading: margins.leading,
                    bottom: fullBleed ? max(0, margins.bottom - 3) : margins.bottom, trailing: margins.trailing
                )
            )
            .environment(\.colorScheme, usesScrim ? .dark : colorScheme)
            .environment(\.widgetBandTitleLines, fullBleed ? 2 : 1)
            .environment(\.widgetHasArtworkScrim, usesScrim)
    }

    /// WidgetKit can't render `backgroundExtensionEffect()`, so this draws the same idea:
    /// a blurred mirror of the band continues under the text, and the sharp band fades into it.
    @ViewBuilder
    private func extendedArtwork(size: CGSize, textTop: CGFloat) -> some View {
        // Crossfade around the first line, even when there is no synopsis.
        let textStart = textTop / max(size.height, 1)
        let bandHeight = min(size.height, textTop + size.height * 0.05)
        let band = WidgetArtwork(
            filename: filename, width: size.width, height: bandHeight, isHero: true, roundedCorners: .none,
            fallbackFilename: fallbackFilename
        )
        if renderingMode == .fullColor {
            reflectedBand(band, size: size, bandHeight: bandHeight, textStart: textStart)
        } else {
            band.mask { WidgetArtworkFade(textStart: textTop / max(bandHeight, 1)) }
        }
    }

    private func reflectedBand(_ band: WidgetArtwork, size: CGSize, bandHeight: CGFloat, textStart: CGFloat)
        -> some View
    {
        // Blur a quarter-size copy: a full-size blur exceeds what a large widget can render.
        let scale: CGFloat = 0.25
        let smallBand = WidgetArtwork(
            filename: filename, width: size.width * scale, height: bandHeight * scale, isHero: true,
            roundedCorners: .none, fallbackFilename: fallbackFilename
        )
        return ZStack(alignment: .top) {
            VStack(spacing: 0) {
                smallBand
                smallBand.scaleEffect(x: 1, y: -1)
            }
            .frame(width: size.width * scale, height: size.height * scale, alignment: .top)
            .clipped()
            .blur(radius: 30 * scale, opaque: true)
            .scaleEffect(1 / scale, anchor: .topLeading)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            band
                .mask {
                    LinearGradient(
                        stops: [.init(color: .black, location: 0.87), .init(color: .clear, location: 1)],
                        startPoint: .top, endPoint: .bottom
                    )
                }
            LinearGradient(
                stops: [
                    .init(color: .clear, location: max(0, textStart - 0.25)),
                    .init(color: .black.opacity(0.2), location: max(0, textStart - 0.15)),
                    .init(color: .black.opacity(0.69), location: textStart),
                    .init(color: .black.opacity(0.84), location: 1)
                ],
                startPoint: .top, endPoint: .bottom
            )
        }
        .frame(width: size.width, height: size.height)
        .accessibilityHidden(true)
    }

    private var artwork: some View {
        GeometryReader { artwork in
            WidgetArtwork(
                filename: filename, width: artwork.size.width, height: artwork.size.height, isHero: true,
                roundedCorners: .none, fallbackFilename: fallbackFilename
            )
        }
    }
}

/// Give the artwork the height above the actual caption, not its full line budget.
fileprivate struct WidgetArtworkLayout: Layout {
    let maxTextHeight: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let textProposal = ProposedViewSize(width: bounds.width, height: maxTextHeight)
        let textHeight = subviews[1].sizeThatFits(textProposal).height
        let textTop = max(0, bounds.height - textHeight)
        subviews[0].place(
            at: bounds.origin, anchor: .topLeading, proposal: .init(width: bounds.width, height: textTop))
        subviews[1].place(at: CGPoint(x: bounds.minX, y: bounds.maxY), anchor: .bottomLeading, proposal: textProposal)
    }
}

extension View {
    @ViewBuilder
    func widgetRowLink(to route: WidgetRoute, enabled: Bool) -> some View {
        if enabled {
            Link(destination: route.url) {
                contentShape(.rect)
            }
            #if os(macOS)
                .buttonStyle(.plain)
            #endif
        } else {
            self
        }
    }
}

/// Stacks rows at their ideal heights. When the rows fill the space and another row
/// would not fit, it spreads the leftover height between them (up to `maxExtraSpacing`
/// per gap) and centers the rest, instead of leaving a gap at the bottom. A short list
/// stays top-aligned.
struct WidgetRowStack: Layout {
    var spacing: CGFloat
    var maxExtraSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let heights = idealHeights(subviews, width: proposal.width)
        let natural = naturalHeight(heights)
        let width = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        if let available = proposal.height, fills(available, natural: natural, heights: heights) {
            return CGSize(width: width, height: available)
        }
        return CGSize(width: width, height: natural)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let heights = idealHeights(subviews, width: bounds.width)
        let natural = naturalHeight(heights)
        let fillsSpace = fills(bounds.height, natural: natural, heights: heights)
        let leftover = fillsSpace ? bounds.height - natural : 0
        let extra = fillsSpace ? min(maxExtraSpacing, leftover / CGFloat(subviews.count - 1)) : 0
        var y = bounds.minY + (leftover - extra * CGFloat(max(0, subviews.count - 1))) / 2
        for (subview, height) in zip(subviews, heights) {
            subview.place(
                at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading,
                proposal: ProposedViewSize(width: bounds.width, height: height)
            )
            y += height + spacing + extra
        }
    }

    private func idealHeights(_ subviews: Subviews, width: CGFloat?) -> [CGFloat] {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
    }

    private func naturalHeight(_ heights: [CGFloat]) -> CGFloat {
        heights.reduce(0, +) + spacing * CGFloat(max(0, heights.count - 1))
    }

    private func fills(_ available: CGFloat, natural: CGFloat, heights: [CGFloat]) -> Bool {
        guard heights.count > 1, available.isFinite, available > natural else { return false }
        let averageRow = heights.reduce(0, +) / CGFloat(heights.count)
        return available - natural < averageRow + spacing
    }
}
