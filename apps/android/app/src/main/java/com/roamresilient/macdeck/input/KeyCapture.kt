package com.roamresilient.macdeck.input

import android.annotation.SuppressLint
import android.content.Context
import android.os.Bundle
import android.text.InputType
import android.view.KeyCharacterMap
import android.view.KeyEvent
import android.view.View
import android.view.inputmethod.BaseInputConnection
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.ExtractedText
import android.view.inputmethod.ExtractedTextRequest
import android.view.inputmethod.InputConnection
import android.view.inputmethod.InputMethodManager
import android.view.inputmethod.TextAttribute
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import com.roamresilient.macdeck.link.MacSession

/** Takes typing from Android's keyboard and from an attached one. [onHidden] is called when the person puts the keyboard away. */
@Composable
fun KeyCapture(session: MacSession, showsKeyboard: Boolean, onHidden: () -> Unit, modifier: Modifier = Modifier) {
    var view by remember { mutableStateOf<KeyCaptureView?>(null) }
    val hidden by rememberUpdatedState(onHidden)
    AndroidView(
        factory = { context -> KeyCaptureView(context, session) { hidden() }.also { view = it } },
        modifier = modifier.size(1.dp),
        update = {
            it.showsKeyboard = showsKeyboard
            it.textFocusCount = session.textFocusCount
        },
    )

    val keyboard = WindowInsets.ime
    val density = LocalDensity.current
    LaunchedEffect(view, keyboard, density) {
        // The keyboard says nothing when it's put away, but the space it takes changes.
        snapshotFlow { keyboard.getBottom(density) }.collect { view?.keyboardMoved() }
    }
}

