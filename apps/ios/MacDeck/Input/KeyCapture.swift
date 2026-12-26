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
    private var held: Set<String> = []
    private var repeating: (code: String, timer: Timer)?
    private var isEditingElsewhere = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(appWillResignActive), name: UIApplication.willResignActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(reclaimKeys), name: UIApplication.didBecomeActiveNotification, object: nil)
        for name in [UITextField.textDidBeginEditingNotification, UITextView.textDidBeginEditingNotification] {
            center.addObserver(self, selector: #selector(editingBegan), name: name, object: nil)
        }
        for name in [UITextField.textDidEndEditingNotification, UITextView.textDidEndEditingNotification] {
            center.addObserver(self, selector: #selector(editingEnded), name: name, object: nil)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used with storyboards") }

    /// ⌘Tab leaves the app without ever reporting that ⌘ came up.
    @objc private func appWillResignActive() { releaseHeldKeys() }
    @objc private func editingBegan() { isEditingElsewhere = true }

    @objc private func editingEnded() {
        isEditingElsewhere = false
        reclaimKeys()
    }

    /// Another field, such as a search, takes the keyboard and doesn't give it back.
    @objc private func reclaimKeys() {
        // Waits a turn, because focus may be moving on to another field.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window != nil, !self.isEditingElsewhere, !self.isFirstResponder else { return }
            self.becomeFirstResponder()
        }
    }

    // Staying first responder with an empty input view keeps hardware keys coming without an on-screen keyboard.
    override var canBecomeFirstResponder: Bool { true }
    override var inputView: UIView? { showsKeyboard ? nil : noKeyboard }
    override var editingInteractionConfiguration: UIEditingInteractionConfiguration { .none }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        inputAssistantItem.leadingBarButtonGroups = []
        inputAssistantItem.trailingBarButtonGroups = []
        if window != nil { becomeFirstResponder() } else { releaseHeldKeys() }
    }

    override func resignFirstResponder() -> Bool {
        releaseHeldKeys()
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
        guard code != "CapsLock" else { return true }
        let modifiers = KeyMap.modifiers(for: code, flags: key.modifierFlags)
        guard isDown else {
            letGo(of: code, modifiers: modifiers)
            // A letter's release can go missing while ⌘ is down, so ⌘ coming up ends its shortcut's keys too.
            if code.hasPrefix("Meta") { held.filter { !KeyMap.isModifier($0) }.forEach { letGo(of: $0, modifiers: []) } }
            return true
        }
        held.insert(code)
        session?.hardwareKey(code, isDown: true, modifiers: modifiers)
        // As on any keyboard, only the newest key repeats.
        if !KeyMap.isModifier(code) { startRepeating(code, modifiers: modifiers) }
        return true
    }

    private func letGo(of code: String, modifiers: Set<Modifier>) {
        held.remove(code)
        if repeating?.code == code { stopRepeating() }
        session?.hardwareKey(code, isDown: false, modifiers: modifiers)
    }

    private func releaseHeldKeys() {
        stopRepeating()
        for code in held { letGo(of: code, modifiers: []) }
    }

    private func startRepeating(_ code: String, modifiers: Set<Modifier>) {
        stopRepeating()
        let timer = Timer(fire: Date(timeIntervalSinceNow: 0.4), interval: 0.035, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.session?.hardwareKey(code, isDown: true, modifiers: modifiers) }
        }
        // The common modes keep it going while a finger scrolls something.
        RunLoop.main.add(timer, forMode: .common)
        repeating = (code, timer)
    }

    private func stopRepeating() {
        repeating?.timer.invalidate()
        repeating = nil
    }
}
