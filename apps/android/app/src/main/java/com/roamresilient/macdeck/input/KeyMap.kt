package com.roamresilient.macdeck.input

import android.view.KeyEvent

enum class Modifier(val wire: String, val code: String, val title: String, val glyph: String) {
    CTRL("ctrl", "ControlLeft", "Control", "⌃"),
    OPT("opt", "AltLeft", "Option", "⌥"),
    CMD("cmd", "MetaLeft", "Command", "⌘"),
    SHIFT("shift", "ShiftLeft", "Shift", "⇧"),
    FN("fn", "Fn", "Function", "fn");

    companion object {
        fun from(event: KeyEvent): Set<Modifier> = buildSet {
            if (event.isCtrlPressed) add(CTRL)
            if (event.isAltPressed) add(OPT)
            if (event.isMetaPressed) add(CMD)
            if (event.isShiftPressed) add(SHIFT)
        }
    }
}

/** Names of physical keys, as the Mac expects them. They follow the web's KeyboardEvent codes. */
object KeyMap {
    class Key(val code: String, val needsShift: Boolean)

    private val shifted = "!@#$%^&*()_+{}|:\"<>?~".toList().zip("1234567890-=[]\\;',./`".toList()).toMap()
    private val punctuation = mapOf(
        '-' to "Minus", '=' to "Equal", '[' to "BracketLeft", ']' to "BracketRight", '\\' to "Backslash", ';' to "Semicolon",
        '\'' to "Quote", ',' to "Comma", '.' to "Period", '/' to "Slash", '`' to "Backquote",
        ' ' to "Space", '\n' to "Enter", '\t' to "Tab",
    )

    /** The key that types a character on a US keyboard. */
    fun forText(text: String): Key? {
        val character = text.singleOrNull() ?: return null
        shifted[character]?.let { base -> return forText(base.toString())?.let { Key(it.code, true) } }
        punctuation[character]?.let { return Key(it, false) }
        return when (character) {
            in '0'..'9' -> Key("Digit$character", false)
            in 'a'..'z' -> Key("Key${character.uppercaseChar()}", false)
            in 'A'..'Z' -> Key("Key$character", true)
            else -> null
        }
    }

    /** What a key types on a US keyboard, or null for one that types nothing. */
    fun textFor(code: String, isShifted: Boolean): String? {
        val plain = when {
            code.startsWith("Key") && code.length == 4 -> return if (isShifted) code.takeLast(1) else code.takeLast(1).lowercase()
            code.startsWith("Digit") -> code.last()
            else -> punctuation.entries.firstOrNull { it.value == code && it.key != '\n' }?.key ?: return null
        }
        return (if (isShifted) shifted.entries.firstOrNull { it.value == plain }?.key ?: plain else plain).toString()
    }

    sealed interface Stroke {
        data class Key(val code: String) : Stroke
        data class Text(val text: String) : Stroke
    }

    /** Dictation can deliver several lines at once. Return and Tab have to be real key presses to work everywhere. */
    fun strokes(text: String): List<Stroke> = buildList {
        val run = StringBuilder()
        fun endRun() {
            if (run.isNotEmpty()) add(Stroke.Text(run.toString()))
            run.clear()
        }
        text.forEachIndexed { index, character ->
            when {
                character == '\n' && index > 0 && text[index - 1] == '\r' -> {}
                character == '\t' || character in newlines -> {
                    endRun()
                    add(Stroke.Key(if (character == '\t') "Tab" else "Enter"))
                }
                else -> run.append(character)
            }
        }
        endRun()
    }

    private const val newlines = "\n\r\u000B\u000C\u0085\u2028\u2029"

    /** The modifiers to send with a key. Caps Lock is applied here, because pressing it remotely doesn't turn it on. */
    fun modifiers(code: String, held: Set<Modifier>, capsLock: Boolean): Set<Modifier> =
        if (capsLock && code.startsWith("Key") && Modifier.CMD !in held && Modifier.CTRL !in held) held + Modifier.SHIFT else held

    fun isModifier(code: String) = listOf("Meta", "Shift", "Alt", "Control").any { code.startsWith(it) }

