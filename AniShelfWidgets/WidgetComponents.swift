//
//  WidgetComponents.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/7.
//

import SwiftUI
import WidgetKit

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

struct WidgetSecondaryTextStyle: ViewModifier {
    @Environment(\.widgetRenderingMode) private var renderingMode

    func body(content: Content) -> some View {
        content.foregroundStyle(renderingMode == .fullColor ? .secondary : .primary)
    }
}

extension View {
    func widgetSecondaryText() -> some View {
        modifier(WidgetSecondaryTextStyle())
    }
}

struct WidgetPoster: View {
    let filename: String?
    let width: CGFloat
    let height: CGFloat
    var isHero = false
    @Environment(\.redactionReasons) private var redaction

    var body: some View {
        let image = redaction.contains(.placeholder) ? nil : filename.flatMap(Self.image)
        let radius = min(16, max(4, min(width, height) * 0.11))
        Color.secondary.opacity(redaction.contains(.placeholder) ? 0.20 : 0.12)
            .frame(width: width, height: height)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .widgetAccentedRenderingMode(.accentedDesaturated)
                        .scaledToFill()
                } else if !redaction.contains(.placeholder) {
                    Image(systemName: "film")
                        .font(isHero ? .title3 : .caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .clipShape(.rect(cornerRadius: radius))
            .accessibilityHidden(true)
    }

    private static func image(named name: String) -> UIImage? {
        if let sample = WidgetSampleArtwork(rawValue: name) {
            return sample.image
        }
        return WidgetSnapshotFiles.shared.flatMap { UIImage(contentsOfFile: $0.image(name).path) }
    }
}

extension View {
    @ViewBuilder
    func widgetRowLink(to route: WidgetRoute, enabled: Bool) -> some View {
        if enabled {
            Link(destination: route.url) {
                contentShape(.rect)
            }
        } else {
            self
        }
    }
}
