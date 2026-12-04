//
//  NotificationViewController.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/4.
//

import SwiftUI
import UIKit
import UserNotifications
import UserNotificationsUI

final class NotificationViewController: UIViewController, UNNotificationContentExtension {
    private var host: UIHostingController<AiringNotificationCardView>?

    func didReceive(_ notification: UNNotification) {
        let content = notification.request.content
        let now = Date()
        let card = AiringNotificationCardView(
            title: content.title,
            fallbackBody: content.body,
            snapshot: AiringReminderCardSnapshot(payload: content.userInfo),
            airtime: AiringReminderPayloadKey.airtime(in: content.userInfo),
            now: now,
            poster: Self.loadPoster(from: content.attachments.first)
        )

        if let host {
            host.rootView = card
        } else {
            let host = UIHostingController(rootView: card)
            addChild(host)
            host.view.backgroundColor = .clear
            host.view.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(host.view)
            NSLayoutConstraint.activate([
                host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                host.view.topAnchor.constraint(equalTo: view.topAnchor),
                host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
            ])
            host.didMove(toParent: self)
            self.host = host
        }
        updateContentSize()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateContentSize()
    }

    private func updateContentSize() {
        guard let host, view.bounds.width > 0 else { return }
        let size = host.sizeThatFits(in: CGSize(width: view.bounds.width, height: .greatestFiniteMagnitude))
        let preferredSize = CGSize(width: view.bounds.width, height: ceil(size.height))
        if preferredContentSize != preferredSize {
            preferredContentSize = preferredSize
        }
    }

    private static func loadPoster(from attachment: UNNotificationAttachment?) -> UIImage? {
        guard let url = attachment?.url else { return nil }
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing { url.stopAccessingSecurityScopedResource() }
        }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }
}
