//
//  ExpansionAppearance.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/19.
//

#if os(iOS)
    import SwiftUI
    import UIKit

    /// Retire the inspector page only after UIKit has finished zooming from it.
    ///
    /// SwiftUI's cover `onAppear` runs before the source snapshot, leaving a blank
    /// inspector in the zoom. The inspector's `onDisappear` need not run at all,
    /// leaving two pages presenting the same session's sheets and prompts.
    struct ExpansionAppearance: UIViewControllerRepresentable {
        let didAppear: () -> Void

        func makeUIViewController(context: Context) -> Controller { Controller() }

        func updateUIViewController(_ controller: Controller, context: Context) {
            controller.didAppear = didAppear
        }

        final class Controller: UIViewController {
            var didAppear: (() -> Void)?

            override func viewDidAppear(_ animated: Bool) {
                super.viewDidAppear(animated)
                didAppear?()
            }
        }
    }
#endif
