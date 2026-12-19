//
//  EntryDetailHeaderComponents.swift
//  MyAnimeList
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/5/21.
//

import DataProvider
import SwiftUI

struct EntryDetailHeroSection: View {
    let image: TMDbImage?
    let logoImage: TMDbImage?
    let displayTitle: String
    let subtitleText: String?
    let metadataLineItems: [String]
    let genreNames: [String]
    let accentColor: Color
    let pageBackground: Color
    let scrollCoordinateSpaceName: String
    let height: CGFloat

    var body: some View {
        GeometryReader { proxy in
            let overscroll = max(
                proxy.frame(in: .named(scrollCoordinateSpaceName)).minY,
                0
            )
            let stretchedHeight = height + overscroll

            hero(width: proxy.size.width, height: stretchedHeight)
                .offset(y: -overscroll)
        }
        .frame(height: height)
    }

    private func hero(width: CGFloat, height: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            heroBackground
                .clipped()
                .verticalBarBackgroundExtension()

            heroText
        }
        // A portrait fallback must fill these bounds without increasing the layout height
        // and pushing the title over the controls below it.
        .frame(width: width, height: height)
    }

    /// The artwork and its scrims, which extend under iPhone Duo's vertical bar; the text stays
    /// inset.
    @ViewBuilder
    private var heroBackground: some View {
        #if os(macOS)
            // The inspector sits on a system material, so the artwork fades to transparent
            // instead of to a color.
            Color.clear
                .overlay {
                    EntryDetailHeroArtwork(image: image, accentColor: accentColor)
                }
                // A lighter top scrim than iOS; the toolbar's glass controls need less help.
                .overlay {
                    LinearGradient(
                        colors: [.black.opacity(0.25), .clear],
                        startPoint: .top,
                        endPoint: UnitPoint(x: 0.5, y: 0.2)
                    )
                }
                .overlay { textScrim }
                .mask {
                    LinearGradient(
                        // Like the iOS fade, the text overlaps the lower part.
                        stops: [.init(color: .black, location: 0.7), .init(color: .clear, location: 1)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
        #else
            Color.clear
                .overlay {
                    EntryDetailHeroArtwork(image: image, accentColor: accentColor)
                }
                // Top scrim — keeps toolbar buttons legible
                .overlay {
                    LinearGradient(
                        colors: [.black.opacity(0.42), .clear],
                        startPoint: .top,
                        endPoint: UnitPoint(x: 0.5, y: 0.22)
                    )
                }
                .overlay { textScrim }
                // Fade bottom edge into page background
                .overlay(alignment: .bottom) {
                    LinearGradient(
                        colors: [.clear, pageBackground],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 120)
                }
        #endif
    }

    /// Gradient scrim for text legibility.
    private var textScrim: some View {
        LinearGradient(
            colors: [.clear, .black.opacity(0.78)],
            startPoint: UnitPoint(x: 0.5, y: 0.35),
            endPoint: .bottom
        )
    }

    private var heroText: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)

            EntryDetailHeroTextBlock(
                logoImage: logoImage,
                displayTitle: displayTitle,
                subtitleText: subtitleText,
                metadataLineItems: metadataLineItems,
                genreNames: genreNames
            )
            .frame(maxWidth: 360)
            .padding(.horizontal, 24)
            .padding(.bottom, 36)
            .frame(maxWidth: .infinity)
        }
    }
}

/// The title artwork and its supporting lines.
///
/// The portrait hero centers this block; the landscape page leads it in the left column.
struct EntryDetailHeroTextBlock: View {
    enum Alignment {
        case center
        case leading

        var horizontal: HorizontalAlignment {
            switch self {
            case .center: .center
            case .leading: .leading
            }
        }

        var text: TextAlignment {
            switch self {
            case .center: .center
            case .leading: .leading
            }
        }

        var frameAlignment: SwiftUI.Alignment {
            switch self {
            case .center: .center
            case .leading: .leading
            }
        }
    }

