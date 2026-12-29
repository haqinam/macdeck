package com.roamresilient.macdeck.input

import java.text.BreakIterator
import kotlin.math.max
import kotlin.math.min

/**
 * What Android's keyboard believes it is writing, and the keys that make the Mac's text match it.
 *
 * Keyboards don't press keys. They rewrite: a word is composed, corrected and replaced as it's typed. Every change is
 * made here first, and [sync] sends only the difference, so nothing is typed twice or lost.
 */
class TypedText(private val mac: Mac) {
    interface Mac {
        fun type(text: String)
        fun tapKey(code: String)
    }

    private val text = StringBuilder()
    var selectionStart = 0
        private set
    var selectionEnd = 0
        private set
    /** The part still being composed. Both are -1 when nothing is. */
    var composingStart = -1
        private set
    var composingEnd = -1
        private set

    private var sent = ""
    private var sentCursor = 0

    val isComposing get() = composingStart >= 0
    val length get() = text.length
    override fun toString() = text.toString()

    fun before(count: Int) = text.substring(max(selectionStart - max(count, 0), 0), selectionStart)
    fun after(count: Int) = text.substring(selectionEnd, min(selectionEnd.toLong() + max(count, 0), text.length.toLong()).toInt())
    fun selected() = text.substring(selectionStart, selectionEnd)

    /** [cursor] counts from the end of [new] when it's above 0, and from its start otherwise, as Android defines it. */
    fun commit(new: String, cursor: Int = 1) {
        write(new, cursor)
        finishComposing()
    }

    fun compose(new: String, cursor: Int = 1) {
        val start = write(new, cursor)
        if (new.isEmpty()) finishComposing() else setComposing(start, start + new.length)
    }

    private fun write(new: String, cursor: Int): Int {
        val start = if (isComposing) composingStart else selectionStart
        text.replace(start, if (isComposing) composingEnd else selectionEnd, new)
        val at = if (cursor > 0) start + new.length + cursor - 1 else start + cursor
        select(at, at)
        return start
    }

    fun setComposing(start: Int, end: Int) {
        val from = min(start, end).coerceIn(0, text.length)
        val to = max(start, end).coerceIn(0, text.length)
        if (from == to) return finishComposing()
        composingStart = from
        composingEnd = to
    }

    fun finishComposing() {
        composingStart = -1
        composingEnd = -1
    }

    fun select(start: Int, end: Int) {
        selectionStart = min(start, end).coerceIn(0, text.length)
        selectionEnd = max(start, end).coerceIn(0, text.length)
    }

    /** Deletes around the cursor, sparing what is selected or being composed. */
    fun delete(before: Int, after: Int) {
        val start = if (isComposing) min(selectionStart, composingStart) else selectionStart
        val end = if (isComposing) max(selectionEnd, composingEnd) else selectionEnd
        if (start == end) {
            // The Mac has text around the cursor that was there before any of this was typed.
            if (before > 0 && start == 0) press("Backspace")
            if (after > 0 && end == text.length) press("Delete")
        }
        text.delete(end, min(end.toLong() + max(after, 0), text.length.toLong()).toInt())
        val from = max(start - max(before, 0), 0)
        text.delete(from, start)
        val shift = start - from
        select(selectionStart - shift, selectionEnd - shift)
        if (isComposing) setComposing(composingStart - shift, composingEnd - shift)
    }

    private fun press(code: String) {
        sync()
        mac.tapKey(code)
    }

    /** The backspace key: the selection if there is one, or the character before the cursor. */
    fun backspace() {
        finishComposing()
        if (selectionStart != selectionEnd) {
            write("", 1)
        } else {
            delete(max(selectionStart - boundaryBefore(text.toString(), selectionStart - 1), 1), 0)
        }
    }

    fun forget() {
        text.clear()
        finishComposing()
        select(0, 0)
        sent = ""
        sentCursor = 0
    }

    /** Sends what changed since the last time. */
    fun sync() {
        val now = text.toString()
        if (now != sent) {
            var same = sent.commonPrefixWith(now).length
            same = min(boundaryBefore(sent, same), boundaryBefore(now, same))
            // At the end of the text, retyping the few letters after a correction is surer than moving about.
            val atEnd = sentCursor == sent.length && selectionEnd == now.length
            var tail = if (atEnd) 0 else sent.substring(same).commonSuffixWith(now.substring(same)).length
            while (tail > 0 && !(isBoundary(sent, sent.length - tail) && isBoundary(now, now.length - tail))) tail--
            moveCursor(sent.length - tail)
            repeat(characters(sent, same, sent.length - tail)) { mac.tapKey("Backspace") }
            if (same < now.length - tail) mac.type(now.substring(same, now.length - tail))
            sent = now
            sentCursor = now.length - tail
        }
        moveCursor(selectionEnd)
    }

    private fun moveCursor(to: Int) {
        val code = if (to < sentCursor) "ArrowLeft" else "ArrowRight"
        repeat(characters(sent, min(to, sentCursor), max(to, sentCursor))) { mac.tapKey(code) }
        sentCursor = to
    }

    // The Mac deletes and steps over whole characters, such as a family emoji, however many pieces they have.

    private fun characters(text: String, from: Int, to: Int): Int {
        if (from >= to) return 0
        val breaks = BreakIterator.getCharacterInstance()
        breaks.setText(text.substring(from, to))
        var count = 0
        while (breaks.next() != BreakIterator.DONE) count++
        return count
    }

    private fun isBoundary(text: String, at: Int) = boundaryBefore(text, at) == at

    /** The start of the character at [at], or [at] itself if one starts there. */
    private fun boundaryBefore(text: String, at: Int): Int {
        if (at <= 0) return 0
        if (at >= text.length) return text.length
        val breaks = BreakIterator.getCharacterInstance()
        breaks.setText(text)
        return if (breaks.isBoundary(at)) at else breaks.preceding(at)
    }
}
