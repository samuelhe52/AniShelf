//
//  PlaceholderTextEditor.swift
//  MyAnimeList
//
//  Created by Samuel He on 2025/6/16.
//

import SwiftUI

#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

/// A multiline editor that shows a placeholder while empty.
///
/// iOS bridges a `UITextView`, since SwiftUI's `TextEditor` destabilized scrolling of the
/// entry detail page around it; macOS uses `TextEditor`.
struct PlaceholderTextEditor: View {
    @Binding var text: String
    var placeholder: LocalizedStringResource
    /// Monospaced, without autocorrection or capitalization, for structured input such as IDs.
    var isLiteralInput = false
    /// Focuses the editor when it appears.
    var autofocus = false
    /// Optional touch navigation on iOS; leading is a left swipe, trailing a right swipe.
    ///
    /// The flag reports whether the editor had the keyboard when swiped.
    var onHorizontalSwipe: ((HorizontalEdge, _ wasEditing: Bool) -> Void)? = nil
    /// Optional on iOS: the insertion point while editing, in the editor's own coordinates and
    /// kept within its visible bounds, or `nil` when the editor has no collapsed selection.
    ///
    /// Reported after selection changes and keyboard frame changes, so the host can reveal it.
    var onCaretChange: ((CGRect?) -> Void)? = nil

    var body: some View {
        #if os(macOS)
            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text(placeholder)
                        .foregroundStyle(.tertiary)
                        // Lines up with the caret: NSTextView has no top inset and 5pt line padding.
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $text)
                    .modifier(AutofocusModifier(isEnabled: autofocus))
            }
            .scrollContentBackground(.hidden)
            .font(isLiteralInput ? .body.monospaced() : .body)
            .autocorrectionDisabled(isLiteralInput)
        #else
            PlaceholderTextView(
                text: $text,
                placeholder: String(localized: placeholder),
                isLiteralInput: isLiteralInput,
                autofocus: autofocus,
                onHorizontalSwipe: onHorizontalSwipe,
                onCaretChange: onCaretChange
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        #endif
    }
}

#if os(macOS)
    fileprivate struct AutofocusModifier: ViewModifier {
        let isEnabled: Bool
        @FocusState private var isFocused: Bool

        @ViewBuilder
        func body(content: Content) -> some View {
            if isEnabled {
                content
                    .focused($isFocused)
                    .onAppear { isFocused = true }
            } else {
                content
            }
        }
    }
