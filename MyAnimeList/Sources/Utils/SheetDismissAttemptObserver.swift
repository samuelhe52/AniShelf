//
//  SheetDismissAttemptObserver.swift
//  AniShelf
//
//  Created by Claude Code on behalf of Samuel He on 2026/12/1.
//

#if os(iOS)
    import ObjectiveC
    import SwiftUI
    import UIKit

    extension View {
        /// Calls `action` when the person swipes down the enclosing sheet while its interactive
        /// dismissal is disabled. SwiftUI has no callback for that attempt.
        func onSheetDismissAttempt(_ action: @escaping () -> Void) -> some View {
            background(SheetDismissAttemptObserver(action: action))
        }
    }

    fileprivate struct SheetDismissAttemptObserver: UIViewControllerRepresentable {
        let action: () -> Void

        func makeUIViewController(context: Context) -> SheetDismissAttemptObserverController {
            SheetDismissAttemptObserverController()
        }

        func updateUIViewController(_ controller: SheetDismissAttemptObserverController, context: Context) {
            controller.action = action
            controller.installIfPresented()
        }
    }

    final class SheetDismissAttemptObserverController: UIViewController {
        var action: (() -> Void)?

        override func viewDidLoad() {
            super.viewDidLoad()
            view.isUserInteractionEnabled = false
            view.backgroundColor = .clear
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            installIfPresented()
        }

        /// Wraps the presenting sheet's delegate; does nothing when no sheet encloses this view.
        func installIfPresented() {
            var root: UIViewController = self
            while let parent = root.parent { root = parent }
            guard root.presentingViewController?.presentedViewController === root,
                let presentationController = root.presentationController
            else { return }
            let proxy = SheetDismissAttemptDelegateProxy.install(on: presentationController)
            proxy.onAttempt = { [weak self] in self?.action?() }
        }
    }

    /// Forwards every delegate call to SwiftUI's own delegate and reports dismiss attempts.
    ///
    /// The proxy is retained by the presentation controller, so SwiftUI's delegate keeps
    /// receiving calls after the observing view goes away.
    fileprivate final class SheetDismissAttemptDelegateProxy: NSObject, UISheetPresentationControllerDelegate {
        private static var associationKey: UInt8 = 0

        // UIKit queries `responds(to:)` and forwarding from the main thread only.
        nonisolated(unsafe) weak var original: UIAdaptivePresentationControllerDelegate?
        var onAttempt: (() -> Void)?

        static func install(on presentationController: UIPresentationController) -> SheetDismissAttemptDelegateProxy {
            let existing =
                objc_getAssociatedObject(presentationController, &associationKey) as? SheetDismissAttemptDelegateProxy
            let proxy = existing ?? SheetDismissAttemptDelegateProxy()
            if presentationController.delegate !== proxy {
                // SwiftUI may have set a new delegate since the last install.
                proxy.original = presentationController.delegate
                presentationController.delegate = proxy
            }
            objc_setAssociatedObject(
                presentationController, &associationKey, proxy, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            return proxy
        }

        func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
            original?.presentationControllerDidAttemptToDismiss?(presentationController)
            onAttempt?()
        }

        override func responds(to selector: Selector!) -> Bool {
            super.responds(to: selector) || (original?.responds(to: selector) ?? false)
        }

        override func forwardingTarget(for selector: Selector!) -> Any? {
            original?.responds(to: selector) == true ? original : super.forwardingTarget(for: selector)
        }
    }
#endif
