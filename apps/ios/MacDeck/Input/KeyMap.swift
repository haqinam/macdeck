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
