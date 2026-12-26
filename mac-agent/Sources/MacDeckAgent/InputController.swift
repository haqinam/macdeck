import Foundation
import CoreGraphics
import AppKit
import Carbon.HIToolbox

final class InputController {
    private let eventSource: CGEventSource?
    private var leftButtonDown = false
    private var rightButtonDown = false
    private var middleButtonDown = false
    private var heldKeys: Set<String> = []
    private var scrollRemainder = CGPoint.zero
    /// Where we last put the pointer. Reading it back from the system lags behind posted events,
    /// and building the next move on a stale position loses motion.
    private var placed: (point: CGPoint, at: TimeInterval)?

    init() {
        self.eventSource = CGEventSource(stateID: .hidSystemState)
    }

    // MARK: - Display Bounds

    private func displayBounds(for displayIndex: Int) -> CGRect {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        guard count > 0 else { return CGRect(x: 0, y: 0, width: 1920, height: 1080) }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &displays, &count)
        let idx = max(0, min(displayIndex, displays.count - 1))
        return CGDisplayBounds(displays[idx])
    }

    private func currentCursorLocation() -> CGPoint {
        if let placed, ProcessInfo.processInfo.systemUptime - placed.at < 0.2 { return placed.point }
        if let event = CGEvent(source: nil) {
            return event.location
        }
        return .zero
    }

    private func place(_ point: CGPoint) {
        placed = (point, ProcessInfo.processInfo.systemUptime)
    }

    /// Pointer position on a display, normalized to 0...1. Values outside mean it is on another display.
    func cursorPosition(on displayIndex: Int) -> CGPoint {
        let bounds = displayBounds(for: displayIndex)
        let location = currentCursorLocation()
        return CGPoint(x: (location.x - bounds.minX) / bounds.width, y: (location.y - bounds.minY) / bounds.height)
    }

    /// Lets go of everything a client was holding, so a dropped connection can't leave a stuck drag or key.
    func releaseAll() {
        for (name, isDown) in [("left", leftButtonDown), ("right", rightButtonDown), ("middle", middleButtonDown)] where isDown {
            mouseButton(button: name, down: false, normX: nil, normY: nil, displayIndex: 0)
        }
        for code in heldKeys { keyEvent(code: code, down: false, modifiers: []) }
        heldKeys.removeAll()
    }

    // MARK: - Pointer & Trackpad

    /// `confinedTo` keeps the pointer on the display being viewed, which matches what clients predict.
    func mouseMoveRelative(dx: Double, dy: Double, confinedTo displayIndex: Int? = nil) {
        let cur = currentCursorLocation()
        var target = CGPoint(x: cur.x + dx, y: cur.y + dy)
        if let displayIndex {
            let bounds = displayBounds(for: displayIndex)
            target.x = max(bounds.minX, min(bounds.maxX - 1, target.x))
            target.y = max(bounds.minY, min(bounds.maxY - 1, target.y))
        }

        // Clamp within union of all active displays
        let screens = NSScreen.screens
        if !screens.isEmpty {
            let union = screens.reduce(CGRect.null) { acc, screen in
                let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? CGMainDisplayID()
                return acc.union(CGDisplayBounds(id))
            }
            if !union.isNull {
                target.x = max(union.minX, min(union.maxX - 1, target.x))
                target.y = max(union.minY, min(union.maxY - 1, target.y))
            }
        }

        let eventType: CGEventType
        let button: CGMouseButton
        if leftButtonDown {
            eventType = .leftMouseDragged
            button = .left
        } else if rightButtonDown {
            eventType = .rightMouseDragged
            button = .right
        } else if middleButtonDown {
            eventType = .otherMouseDragged
            button = .center
        } else {
            eventType = .mouseMoved
            button = .left
        }

        if let ev = CGEvent(mouseEventSource: eventSource, mouseType: eventType, mouseCursorPosition: target, mouseButton: button) {
            ev.setDoubleValueField(.mouseEventDeltaX, value: dx)
            ev.setDoubleValueField(.mouseEventDeltaY, value: dy)
            ev.post(tap: .cghidEventTap)
            place(target)
        }
    }

    func mouseMoveAbsolute(normX: Double, normY: Double, displayIndex: Int) {
        let bounds = displayBounds(for: displayIndex)
        let cx = bounds.origin.x + max(0, min(1, normX)) * bounds.size.width
        let cy = bounds.origin.y + max(0, min(1, normY)) * bounds.size.height
        let pt = CGPoint(x: cx, y: cy)

        let eventType: CGEventType = leftButtonDown ? .leftMouseDragged : (rightButtonDown ? .rightMouseDragged : .mouseMoved)
        let button: CGMouseButton = rightButtonDown ? .right : .left
        if let ev = CGEvent(mouseEventSource: eventSource, mouseType: eventType, mouseCursorPosition: pt, mouseButton: button) {
            ev.post(tap: .cghidEventTap)
            place(pt)
        }
    }

    func mouseButton(button: String, down: Bool, count: Int = 1, normX: Double?, normY: Double?, displayIndex: Int) {
        let pt: CGPoint
        if let nx = normX, let ny = normY {
            let bounds = displayBounds(for: displayIndex)
            pt = CGPoint(
                x: bounds.origin.x + max(0, min(1, nx)) * bounds.size.width,
                y: bounds.origin.y + max(0, min(1, ny)) * bounds.size.height
            )
        } else {
            pt = currentCursorLocation()
        }

        let (evType, cgButton): (CGEventType, CGMouseButton)
        switch button {
        case "right":
            rightButtonDown = down
            evType = down ? .rightMouseDown : .rightMouseUp
            cgButton = .right
        case "middle":
            middleButtonDown = down
            evType = down ? .otherMouseDown : .otherMouseUp
            cgButton = .center
        default:
            leftButtonDown = down
            evType = down ? .leftMouseDown : .leftMouseUp
            cgButton = .left
        }

        if let ev = CGEvent(mouseEventSource: eventSource, mouseType: evType, mouseCursorPosition: pt, mouseButton: cgButton) {
            ev.setIntegerValueField(.mouseEventClickState, value: Int64(max(1, min(3, count))))
            ev.post(tap: .cghidEventTap)
            place(pt)
        }
    }

    /// `onlyLast` posts just the final click of a multi-click, for clients that already sent the earlier ones.
    func mouseClick(button: String, count: Int, onlyLast: Bool = false, normX: Double?, normY: Double?, displayIndex: Int) {
        let pt: CGPoint
        if let nx = normX, let ny = normY {
            let bounds = displayBounds(for: displayIndex)
            pt = CGPoint(
                x: bounds.origin.x + max(0, min(1, nx)) * bounds.size.width,
                y: bounds.origin.y + max(0, min(1, ny)) * bounds.size.height
            )
        } else {
            pt = currentCursorLocation()
        }

        let (downType, upType, cgButton): (CGEventType, CGEventType, CGMouseButton)
        switch button {
        case "right":
            (downType, upType, cgButton) = (.rightMouseDown, .rightMouseUp, .right)
        case "middle":
            (downType, upType, cgButton) = (.otherMouseDown, .otherMouseUp, .center)
        default:
            (downType, upType, cgButton) = (.leftMouseDown, .leftMouseUp, .left)
        }

        let clicks = max(1, min(3, count))
        place(pt)
        for i in (onlyLast ? clicks : 1)...clicks {
            if let down = CGEvent(mouseEventSource: eventSource, mouseType: downType, mouseCursorPosition: pt, mouseButton: cgButton),
               let up = CGEvent(mouseEventSource: eventSource, mouseType: upType, mouseCursorPosition: pt, mouseButton: cgButton) {
                down.setIntegerValueField(.mouseEventClickState, value: Int64(i))
                up.setIntegerValueField(.mouseEventClickState, value: Int64(i))
                down.post(tap: .cghidEventTap)
                up.post(tap: .cghidEventTap)
            }
        }
    }

    func mouseScroll(dx: Double, dy: Double) {
        // Wheel events are whole pixels. Carry the fraction so slow scrolling stays smooth.
        let totalX = max(-20_000, min(20_000, dx)) + scrollRemainder.x
        let totalY = max(-20_000, min(20_000, dy)) + scrollRemainder.y
        let wheelX = Int32(totalX.rounded(.towardZero))
        let wheelY = Int32(totalY.rounded(.towardZero))
        scrollRemainder = CGPoint(x: totalX - Double(wheelX), y: totalY - Double(wheelY))
        guard wheelX != 0 || wheelY != 0 else { return }
        if let ev = CGEvent(scrollWheelEvent2Source: eventSource, units: .pixel, wheelCount: 2, wheel1: wheelY, wheel2: wheelX, wheel3: 0) {
            ev.post(tap: .cghidEventTap)
        }
    }

    // MARK: - Keyboard

    func keyEvent(code: String, down: Bool, modifiers: [String]) {
        guard let vk = Self.keyCodeMap[code] else { return }
        if down { heldKeys.insert(code) } else { heldKeys.remove(code) }
        if let ev = CGEvent(keyboardEventSource: eventSource, virtualKey: vk, keyDown: down) {
            let flags = Self.modifierFlags(from: modifiers)
            if !flags.isEmpty {
                ev.flags = flags
            }
            ev.post(tap: .cghidEventTap)
        }
    }

    func keyTap(code: String, modifiers: [String]) {
        guard let vk = Self.keyCodeMap[code] else { return }
        let flags = Self.modifierFlags(from: modifiers)
        let modCodes = Self.modifierKeyCodes(from: modifiers)

        for mc in modCodes {
            CGEvent(keyboardEventSource: eventSource, virtualKey: mc, keyDown: true)?.post(tap: .cghidEventTap)
        }
        if let down = CGEvent(keyboardEventSource: eventSource, virtualKey: vk, keyDown: true) {
            down.flags = flags
            down.post(tap: .cghidEventTap)
        }
        if let up = CGEvent(keyboardEventSource: eventSource, virtualKey: vk, keyDown: false) {
            up.flags = flags
            up.post(tap: .cghidEventTap)
        }
        for mc in modCodes.reversed() {
            CGEvent(keyboardEventSource: eventSource, virtualKey: mc, keyDown: false)?.post(tap: .cghidEventTap)
        }
    }

    func typeUnicodeText(_ text: String) {
        // One event per character: splitting a surrogate pair types two broken characters.
        for character in text {
            var units = Array(character.utf16)
            if let down = CGEvent(keyboardEventSource: eventSource, virtualKey: 0, keyDown: true),
               let up = CGEvent(keyboardEventSource: eventSource, virtualKey: 0, keyDown: false) {
                down.keyboardSetUnicodeString(stringLength: units.count, unicodeString: &units)
                up.keyboardSetUnicodeString(stringLength: units.count, unicodeString: &units)
                down.post(tap: .cghidEventTap)
                up.post(tap: .cghidEventTap)
            }
        }
    }

    // MARK: - Gestures & Shortcuts

    func triggerGesture(_ name: String) {
        switch name {
        case "mission_control":
            keyTap(code: "ArrowUp", modifiers: ["ctrl"])
        case "app_expose":
            keyTap(code: "ArrowDown", modifiers: ["ctrl"])
        case "space_left":
            keyTap(code: "ArrowLeft", modifiers: ["ctrl"])
        case "space_right":
            keyTap(code: "ArrowRight", modifiers: ["ctrl"])
        case "launchpad":
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Launchpad.app"))
        case "show_desktop":
            keyTap(code: "F11", modifiers: ["fn"])
        case "zoom_in":
            keyTap(code: "Equal", modifiers: ["cmd"])
        case "zoom_out":
            keyTap(code: "Minus", modifiers: ["cmd"])
        case "smart_zoom":
            keyTap(code: "Digit0", modifiers: ["cmd"])
        default:
            break
        }
    }

    func triggerShortcut(_ name: String) {
        switch name {
        case "spotlight":      keyTap(code: "Space", modifiers: ["cmd"])
        case "app_switcher":   keyTap(code: "Tab", modifiers: ["cmd"])
        case "force_quit":     keyTap(code: "Escape", modifiers: ["cmd", "opt"])
        case "screenshot":     keyTap(code: "Digit4", modifiers: ["cmd", "shift"])
        case "screenshot_ui":  keyTap(code: "Digit5", modifiers: ["cmd", "shift"])
        case "lock_screen":    keyTap(code: "KeyQ", modifiers: ["cmd", "ctrl"])
        case "emoji":          keyTap(code: "Space", modifiers: ["cmd", "ctrl"])
        case "copy":           keyTap(code: "KeyC", modifiers: ["cmd"])
        case "paste":          keyTap(code: "KeyV", modifiers: ["cmd"])
        case "cut":            keyTap(code: "KeyX", modifiers: ["cmd"])
        case "undo":           keyTap(code: "KeyZ", modifiers: ["cmd"])
        case "redo":           keyTap(code: "KeyZ", modifiers: ["cmd", "shift"])
        case "save":           keyTap(code: "KeyS", modifiers: ["cmd"])
        case "find":           keyTap(code: "KeyF", modifiers: ["cmd"])
        case "select_all":     keyTap(code: "KeyA", modifiers: ["cmd"])
        case "new_tab":        keyTap(code: "KeyT", modifiers: ["cmd"])
        case "close_window":   keyTap(code: "KeyW", modifiers: ["cmd"])
        case "quit_app":       keyTap(code: "KeyQ", modifiers: ["cmd"])
        case "refresh":        keyTap(code: "KeyR", modifiers: ["cmd"])
        case "hide_app":       keyTap(code: "KeyH", modifiers: ["cmd"])
        case "minimize":       keyTap(code: "KeyM", modifiers: ["cmd"])
        case "fullscreen":     keyTap(code: "KeyF", modifiers: ["cmd", "ctrl"])
        case "back":           keyTap(code: "BracketLeft", modifiers: ["cmd"])
        case "forward":        keyTap(code: "BracketRight", modifiers: ["cmd"])
        default:
            break
        }
    }

    // MARK: - Media / Hardware System Keys

    func postMediaKey(_ keyType: Int32) {
        func send(down: Bool) {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xa00 : 0xb00)
            let data1 = Int((keyType << 16) | (down ? 0xa00 : 0xb00))
            if let ev = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: flags,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            ) {
                ev.cgEvent?.post(tap: .cghidEventTap)
            }
        }
        send(down: true)
        send(down: false)
    }

    // MARK: - Keycode Tables

    private static func modifierFlags(from list: [String]) -> CGEventFlags {
        var flags: CGEventFlags = []
        for m in list {
            switch m.lowercased() {
            case "cmd", "meta", "command": flags.insert(.maskCommand)
            case "opt", "alt", "option":   flags.insert(.maskAlternate)
            case "ctrl", "control":        flags.insert(.maskControl)
            case "shift":                  flags.insert(.maskShift)
            case "fn":                     flags.insert(.maskSecondaryFn)
            default: break
            }
        }
        return flags
    }

    private static func modifierKeyCodes(from list: [String]) -> [CGKeyCode] {
        var codes: [CGKeyCode] = []
        for m in list {
            switch m.lowercased() {
            case "cmd", "meta", "command": codes.append(CGKeyCode(kVK_Command))
            case "opt", "alt", "option":   codes.append(CGKeyCode(kVK_Option))
            case "ctrl", "control":        codes.append(CGKeyCode(kVK_Control))
            case "shift":                  codes.append(CGKeyCode(kVK_Shift))
            case "fn":                     codes.append(CGKeyCode(kVK_Function))
            default: break
            }
        }
        return codes
    }

    static let keyCodeMap: [String: CGKeyCode] = [
        // Letters
        "KeyA": CGKeyCode(kVK_ANSI_A), "KeyB": CGKeyCode(kVK_ANSI_B), "KeyC": CGKeyCode(kVK_ANSI_C),
        "KeyD": CGKeyCode(kVK_ANSI_D), "KeyE": CGKeyCode(kVK_ANSI_E), "KeyF": CGKeyCode(kVK_ANSI_F),
        "KeyG": CGKeyCode(kVK_ANSI_G), "KeyH": CGKeyCode(kVK_ANSI_H), "KeyI": CGKeyCode(kVK_ANSI_I),
        "KeyJ": CGKeyCode(kVK_ANSI_J), "KeyK": CGKeyCode(kVK_ANSI_K), "KeyL": CGKeyCode(kVK_ANSI_L),
        "KeyM": CGKeyCode(kVK_ANSI_M), "KeyN": CGKeyCode(kVK_ANSI_N), "KeyO": CGKeyCode(kVK_ANSI_O),
        "KeyP": CGKeyCode(kVK_ANSI_P), "KeyQ": CGKeyCode(kVK_ANSI_Q), "KeyR": CGKeyCode(kVK_ANSI_R),
        "KeyS": CGKeyCode(kVK_ANSI_S), "KeyT": CGKeyCode(kVK_ANSI_T), "KeyU": CGKeyCode(kVK_ANSI_U),
        "KeyV": CGKeyCode(kVK_ANSI_V), "KeyW": CGKeyCode(kVK_ANSI_W), "KeyX": CGKeyCode(kVK_ANSI_X),
        "KeyY": CGKeyCode(kVK_ANSI_Y), "KeyZ": CGKeyCode(kVK_ANSI_Z),

        // Digits
        "Digit0": CGKeyCode(kVK_ANSI_0), "Digit1": CGKeyCode(kVK_ANSI_1), "Digit2": CGKeyCode(kVK_ANSI_2),
        "Digit3": CGKeyCode(kVK_ANSI_3), "Digit4": CGKeyCode(kVK_ANSI_4), "Digit5": CGKeyCode(kVK_ANSI_5),
        "Digit6": CGKeyCode(kVK_ANSI_6), "Digit7": CGKeyCode(kVK_ANSI_7), "Digit8": CGKeyCode(kVK_ANSI_8),
        "Digit9": CGKeyCode(kVK_ANSI_9),

        // Punctuation
        "Backquote": CGKeyCode(kVK_ANSI_Grave), "Minus": CGKeyCode(kVK_ANSI_Minus),
        "Equal": CGKeyCode(kVK_ANSI_Equal), "BracketLeft": CGKeyCode(kVK_ANSI_LeftBracket),
        "BracketRight": CGKeyCode(kVK_ANSI_RightBracket), "Backslash": CGKeyCode(kVK_ANSI_Backslash),
        "Semicolon": CGKeyCode(kVK_ANSI_Semicolon), "Quote": CGKeyCode(kVK_ANSI_Quote),
        "Comma": CGKeyCode(kVK_ANSI_Comma), "Period": CGKeyCode(kVK_ANSI_Period),
        "Slash": CGKeyCode(kVK_ANSI_Slash),

        // Editing & Navigation
        "Escape": CGKeyCode(kVK_Escape), "Tab": CGKeyCode(kVK_Tab),
        "CapsLock": CGKeyCode(kVK_CapsLock), "Space": CGKeyCode(kVK_Space),
        "Enter": CGKeyCode(kVK_Return), "NumpadEnter": CGKeyCode(kVK_ANSI_KeypadEnter),
        "Backspace": CGKeyCode(kVK_Delete), "Delete": CGKeyCode(kVK_ForwardDelete),
        "ArrowUp": CGKeyCode(kVK_UpArrow), "ArrowDown": CGKeyCode(kVK_DownArrow),
        "ArrowLeft": CGKeyCode(kVK_LeftArrow), "ArrowRight": CGKeyCode(kVK_RightArrow),
        "Home": CGKeyCode(kVK_Home), "End": CGKeyCode(kVK_End),
        "PageUp": CGKeyCode(kVK_PageUp), "PageDown": CGKeyCode(kVK_PageDown),

        // Function Keys
        "F1": CGKeyCode(kVK_F1), "F2": CGKeyCode(kVK_F2), "F3": CGKeyCode(kVK_F3),
        "F4": CGKeyCode(kVK_F4), "F5": CGKeyCode(kVK_F5), "F6": CGKeyCode(kVK_F6),
        "F7": CGKeyCode(kVK_F7), "F8": CGKeyCode(kVK_F8), "F9": CGKeyCode(kVK_F9),
        "F10": CGKeyCode(kVK_F10), "F11": CGKeyCode(kVK_F11), "F12": CGKeyCode(kVK_F12),

        // Modifiers
        "ShiftLeft": CGKeyCode(kVK_Shift), "ShiftRight": CGKeyCode(kVK_RightShift),
        "ControlLeft": CGKeyCode(kVK_Control), "ControlRight": CGKeyCode(kVK_RightControl),
        "AltLeft": CGKeyCode(kVK_Option), "AltRight": CGKeyCode(kVK_RightOption),
        "MetaLeft": CGKeyCode(kVK_Command), "MetaRight": CGKeyCode(kVK_RightCommand),
        "Fn": CGKeyCode(kVK_Function)
    ]
}