#else
    extension PlaceholderTextEditor {
        /// Ends editing so the keyboard animates away at once.
        ///
        /// SwiftUI focus does not reach the
        /// bridged text view, which otherwise holds the keyboard until it leaves the window.
        static func dismissKeyboard() {
            UIApplication.shared.sendAction(
                #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }
    }

    fileprivate struct PlaceholderTextView: UIViewRepresentable {
        @Binding var text: String
        let placeholder: String
        let isLiteralInput: Bool
        let autofocus: Bool
        let onHorizontalSwipe: ((HorizontalEdge, Bool) -> Void)?
        let onCaretChange: ((CGRect?) -> Void)?

        func makeCoordinator() -> Coordinator {
            Coordinator(text: $text)
        }

        func makeUIView(context: Context) -> PlaceholderUITextView {
            let textView = PlaceholderUITextView()
            textView.delegate = context.coordinator
            textView.backgroundColor = .clear
            textView.font =
                isLiteralInput
                ? UIFontMetrics(forTextStyle: .body).scaledFont(
                    for: .monospacedSystemFont(ofSize: 17, weight: .regular))
                : .preferredFont(forTextStyle: .body)
            textView.adjustsFontForContentSizeCategory = true
            textView.textColor = .label
            textView.textContainerInset = UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)
            textView.textContainer.lineFragmentPadding = 4
            if isLiteralInput {
                textView.autocorrectionType = .no
                textView.autocapitalizationType = .none
                textView.spellCheckingType = .no
                textView.smartQuotesType = .no
                textView.smartDashesType = .no
            }
            textView.text = text
            textView.focusesOnWindow = autofocus
            if onHorizontalSwipe != nil {
                for direction: UISwipeGestureRecognizer.Direction in [.left, .right] {
                    let swipe = UISwipeGestureRecognizer(
                        target: context.coordinator, action: #selector(Coordinator.swipe(_:)))
                    swipe.direction = direction
                    swipe.delegate = context.coordinator
                    textView.addGestureRecognizer(swipe)
                }
            }
            context.coordinator.onHorizontalSwipe = onHorizontalSwipe
            context.coordinator.lastSyncedText = text
            context.coordinator.textView = textView
            context.coordinator.onCaretChange = onCaretChange
            return textView
        }

        func updateUIView(_ textView: PlaceholderUITextView, context: Context) {
            let coordinator = context.coordinator
            coordinator.text = $text
            coordinator.onHorizontalSwipe = onHorizontalSwipe
            coordinator.onCaretChange = onCaretChange
            textView.placeholder = placeholder
            // Apply only changes made outside the editor. The model can reject a keystroke (a
            // whitespace-only episode note stays empty), and echoing that back would erase it.
            guard text != coordinator.lastSyncedText, textView.markedTextRange == nil else { return }
            coordinator.lastSyncedText = text
            if textView.text != text {
                textView.text = text
            }
        }

        final class Coordinator: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate {
            var text: Binding<String>
            var onHorizontalSwipe: ((HorizontalEdge, Bool) -> Void)?
            /// The binding's value as of the last update, to tell outside changes from typing.
            var lastSyncedText = ""
            weak var textView: UITextView?
            var onCaretChange: ((CGRect?) -> Void)? {
                didSet { observesKeyboard = onCaretChange != nil }
            }
            private var isCaretReportPending = false

            init(text: Binding<String>) {
                self.text = text
            }

            func textViewDidChange(_ textView: UITextView) {
                (textView as? PlaceholderUITextView)?.updatePlaceholderVisibility()
                text.wrappedValue = textView.text
            }

            func textViewDidBeginEditing(_ textView: UITextView) {
                scheduleCaretReport()
            }

            func textViewDidChangeSelection(_ textView: UITextView) {
                scheduleCaretReport()
            }

            func textViewDidEndEditing(_ textView: UITextView) {
                onCaretChange?(nil)
            }

            // MARK: Caret

            /// The keyboard's final frame is the first point where the host's viewport excludes it.
            private var observesKeyboard = false {
                didSet {
                    guard observesKeyboard != oldValue else { return }
                    let center = NotificationCenter.default
                    let name = UIResponder.keyboardDidChangeFrameNotification
                    if observesKeyboard {
                        center.addObserver(self, selector: #selector(keyboardDidChangeFrame), name: name, object: nil)
                    } else {
                        center.removeObserver(self, name: name, object: nil)
                    }
                }
            }

            @objc private func keyboardDidChangeFrame(_ notification: Notification) {
                scheduleCaretReport()
            }

            /// Waits a turn so the report follows the text view's own scroll to the selection.
            private func scheduleCaretReport() {
                guard onCaretChange != nil, !isCaretReportPending, textView?.isFirstResponder == true else {
                    return
                }
                isCaretReportPending = true
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    isCaretReportPending = false
                    guard let textView, textView.isFirstResponder else { return }
                    onCaretChange?(Self.visibleCaretRect(in: textView))
                }
            }

            private static func visibleCaretRect(in textView: UITextView) -> CGRect? {
                guard let range = textView.selectedTextRange, range.isEmpty else { return nil }
                let caret = textView.caretRect(for: range.start)
                let bounds = textView.bounds
                guard !caret.isNull, !caret.isInfinite, bounds.height > 0 else { return nil }
                // The text view scrolls its own content; past its edges the caret lands at that edge.
                let height = min(caret.height, bounds.height)
                let y = min(max(caret.minY, bounds.minY), bounds.maxY - height)
                return CGRect(x: caret.minX - bounds.minX, y: y - bounds.minY, width: caret.width, height: height)
            }

            func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
                guard onHorizontalSwipe != nil, let textView = gestureRecognizer.view as? UITextView else {
                    return false
                }
                // Leave IME composition and selection-handle drags to the text editor.
                return textView.markedTextRange == nil && textView.selectedRange.length == 0
            }

            func gestureRecognizer(
                _ gestureRecognizer: UIGestureRecognizer,
                shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
            ) -> Bool {
                // The text view's scrolling pan otherwise recognizes before a swipe can finish.
                otherGestureRecognizer === (gestureRecognizer.view as? UITextView)?.panGestureRecognizer
            }

            @objc func swipe(_ gesture: UISwipeGestureRecognizer) {
                guard gesture.state == .ended else { return }
                let wasEditing = gesture.view?.isFirstResponder ?? false
                onHorizontalSwipe?(gesture.direction == .left ? .leading : .trailing, wasEditing)
            }
        }
    }

    fileprivate final class PlaceholderUITextView: UITextView {
        private let placeholderLabel = UILabel()
        var focusesOnWindow = false

        var placeholder = "" {
            didSet {
                guard placeholder != oldValue else { return }
                placeholderLabel.text = placeholder
                setNeedsLayout()
            }
        }

        override var font: UIFont? {
            didSet {
                placeholderLabel.font = font
                setNeedsLayout()
            }
        }

        override var text: String! {
            didSet { updatePlaceholderVisibility() }
        }

        init() {
            super.init(frame: .zero, textContainer: nil)
            placeholderLabel.numberOfLines = 0
            placeholderLabel.textColor = .tertiaryLabel
            placeholderLabel.adjustsFontForContentSizeCategory = true
            placeholderLabel.isAccessibilityElement = false
            addSubview(placeholderLabel)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        func updatePlaceholderVisibility() {
            placeholderLabel.isHidden = !text.isEmpty
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard focusesOnWindow, window != nil else { return }
            focusesOnWindow = false
            becomeFirstResponder()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            // Lines up with the caret: the text container's inset plus its line padding.
            let padding = textContainer.lineFragmentPadding
            let x = textContainerInset.left + padding
            let width = max(bounds.width - x - textContainerInset.right - padding, 0)
            let height = placeholderLabel.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
            placeholderLabel.frame = CGRect(x: x, y: textContainerInset.top, width: width, height: height)
        }
    }
#endif
