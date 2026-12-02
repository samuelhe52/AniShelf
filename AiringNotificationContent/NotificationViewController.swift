//
//  NotificationViewController.swift
//  AiringNotificationContent
//

import Combine
import SwiftUI
import UIKit
import UserNotifications
import UserNotificationsUI

final class NotificationViewController: UIViewController, UNNotificationContentExtension {
    private var hostingController: UIHostingController<AiringNotificationContentView>?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
    }

    func didReceive(_ notification: UNNotification) {
        hostingController?.willMove(toParent: nil)
        hostingController?.view.removeFromSuperview()
        hostingController?.removeFromParent()

        let payload = AiringNotificationCardPayload(notification: notification)
        let host = UIHostingController(rootView: AiringNotificationContentView(payload: payload))
        host.view.backgroundColor = .clear
        addChild(host)
        view.addSubview(host.view)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        host.didMove(toParent: self)
        hostingController = host

        let width = view.bounds.width > 0 ? view.bounds.width : 390
        let fitting = host.sizeThatFits(
            in: CGSize(width: width, height: UIView.layoutFittingCompressedSize.height)
        )
        preferredContentSize = CGSize(
            width: width,
            height: min(max(fitting.height, 240), 520)
        )
    }
}

// MARK: - Card

private struct AiringNotificationCardPayload {
    let seriesTitle: String
    let episodeTitle: String?
    let overview: String?
    let stillPath: String?
    let subtitle: String

    init(notification: UNNotification) {
        let content = notification.request.content
        let info = content.userInfo
        seriesTitle = content.title
        subtitle = content.subtitle
        episodeTitle = (info[AiringNotificationPayloadKey.episodeTitle] as? String)
            .flatMap { $0.isEmpty ? nil : $0 }
        overview = (info[AiringNotificationPayloadKey.overview] as? String)
            .flatMap { $0.isEmpty ? nil : $0 }
        stillPath = (info[AiringNotificationPayloadKey.stillPath] as? String)
            .flatMap { $0.isEmpty ? nil : $0 }
    }

    var imageURL: URL? {
        guard let stillPath, !stillPath.isEmpty else { return nil }
        if stillPath.hasPrefix("http") { return URL(string: stillPath) }
        return URL(string: "https://image.tmdb.org/t/p/w780\(stillPath)")
    }
}

private final class AiringNotificationImageLoader: ObservableObject {
    @Published private(set) var image: UIImage?
    private var task: Task<Void, Never>?

    func load(_ url: URL?) {
        task?.cancel()
        image = nil
        guard let url else { return }
        task = Task {
            guard
                let (data, _) = try? await URLSession.shared.data(from: url),
                let image = UIImage(data: data)
            else { return }
            guard !Task.isCancelled else { return }
            self.image = image
        }
    }
}

private struct AiringNotificationContentView: View {
    let payload: AiringNotificationCardPayload
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @StateObject private var imageLoader = AiringNotificationImageLoader()

    private var usesWideLayout: Bool {
        horizontalSizeClass == .regular || UIDevice.current.userInterfaceIdiom == .pad
    }

    var body: some View {
        Group {
            if usesWideLayout {
                wideBody
            } else {
                compactBody
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var compactBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            hero
                .frame(maxWidth: .infinity)
            cardText(overviewLineLimit: 12)
                .padding(14)
        }
    }

    private var wideBody: some View {
        HStack(alignment: .top, spacing: 14) {
            hero
                .frame(width: 240)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            cardText(overviewLineLimit: 7)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
    }

    private func cardText(overviewLineLimit: Int) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(payload.episodeTitle ?? payload.seriesTitle)
                .font(.title3.weight(.bold))
                .lineLimit(3)

            if payload.episodeTitle != nil {
                Text(payload.seriesTitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            if !payload.subtitle.isEmpty {
                Text(payload.subtitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            if let overview = payload.overview {
                Divider().padding(.vertical, 2)
                Text(overview)
                    .font(.body)
                    .lineLimit(overviewLineLimit)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var hero: some View {
        Color.clear
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .overlay {
                ZStack(alignment: .bottomLeading) {
                    if let image = imageLoader.image {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        placeholder
                    }
                }
            }
            .clipped()
            .task(id: payload.imageURL) {
                imageLoader.load(payload.imageURL)
            }
            .overlay(alignment: .bottomLeading) {
                LinearGradient(
                    colors: [.clear, .black.opacity(0.55)],
                    startPoint: .center,
                    endPoint: .bottom
                )
            }
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(
                colors: [Color.accentColor.opacity(0.35), .blue.opacity(0.2)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: "sparkles.tv")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(.white.opacity(0.8))
        }
    }
}

private enum AiringNotificationPayloadKey {
    static let episodeTitle = "episodeTitle"
    static let overview = "overview"
    static let stillPath = "stillPath"
}