    /// White over the dark hero scrim, or the system's primary color over a bright still.
    enum Tone {
        case onImage
        case system

        var foreground: Color {
            switch self {
            case .onImage: .white
            case .system: .primary
            }
        }

        var subtitleOpacity: Double { self == .onImage ? 0.82 : 0.85 }
        var metadataOpacity: Double { self == .onImage ? 0.68 : 0.8 }
        var genreOpacity: Double { self == .onImage ? 0.56 : 0.68 }
    }

    let logoImage: TMDbImage?
    let displayTitle: String
    let subtitleText: String?
    let metadataLineItems: [String]
    let genreNames: [String]
    var alignment: Alignment = .center
    var tone: Tone = .onImage
    /// The landscape page puts a readable surface behind the supporting copy.
    var showsSupportingTextBackdrop: Bool = false
    var supportingTextOpacity: Double = 1
    /// Keeps each supporting line on one row when the copy sits beside a detail column.
    var singleLineSupportingText: Bool = false
    var logoHeight: CGFloat = 78

    private var hasSupportingText: Bool {
        subtitleText != nil || !metadataLineItems.isEmpty || !genreNames.isEmpty
    }

    var body: some View {
        VStack(alignment: alignment.horizontal, spacing: 6) {
            if let logoImage {
                KFImageView(image: logoImage, diskCacheExpiration: .longTerm)
                    .id(logoImage)
                    .scaledToFit()
                    .frame(maxWidth: 280, alignment: alignment.frameAlignment)
                    .frame(height: logoHeight)
                    .shadow(color: .black.opacity(0.28), radius: 10, y: 6)
            } else {
                Text(displayTitle)
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(tone.foreground)
                    .lineLimit(3)
                    .minimumScaleFactor(0.78)
                    .multilineTextAlignment(alignment.text)
            }

            if hasSupportingText {
                supportingText
                    .modifier(EntryDetailSupportingTextBackdrop(isEnabled: showsSupportingTextBackdrop))
                    .opacity(supportingTextOpacity)
                    .accessibilityHidden(supportingTextOpacity == 0)
            }
        }
    }

    @ViewBuilder
    private var supportingText: some View {
        VStack(alignment: alignment.horizontal, spacing: 6) {
            if let subtitleText {
                Text(subtitleText)
                    .font(.subheadline.weight(.regular))
                    .foregroundStyle(tone.foreground.opacity(tone.subtitleOpacity))
                    .lineLimit(singleLineSupportingText ? 1 : 2)
                    .minimumScaleFactor(singleLineSupportingText ? 0.75 : 1)
                    .multilineTextAlignment(alignment.text)
            }

            if !metadataLineItems.isEmpty {
                Text(metadataLineItems.joined(separator: "  ·  "))
                    .font(.footnote)
                    .foregroundStyle(tone.foreground.opacity(tone.metadataOpacity))
                    .lineLimit(singleLineSupportingText ? 1 : 2)
                    .minimumScaleFactor(singleLineSupportingText ? 0.75 : 1)
                    .multilineTextAlignment(alignment.text)
            }

            if !genreNames.isEmpty {
                Text(genreNames.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(tone.foreground.opacity(tone.genreOpacity))
                    .lineLimit(1)
                    .minimumScaleFactor(singleLineSupportingText ? 0.75 : 1)
                    .multilineTextAlignment(alignment.text)
            }
        }
    }
}

/// A frosted surface that keeps the supporting text legible over any still.
fileprivate struct EntryDetailSupportingTextBackdrop: ViewModifier {
    let isEnabled: Bool

    func body(content: Content) -> some View {
        if isEnabled {
            content
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .popupGlassPanel(cornerRadius: 14)
        } else {
            content
        }
    }
}

/// The hero still and its fallback, shared by the portrait hero and the landscape page.
struct EntryDetailHeroArtwork: View {
    let image: TMDbImage?
    let accentColor: Color

