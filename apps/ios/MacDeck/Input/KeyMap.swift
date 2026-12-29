import UIKit

enum Modifier: String, CaseIterable, Identifiable {
    case ctrl, opt, cmd, shift, fn
    var id: Self { self }

    var symbol: String {
        switch self {
        case .ctrl: "control"
        case .opt: "option"
        case .cmd: "command"
        case .shift: "shift"
        case .fn: "fn"
        }
    }

    var title: String {
        switch self {
        case .ctrl: "Control"
        case .opt: "Option"
        case .cmd: "Command"
        case .shift: "Shift"
        case .fn: "Function"
        }
    }

    var code: String {
        switch self {
        case .ctrl: "ControlLeft"
        case .opt: "AltLeft"
        case .cmd: "MetaLeft"
        case .shift: "ShiftLeft"
        case .fn: "Fn"
        }
    }

    static func set(from flags: UIKeyModifierFlags) -> Set<Modifier> {
        var result: Set<Modifier> = []
        if flags.contains(.control) { result.insert(.ctrl) }
        if flags.contains(.alternate) { result.insert(.opt) }
        if flags.contains(.command) { result.insert(.cmd) }
        if flags.contains(.shift) { result.insert(.shift) }
        return result
    }
}

/// Names of physical keys, as the Mac expects them. They follow the web's KeyboardEvent codes.
enum KeyMap {
    private static let shifted: [Character: Character] = [
        "!": "1", "@": "2", "#": "3", "$": "4", "%": "5", "^": "6", "&": "7", "*": "8", "(": "9", ")": "0",
        "_": "-", "+": "=", "{": "[", "}": "]", "|": "\\", ":": ";", "\"": "'", "<": ",", ">": ".", "?": "/", "~": "`"
    ]
    private static let punctuation: [Character: String] = [
        "-": "Minus", "=": "Equal", "[": "BracketLeft", "]": "BracketRight", "\\": "Backslash", ";": "Semicolon",
        "'": "Quote", ",": "Comma", ".": "Period", "/": "Slash", "`": "Backquote",
        " ": "Space", "\n": "Enter", "\t": "Tab"
    ]

    /// The key that types a character on a US keyboard.
    static func key(for text: String) -> (code: String, needsShift: Bool)? {
        guard text.count == 1, let character = text.first else { return nil }
        if let base = shifted[character], let key = key(for: String(base)) { return (key.code, true) }
        if let code = punctuation[character] { return (code, false) }
        guard character.isASCII else { return nil }
        if character.isNumber { return ("Digit\(character)", false) }
        if character.isLetter { return ("Key\(character.uppercased())", character.isUppercase) }
        return nil
    }

    /// What a key types on a US keyboard, or nil for one that types nothing.
    static func text(for code: String, isShifted: Bool) -> String? {
        let plain: Character
        if code.hasPrefix("Key"), let letter = code.last {
            return isShifted ? String(letter) : letter.lowercased()
        } else if code.hasPrefix("Digit"), let digit = code.last {
            plain = digit
        } else if let sign = punctuation.first(where: { $0.value == code && !$0.key.isNewline })?.key {
            plain = sign
        } else {
            return nil
        }
        return String(isShifted ? shifted.first { $0.value == plain }?.key ?? plain : plain)
    }

    enum Stroke: Equatable {
        case key(String)
        case text(String)
    }

    /// Dictation can deliver several lines at once. Return and Tab have to be real key presses to work everywhere.
    static func strokes(for text: String) -> [Stroke] {
        var strokes: [Stroke] = []
        var run = ""
        for character in text {
            guard character.isNewline || character == "\t" else {
                run.append(character)
                continue
            }
            if !run.isEmpty { strokes.append(.text(run)) }
            run = ""
            strokes.append(.key(character == "\t" ? "Tab" : "Enter"))
        }
        if !run.isEmpty { strokes.append(.text(run)) }
        return strokes
    }

    /// The modifiers to send with a key. Caps Lock is applied here, because pressing it remotely doesn't turn it on.
    static func modifiers(for code: String, flags: UIKeyModifierFlags) -> Set<Modifier> {
        var result = Modifier.set(from: flags)
        if flags.contains(.alphaShift), code.hasPrefix("Key"), !result.contains(.cmd), !result.contains(.ctrl) {
            result.insert(.shift)
        }
        return result
    }

    static func isModifier(_ code: String) -> Bool {
        ["Meta", "Shift", "Alt", "Control"].contains { code.hasPrefix($0) }
    }

    static func code(for usage: UIKeyboardHIDUsage) -> String? {
        let raw = usage.rawValue
        switch raw {
        case 0x04...0x1D: return "Key" + String(UnicodeScalar(UInt8(65 + raw - 0x04)))
        case 0x1E...0x26: return "Digit\(raw - 0x1E + 1)"
        case 0x27: return "Digit0"
        case 0x3A...0x45: return "F\(raw - 0x3A + 1)"
        default: return others[usage]
        }
    }

    private static let others: [UIKeyboardHIDUsage: String] = [
        .keyboardReturnOrEnter: "Enter", .keyboardEscape: "Escape", .keyboardDeleteOrBackspace: "Backspace",
        .keyboardTab: "Tab", .keyboardSpacebar: "Space", .keyboardHyphen: "Minus", .keyboardEqualSign: "Equal",
        .keyboardOpenBracket: "BracketLeft", .keyboardCloseBracket: "BracketRight", .keyboardBackslash: "Backslash",
        .keyboardSemicolon: "Semicolon", .keyboardQuote: "Quote", .keyboardGraveAccentAndTilde: "Backquote",
        .keyboardComma: "Comma", .keyboardPeriod: "Period", .keyboardSlash: "Slash", .keyboardCapsLock: "CapsLock",
        .keyboardDeleteForward: "Delete", .keyboardHome: "Home", .keyboardEnd: "End",
        .keyboardPageUp: "PageUp", .keyboardPageDown: "PageDown", .keyboardRightArrow: "ArrowRight",
        .keyboardLeftArrow: "ArrowLeft", .keyboardDownArrow: "ArrowDown", .keyboardUpArrow: "ArrowUp",
        .keypadEnter: "NumpadEnter", .keyboardLeftControl: "ControlLeft", .keyboardLeftShift: "ShiftLeft",
        .keyboardLeftAlt: "AltLeft", .keyboardLeftGUI: "MetaLeft", .keyboardRightControl: "ControlRight",
        .keyboardRightShift: "ShiftRight", .keyboardRightAlt: "AltRight", .keyboardRightGUI: "MetaRight"
    ]
}
