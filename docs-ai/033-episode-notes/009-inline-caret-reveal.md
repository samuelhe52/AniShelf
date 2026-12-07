# 033.009 — Inline note caret reveal

## Context

On iPhone, tapping the inline notes editor near the bottom of the entry detail sheet
opened the keyboard over the caret, and the page did not scroll. The maintainer
reported it with a screen recording.

The iOS editor bridges a `UITextView` ([002](002-unified-placeholder-editor.md)).
Its code notes that SwiftUI focus does not reach the bridged view. Nothing in the
repository asked the detail `ScrollView` to reveal it, and `UITextView` scrolls only
its own content. Inference: SwiftUI's reveal-on-focus does not apply to a
`UIViewRepresentable` text view, so nothing moved the page. This was not confirmed
against SwiftUI internals.

## Change

- `PlaceholderTextEditor` gained an optional `onCaretChange` callback, used only by
  the inline notes editor. On iOS the coordinator reports the collapsed caret rect
  in the editor's own coordinates after `textViewDidBeginEditing`,
  `textViewDidChangeSelection`, and `keyboardDidChangeFrameNotification`. Each
  report waits one main-queue turn, so it follows the text view's own scroll to the
  selection, and the rect is clamped to the visible bounds. A non-collapsed
  selection or the end of editing reports `nil`.
- `EntryNotesSection` wraps the iOS editor in `EntryNotesCaretRevealingEditor`. The
  wrapper overlays an invisible marker at the caret, 12pt taller on each side, with
  id `EntryDetailScrollTarget.notesCaret`. The id sits on the fixed-size marker,
  before the padding that positions it. Applied after the padding, the target
  would span from the editor's top edge to the caret. On each report it calls
  `entryDetailReveal`, an environment action that `EntryDetailView` builds from its
  existing `ScrollViewProxy`. The action runs `scrollTo(.notesCaret)` with a nil
  anchor, which scrolls the least amount that shows the marker.
- Only caret, selection, and keyboard-frame reports trigger a reveal. The wrapper
  does not observe scroll geometry, so a manual scroll is kept until the next
  keystroke or selection change. Each scope's editor owns its marker state, so the
  outgoing editor's `nil` cannot clear the incoming one's caret during a keyboard
  handoff between scopes.

Rejected alternatives:

- **Comparing the caret with a keyboard-adjusted viewport** from `ScrollGeometry`
  or global coordinates, then scrolling `ScrollPosition` by hand. This would need
  conversion between UIKit and SwiftUI coordinate spaces inside a sheet. It would
  also need a geometry observer that could fight manual or animated scrolling. A
  nil-anchor reveal already respects the keyboard safe area (see Validation), so
  this was unnecessary.
- **Revealing the whole notes box.** iPhone supports landscape, where the space
  above the keyboard is smaller than the 180pt editor.

Open: [002](002-unified-placeholder-editor.md) records that the original
`TextEditor` scrolling problem was never characterized. This change brings back
editor-driven outer-page scrolling, which may resemble it. None of the checks below
showed instability, but they cannot rule out an untested symptom.

## Validation (2026-12-01 to 2026-12-02)

- `make build` and `make build-mac` succeeded. `swift format lint` reported nothing
  on the touched files.
- These runtime checks used `make run-sim` on the booted iPhone 18 Pro simulator
  (iOS 27.2, Japanese UI), driven by sim-use, with screenshots read back. Each one
  was observed:
  - **Tap near the bottom:** the editor's top moved from y 623 to 486, and the empty
    first line sat just above the keyboard.
  - **Paste four lines:** the page followed the caret.
  - **Manual scroll with the keyboard up:** the page stayed put.
  - **Next keystroke:** the page scrolled the least amount, bringing the caret back
    below the top chrome.
  - **Overflowing text:** the editor scrolled internally, and the page did not move.
  - **Swipe handoff:** swiping from a short E1 note to a long Overall note, with the
    editor mostly under the keyboard, kept the keyboard up and revealed Overall's
    last-line caret.
  - **Landscape rotation:** after rotating with the keyboard up, the caret sat just
    above the keyboard.
  - **Kana composition:** composing marked text did not jump the page.
- The first pass placed `.id` after the placement padding. A review on
  2026-12-02 flagged that this makes the target span from the editor's top edge
  to the caret.
  - **Reproduced:** with that build, the editor's top above the viewport, and its
    caret visible, pasting one character moved the page 81pt to show the editor's
    top edge.
  - **Fix:** the id moved onto the marker. Temporary logging confirmed a 2 × 48pt
    target at the caret.
  - **After the fix:** the same setup did not move the page in five tries: three
    pastes, a kana keystroke with its commit, and a keyboard switch. The original
    tap-near-the-bottom case passed again on the clean rebuild.
  - **Handoff and landscape:** both checks were repeated and passed on the final
    clean build.
    - Swiping from E1 to Overall while only the editor's top 53pt showed above
      the keyboard kept the keyboard up. The editor's top moved from y 493 to
      343, and Overall's last-line caret sat just above the keyboard.
    - After rotating to landscape with the keyboard up, the caret sat about
      23pt above the keyboard.
    - The isolated jump described under Open did not recur in this pass.
- **Not run:** a control build without the change (the symptom comes from the
  maintainer's report), a physical device, iPad, accessibility text sizes, and a
  hardware keyboard.

Open: in one run after the fix, a paste with the caret visible still moved the
page about 54pt, to the position that shows the editor's top edge. That run's
keyboard suggestions also switched from English to Japanese. It did not recur in
the five logged attempts above, including a keyboard switch, and the cause is
unknown. One unverified hypothesis is that UIKit or SwiftUI scrolls the
first-responder text view into view when the keyboard frame changes.

## Refs

- `MyAnimeList/Sources/Views/Gadgets/PlaceholderTextEditor.swift`
- `MyAnimeList/Sources/Views/Library/EntryDetail/EntryNotesSection.swift`
- `MyAnimeList/Sources/Views/Library/EntryDetail/EntryDetailSupport.swift`
- `MyAnimeList/Sources/Views/Library/EntryDetail/EntryDetailView.swift`
- Uncommitted as of this record.