    /**
     * The name of the key that was pressed. The Mac applies its own layout, so it needs to know where the key is,
     * and Android names keys by what they type. [scanCode] says where, and is 0 when nobody pressed a real key.
     */
    fun forKey(keyCode: Int, scanCode: Int): String? {
        val code = forKeyCode(keyCode) ?: return null
        val place = when (scanCode) {
            in 2..13 -> "1234567890-="[scanCode - 2]
            in 16..27 -> "QWERTYUIOP[]"[scanCode - 16]
            in 30..41 -> "ASDFGHJKL;'`"[scanCode - 30]
            43 -> '\\'
            in 44..53 -> "ZXCVBNM,./"[scanCode - 44]
            else -> return code
        }
        return forText(place.toString())?.code ?: code
    }

    /** The name of a key on an attached keyboard, or null for keys that belong to this device. */
    fun forKeyCode(keyCode: Int): String? = when (keyCode) {
        in KeyEvent.KEYCODE_A..KeyEvent.KEYCODE_Z -> "Key${'A' + (keyCode - KeyEvent.KEYCODE_A)}"
        in KeyEvent.KEYCODE_0..KeyEvent.KEYCODE_9 -> "Digit${keyCode - KeyEvent.KEYCODE_0}"
        in KeyEvent.KEYCODE_F1..KeyEvent.KEYCODE_F12 -> "F${keyCode - KeyEvent.KEYCODE_F1 + 1}"
        else -> others[keyCode]
    }

    private val others = mapOf(
        KeyEvent.KEYCODE_ENTER to "Enter", KeyEvent.KEYCODE_ESCAPE to "Escape", KeyEvent.KEYCODE_DEL to "Backspace",
        KeyEvent.KEYCODE_TAB to "Tab", KeyEvent.KEYCODE_SPACE to "Space", KeyEvent.KEYCODE_MINUS to "Minus",
        KeyEvent.KEYCODE_EQUALS to "Equal", KeyEvent.KEYCODE_LEFT_BRACKET to "BracketLeft",
        KeyEvent.KEYCODE_RIGHT_BRACKET to "BracketRight", KeyEvent.KEYCODE_BACKSLASH to "Backslash",
        KeyEvent.KEYCODE_SEMICOLON to "Semicolon", KeyEvent.KEYCODE_APOSTROPHE to "Quote", KeyEvent.KEYCODE_GRAVE to "Backquote",
        KeyEvent.KEYCODE_COMMA to "Comma", KeyEvent.KEYCODE_PERIOD to "Period", KeyEvent.KEYCODE_SLASH to "Slash",
        KeyEvent.KEYCODE_CAPS_LOCK to "CapsLock", KeyEvent.KEYCODE_FORWARD_DEL to "Delete",
        KeyEvent.KEYCODE_MOVE_HOME to "Home", KeyEvent.KEYCODE_MOVE_END to "End",
        KeyEvent.KEYCODE_PAGE_UP to "PageUp", KeyEvent.KEYCODE_PAGE_DOWN to "PageDown",
        KeyEvent.KEYCODE_DPAD_RIGHT to "ArrowRight", KeyEvent.KEYCODE_DPAD_LEFT to "ArrowLeft",
        KeyEvent.KEYCODE_DPAD_DOWN to "ArrowDown", KeyEvent.KEYCODE_DPAD_UP to "ArrowUp",
        KeyEvent.KEYCODE_NUMPAD_ENTER to "NumpadEnter",
        KeyEvent.KEYCODE_CTRL_LEFT to "ControlLeft", KeyEvent.KEYCODE_CTRL_RIGHT to "ControlRight",
        KeyEvent.KEYCODE_SHIFT_LEFT to "ShiftLeft", KeyEvent.KEYCODE_SHIFT_RIGHT to "ShiftRight",
        KeyEvent.KEYCODE_ALT_LEFT to "AltLeft", KeyEvent.KEYCODE_ALT_RIGHT to "AltRight",
        KeyEvent.KEYCODE_META_LEFT to "MetaLeft", KeyEvent.KEYCODE_META_RIGHT to "MetaRight",
    )
}
