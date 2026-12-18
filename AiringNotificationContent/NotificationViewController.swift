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
        let snapshot = AiringReminderCardSnapshot(payload: content.userInfo)
        let language = snapshot?.language
        let card = AiringNotificationCardView(
            title: content.title,
            fallbackBody: content.body,
            snapshot: snapshot,
            number: AiringReminderPayloadKey.airingNumber(in: content.userInfo),
            airtime: AiringReminderPayloadKey.airtime(in: content.userInfo),
            now: now,
            poster: Self.loadPoster(from: content.attachments.first),
            strings: Self.stringsBundle(for: language),
            locale: Self.locale(for: language)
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

    /// The extension follows the system language, so the card switches to the app's own
    /// per-app language by loading that localization directly. Reminders scheduled before the
    /// payload carried a language keep the system's choice. The catalog gives every string an
    /// explicit English value so the build emits `en.lproj` too; a string without one would show
    /// in the system language when the app is set to English.
    private static func stringsBundle(for language: String?) -> Bundle {
        guard
            let language,
            let path = Bundle.main.path(forResource: language, ofType: "lproj"),
            let bundle = Bundle(path: path)
        else { return .main }
        return bundle
    }

    /// Keeps the person's region and clock settings and swaps only the language.
    private static func locale(for language: String?) -> Locale {
        guard let language else { return .current }
        var components = Locale.Components(locale: .current)
        components.languageComponents = Locale.Language.Components(identifier: language)
        return Locale(components: components)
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
