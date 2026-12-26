import SwiftUI
import UIKit

/// Receives typing: from a hardware keyboard always, and from the system keyboard when it is shown.
struct KeyCapture: UIViewRepresentable {
    let session: MacSession
    @Binding var showsKeyboard: Bool

    func makeUIView(context: Context) -> KeyCaptureView {
        let view = KeyCaptureView()
        view.session = session
        view.onDismiss = { showsKeyboard = false }
        return view
    }

    func updateUIView(_ view: KeyCaptureView, context: Context) {
        view.showsKeyboard = showsKeyboard
    }
}

final class KeyCaptureView: UIView, UIKeyInput {
    weak var session: MacSession?
    var onDismiss: (() -> Void)?
    var showsKeyboard = false {
        didSet {
            guard showsKeyboard != oldValue else { return }
            becomeFirstResponder()
            reloadInputViews()
        }
    }

    private let noKeyboard = UIView()
    private var repeats: [String: Timer] = [:]

    // Staying first responder with an empty input view keeps hardware keys coming without an on-screen keyboard.
    override var canBecomeFirstResponder: Bool { true }
    override var inputView: UIView? { showsKeyboard ? nil : noKeyboard }
    override var editingInteractionConfiguration: UIEditingInteractionConfiguration { .none }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        inputAssistantItem.leadingBarButtonGroups = []
        inputAssistantItem.trailingBarButtonGroups = []
        if window != nil { becomeFirstResponder() } else { stopRepeating() }
    }

    override func resignFirstResponder() -> Bool {
        stopRepeating()
        if showsKeyboard { DispatchQueue.main.async { self.onDismiss?() } }
        return super.resignFirstResponder()
    }

    // MARK: UIKeyInput

    var hasText: Bool { true }
    var autocorrectionType: UITextAutocorrectionType = .no
    var autocapitalizationType: UITextAutocapitalizationType = .none
    var smartQuotesType: UITextSmartQuotesType = .no
    var smartDashesType: UITextSmartDashesType = .no
    var spellCheckingType: UITextSpellCheckingType = .no
    var keyboardAppearance: UIKeyboardAppearance = .dark

    func insertText(_ text: String) { session?.type(text) }
    func deleteBackward() { session?.tapKey("Backspace") }

    // MARK: Hardware keys

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let unhandled = presses.filter { !handle($0, isDown: true) }
        if !unhandled.isEmpty { super.pressesBegan(unhandled, with: event) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let unhandled = presses.filter { !handle($0, isDown: false) }
        if !unhandled.isEmpty { super.pressesEnded(unhandled, with: event) }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        presses.forEach { _ = handle($0, isDown: false) }
        super.pressesCancelled(presses, with: event)
    }

    private func handle(_ press: UIPress, isDown: Bool) -> Bool {
        guard let key = press.key, let code = KeyMap.code(for: key.keyCode) else { return false }
        let modifiers = Modifier.set(from: key.modifierFlags)
        session?.hardwareKey(code, isDown: isDown, modifiers: modifiers)
        repeats.removeValue(forKey: code)?.invalidate()
        if isDown, !code.hasPrefix("Meta"), !code.hasPrefix("Shift"), !code.hasPrefix("Alt"), !code.hasPrefix("Control"), code != "CapsLock" {
            startRepeating(code, modifiers: modifiers)
        }
        return true
    }

    private func startRepeating(_ code: String, modifiers: Set<Modifier>) {
        repeats[code] = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.repeats[code] != nil else { return }
                self.repeats[code] = Timer.scheduledTimer(withTimeInterval: 0.035, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.session?.hardwareKey(code, isDown: true, modifiers: modifiers) }
                }
            }
        }
    }

    private func stopRepeating() {
        repeats.values.forEach { $0.invalidate() }
        repeats = [:]
    }
}