    var body: some View {
        if let image {
            // The Mac inspector reuses this view across entries; a new image is a new view.
            KFImageView(image: image, diskCacheExpiration: .longTerm)
                .id(image)
                .scaledToFill()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            LinearGradient(
                colors: [accentColor.opacity(0.45), Color.blue.opacity(0.25)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                Image(systemName: "sparkles.tv")
                    .font(.system(size: 52))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
    }
}

/// The full-screen still for immersive entry detail pages.
///
/// TMDb artwork is layered over the app's day or night backdrop, which keeps the page
/// filled while the image loads and remains visible if it is missing or fails to load.
struct EntryDetailImmersiveBackdrop: View {
    let image: TMDbImage?

    @Environment(\.colorScheme) private var colorScheme
    @State private var imageLoaded = false

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if let image {
                    KFImageView(
                        image: image,
                        diskCacheExpiration: .longTerm,
                        imageLoaded: $imageLoaded
                    )
                    .id(image)
                    .scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
                }

                if image == nil || !imageLoaded {
                    Image(colorScheme == .dark ? "anishelf-bg-night" : "anishelf-bg-day")
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
    }
}

struct DetailStatCard: View {
    @Environment(\.popupPanelStyle) private var panelStyle
    let card: EntryDetailStatCard

    private var valueIsShrinkable: Bool { card.valueIsShrinkable }

    var body: some View {
        switch panelStyle {
        case .glass: tile
        case .grouped: compactTile
        }
    }

    /// One column of the Mac inspector's metric strip: a bold value over a gray caption.
    private var compactTile: some View {
        VStack(spacing: 2) {
            Text(card.value)
                .font(.title3.weight(.semibold))
                .lineLimit(1)
                .allowsTightening(valueIsShrinkable)
                .minimumScaleFactor(valueIsShrinkable ? 0.6 : 1)
            Text(String(localized: card.title))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var tile: some View {
        VStack(alignment: .leading) {
            Image(systemName: card.symbolName)
                .font(.headline)
                .foregroundStyle(.blue)
            Spacer()
            Text(card.value)
                .font(.title3.weight(.bold))
                .allowsTightening(valueIsShrinkable)
                .minimumScaleFactor(valueIsShrinkable ? 0.65 : 1)
            Spacer()
            Text(String(localized: card.title))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 85, maxHeight: 85, alignment: .topLeading)
        .padding(16)
        .popupGlassPanel(cornerRadius: 24)
    }
}

struct EntryDetailQuickActionsRow: View {
    @State private var favoriteFeedback = false
    @Environment(\.popupPanelStyle) private var panelStyle
    @State private var editingReminder: AiringReminderSubscription?
    @State private var newCategoryPrompt: LibraryCategoryNamePrompt?

    let entry: AnimeEntry
    let openInLinks: EntryOpenInLinks
    let isFavorite: Bool
    let isCentered: Bool
    let showsConvertAction: Bool
    let conversionInProgress: Bool
    let convertMenuTitle: () -> LocalizedStringResource
    let dropActionTitle: LocalizedStringResource
    let dropActionSystemImage: String
    let dropActionIsDestructive: Bool
    let broadcastPhase: EntryDetailBroadcastModel.Phase
    let airingReminderContext: EntryDetailAiringReminderContext
    let hasAiringReminder: Bool
    let onShare: () -> Void
    let onToggleFavorite: () -> Void
    let onChangePoster: () -> Void
    let canRefreshMetadata: Bool
    let onRefreshMetadata: () -> Void
    let onPresentBroadcastValidation: () -> Void
    let onRetryBroadcast: () -> Void
    let onConvert: () async -> Void
    let onToggleDroppedStatus: () -> Void
    var rowSpacing: CGFloat? = nil

    /// The Mac inspector uses compact bordered buttons instead of large glass circles.
    private var isCompact: Bool { panelStyle == .grouped }

    var body: some View {
        HStack(spacing: rowSpacing ?? (isCompact ? 6 : 10)) {
            if isCentered {
                Spacer(minLength: 0)
            }

            EntryDetailOpenInMenu(links: openInLinks, entryID: entry.libraryIdentity)

            PopupActionCircleButton(
                systemImage: "square.and.arrow.up",
                verticalOffset: -1,
                action: onShare
            )
            .macHelp(Text("Share"))

            PopupActionCircleButton(
                systemImage: isFavorite ? "heart.fill" : "heart",
                tint: isFavorite ? .pink : .primary,
                action: {
                    favoriteFeedback.toggle()
                    onToggleFavorite()
                }
            )
            .sensoryFeedback(.impact(weight: .light), trigger: favoriteFeedback)
            .macHelp(Text(isFavorite ? "Remove from Favorites" : "Add to Favorites"))

            Menu {
                let broadcastMenuContent = EntryDetailBroadcastMenuContent(
                    phase: broadcastPhase,
                    airingReminderContext: airingReminderContext,
                    hasAiringReminder: hasAiringReminder,
                    onPresentValidation: onPresentBroadcastValidation,
                    onRetry: onRetryBroadcast,
                    onPresentReminderTiming: { editingReminder = $0 }
                )
                broadcastMenuContent

                if broadcastMenuContent.isVisible {
                    Divider()
                }

                Button(action: onChangePoster) {
                    Label(EntryDetailL10n.changePoster, systemImage: "photo.on.rectangle")
                }

                Button("Refresh Metadata", systemImage: "arrow.clockwise", action: onRefreshMetadata)
                    .disabled(!canRefreshMetadata || conversionInProgress)

                #if !os(macOS)
                    // The Mac tracking card has a Categories row instead.
                    EntryCategoriesSubmenu(entry: entry) {
                        newCategoryPrompt = .init(purpose: .create(memberCount: 0))
                    }
                #endif

                if showsConvertAction {
                    Button {
                        Task { await onConvert() }
                    } label: {
                        Label(convertMenuTitle(), systemImage: "arrow.triangle.2.circlepath")
                    }
                    .disabled(conversionInProgress)
                }

                Divider()

                Button(
                    dropActionTitle,
                    systemImage: dropActionSystemImage,
                    role: dropActionIsDestructive ? .destructive : nil,
                    action: onToggleDroppedStatus
                )
                .tint(dropActionIsDestructive ? .red : .primary)
            } label: {
                PopupActionButtonLabel(systemImage: "ellipsis")
            }
            .popupActionButtonChrome()
            .menuIndicator(isCompact ? .hidden : .automatic)
            .macHelp(Text("More"))

            Spacer(minLength: 0)
        }
        .sheet(item: $editingReminder) { subscription in
            #if os(macOS)
                MacAiringReminderTimingSheet(
                    subscription: subscription,
                    defaultTiming: AiringReminderCoordinator.shared.snapshot.defaultTiming
                )
            #else
                AiringReminderTimingSheet(
                    subscription: subscription,
                    defaultTiming: AiringReminderCoordinator.shared.snapshot.defaultTiming
                )
            #endif
        }
        .entryNewCategoryPrompt($newCategoryPrompt) { entry }
    }
}

extension View {
    /// Mirrors this view under iPhone Duo's vertical bar, as Apple recommends for hero imagery;
    /// it has no effect where the system never places a vertical bar.
    fileprivate func verticalBarBackgroundExtension() -> some View {
        modifier(VerticalBarBackgroundExtension())
    }
}

fileprivate struct VerticalBarBackgroundExtension: ViewModifier {
    @Environment(\.self) private var environment

    func body(content: Content) -> some View {
        #if os(macOS)
            content
        #else
            if #available(iOS 27.1, *) {
                content.backgroundExtensionEffect(isEnabled: environment.toolbarVerticalEdge != nil)
            } else {
                content
            }
        #endif
    }
}