/** Holds the focus, so that every key reaches the Mac. It is never seen. */
@SuppressLint("ViewConstructor")
private class KeyCaptureView(
    context: Context,
    private val session: MacSession,
    private val onHidden: () -> Unit,
) : View(context) {
    private val keyboard = context.getSystemService(InputMethodManager::class.java)
    private val held = HeldKeys(session::hardwareKey)
    private val typed = TypedText(object : TypedText.Mac {
        override fun type(text: String) = session.type(text)
        override fun tapKey(code: String) = session.tapKey(code)
    })
    private var keyboardIsUp = false
    private var isReclaiming = false

    var showsKeyboard = false
        set(value) {
            if (field == value) return
            field = value
            keyboardIsUp = false
            if (value) {
                requestFocus()
                keyboard.restartInput(this)
                raiseKeyboard()
            } else {
                keyboard.hideSoftInputFromWindow(windowToken, 0)
                keyboard.restartInput(this)
            }
        }

    /** A click put the Mac's cursor somewhere else, where none of what was typed can be corrected. */
    var textFocusCount = session.textFocusCount
        set(value) {
            if (field == value) return
            field = value
            forget()
        }

    init {
        isFocusable = true
        isFocusableInTouchMode = true
        defaultFocusHighlightEnabled = false
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
        importantForAutofill = IMPORTANT_FOR_AUTOFILL_NO
    }

    // Focus

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        reclaim()
    }

    override fun onDetachedFromWindow() {
        held.releaseAll()
        super.onDetachedFromWindow()
    }

    override fun onFocusChanged(gainFocus: Boolean, direction: Int, previouslyFocusedRect: android.graphics.Rect?) {
        super.onFocusChanged(gainFocus, direction, previouslyFocusedRect)
        if (gainFocus) return
        held.releaseAll()
        forget()
        if (showsKeyboard) post(onHidden)
        reclaim()
    }

    /** Leaving the app never reports that a key came up. */
    override fun onWindowFocusChanged(hasWindowFocus: Boolean) {
        super.onWindowFocusChanged(hasWindowFocus)
        if (!hasWindowFocus) {
            held.releaseAll()
            keyboardIsUp = false
        } else {
            reclaim()
            if (showsKeyboard) raiseKeyboard()
        }
    }

    /** Another field takes the keys while someone types in it, and doesn't give them back. */
    private fun reclaim(quietChecks: Int = 0) {
        if (quietChecks == 0 && isReclaiming) return
        isReclaiming = true
        postDelayed({
            isReclaiming = false
            if (!isAttachedToWindow || isFocused) return@postDelayed
            val isEditingElsewhere = rootView.findFocus()?.onCheckIsTextEditor() == true
            when {
                isEditingElsewhere || !hasWindowFocus() -> reclaim()
                // Focus may be on its way to another field.
                quietChecks == 0 && rootView.findFocus() != null -> reclaim(quietChecks = 1)
                else -> requestFocus()
            }
        }, if (quietChecks == 0 && rootView.findFocus() == null) 0 else 200)
    }

    private fun raiseKeyboard() {
        post { if (showsKeyboard && hasWindowFocus()) keyboard.showSoftInput(this, 0) }
    }

    fun keyboardMoved() {
        if (!showsKeyboard || !hasWindowFocus()) return
        val isUp = ViewCompat.getRootWindowInsets(this)?.isVisible(WindowInsetsCompat.Type.ime()) == true
        if (keyboardIsUp && !isUp) onHidden()
        keyboardIsUp = isUp
    }

    // An attached keyboard

    /** Before Android's keyboard, which would turn some keys into text and lose what was held with them. */
    override fun onKeyPreIme(keyCode: Int, event: KeyEvent): Boolean {
        return event.isReal && handle(event)
    }

    private val KeyEvent.isReal get() = deviceId != KeyCharacterMap.VIRTUAL_KEYBOARD && flags and KeyEvent.FLAG_SOFT_KEYBOARD == 0

    override fun onKeyDown(keyCode: Int, event: KeyEvent) = handle(event) || super.onKeyDown(keyCode, event)
    override fun onKeyUp(keyCode: Int, event: KeyEvent) = handle(event) || super.onKeyUp(keyCode, event)

    private fun handle(event: KeyEvent): Boolean {
        val code = KeyMap.forKey(event.keyCode, event.scanCode)
        if (code == null) {
            // Such as a number pad's digits.
            val text = event.text ?: return false
            if (event.action == KeyEvent.ACTION_DOWN) session.type(text)
            return true
        }
        if (code == "CapsLock") return true
        val modifiers = KeyMap.modifiers(code, com.roamresilient.macdeck.input.Modifier.from(event), event.isCapsLockOn)
        if (event.action == KeyEvent.ACTION_DOWN) {
            if (typed.length > 0) forget()
            if (event.isReal || KeyMap.isModifier(code)) {
                held.down(code, modifiers, isRepeat = event.repeatCount > 0)
            } else {
                // Android's keyboard can keep the release of a key that no real keyboard sent, and it would stay down on the Mac.
                held.down(code, modifiers, isRepeat = false)
                held.up(code, modifiers)
            }
        } else {
            held.up(code, modifiers)
        }
        return true
    }

    private val KeyEvent.text: String?
        get() = unicodeChar.takeIf { it > 0 && !Character.isISOControl(it) }?.let { String(Character.toChars(it)) }

    // Android's keyboard

    /** Only while it's wanted, or Android would raise its keyboard whenever the app opens. */
    override fun onCheckIsTextEditor() = showsKeyboard

    override fun onCreateInputConnection(info: EditorInfo): InputConnection? {
        if (!showsKeyboard) return null
        info.inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS or InputType.TYPE_TEXT_FLAG_MULTI_LINE
        info.imeOptions = EditorInfo.IME_FLAG_NO_FULLSCREEN or EditorInfo.IME_FLAG_NO_EXTRACT_UI or
            EditorInfo.IME_FLAG_NO_ENTER_ACTION or EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING
        typed.finishComposing()
        info.initialSelStart = typed.selectionStart
        info.initialSelEnd = typed.selectionEnd
        return Connection()
    }

    /** Starts afresh. What was typed stays on the Mac, but can no longer be corrected from here. */
    private fun forget() {
        val wasComposing = typed.isComposing
        typed.forget()
        if (wasComposing) keyboard.restartInput(this) else reportSelection()
    }

    private fun reportSelection() {
        if (!showsKeyboard) return
        keyboard.updateSelection(this, typed.selectionStart, typed.selectionEnd, typed.composingStart, typed.composingEnd)
    }

    private inner class Connection : BaseInputConnection(this, true) {
        private var batches = 0

        private inline fun edit(change: TypedText.() -> Unit): Boolean {
            typed.change()
            if (batches == 0) send()
            return true
        }

        private fun send() {
            // ⌃, ⌥ and ⌘ make shortcuts, not text to correct later.
            val isShortcut = session.activeModifiers.any { it != com.roamresilient.macdeck.input.Modifier.SHIFT }
            typed.sync()
            val isLineOver = typed.before(1) == "\n" || typed.length > 2000
            if (isShortcut || isLineOver && !typed.isComposing) forget() else reportSelection()
        }

        override fun beginBatchEdit(): Boolean {
            batches++
            return true
        }

        override fun endBatchEdit(): Boolean {
            if (batches > 0 && --batches == 0) send()
            return batches > 0
        }

        override fun closeConnection() {
            super.closeConnection()
            if (batches > 0) {
                batches = 0
                typed.sync()
            }
        }

        // There is no Editable, so everything that would use it is answered here.
        override fun getEditable() = null

        override fun getTextBeforeCursor(length: Int, flags: Int): CharSequence = typed.before(length)
        override fun getTextAfterCursor(length: Int, flags: Int): CharSequence = typed.after(length)
        override fun getSelectedText(flags: Int): CharSequence? = typed.selected().ifEmpty { null }
        override fun getCursorCapsMode(reqModes: Int) = 0
        override fun getExtractedText(request: ExtractedTextRequest?, flags: Int) = ExtractedText().apply {
            text = typed.toString()
            partialStartOffset = -1
            partialEndOffset = -1
            selectionStart = typed.selectionStart
            selectionEnd = typed.selectionEnd
        }

        override fun commitText(text: CharSequence?, newCursorPosition: Int) = edit { commit(text?.toString().orEmpty(), newCursorPosition) }
        override fun setComposingText(text: CharSequence?, newCursorPosition: Int) = edit { compose(text?.toString().orEmpty(), newCursorPosition) }
        override fun setComposingRegion(start: Int, end: Int) = edit { setComposing(start, end) }
        override fun finishComposingText() = edit { finishComposing() }
        override fun setSelection(start: Int, end: Int) = edit { select(start, end) }
        override fun deleteSurroundingText(beforeLength: Int, afterLength: Int) = edit { delete(beforeLength, afterLength) }
        override fun deleteSurroundingTextInCodePoints(beforeLength: Int, afterLength: Int) = edit {
            val before = before(Int.MAX_VALUE)
            val after = after(Int.MAX_VALUE)
            val from = before.length - (if (beforeLength >= before.codePointCount(0, before.length)) 0 else before.offsetByCodePoints(before.length, -beforeLength))
            val to = if (afterLength >= after.codePointCount(0, after.length)) after.length else after.offsetByCodePoints(0, afterLength)
            delete(if (before.isEmpty()) beforeLength else from, if (after.isEmpty()) afterLength else to)
        }

        override fun replaceText(start: Int, end: Int, text: CharSequence, newCursorPosition: Int, textAttribute: TextAttribute?) = edit {
            finishComposing()
            select(start, end)
            commit(text.toString(), newCursorPosition)
        }

        override fun performEditorAction(actionCode: Int) = edit { commit("\n") }
        override fun performPrivateCommand(action: String?, data: Bundle?) = false

        /** Some keyboards press a key for Backspace, Return, digits or moving the cursor. */
        override fun sendKeyEvent(event: KeyEvent): Boolean {
            @Suppress("DEPRECATION") val characters = event.characters
            if (event.keyCode == KeyEvent.KEYCODE_UNKNOWN && characters != null) return edit { commit(characters) }
            val code = KeyMap.forKeyCode(event.keyCode)
            val text = event.text
            if (code == null && text == null) return super.sendKeyEvent(event)
            if (event.action != KeyEvent.ACTION_DOWN || code != null && KeyMap.isModifier(code)) return true
            val modifiers = com.roamresilient.macdeck.input.Modifier.from(event)
            val isPlain = modifiers.all { it == com.roamresilient.macdeck.input.Modifier.SHIFT }
            return when {
                isPlain && code == "Backspace" -> edit { backspace() }
                isPlain && code == "Enter" -> edit { commit("\n") }
                isPlain && text != null -> edit { commit(text) }
                else -> {
                    typed.sync()
                    session.tapKey(code ?: return true, modifiers)
                    forget()
                    true
                }
            }
        }
    }
}
