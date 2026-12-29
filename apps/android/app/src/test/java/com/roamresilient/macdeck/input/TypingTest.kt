package com.roamresilient.macdeck.input

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.text.BreakIterator
import kotlin.random.Random

/** A text field on a Mac that knows only the keys it's sent. */
private class Field(private var text: String = "") : TypedText.Mac {
    private var cursor = text.length
    val keys = mutableListOf<String>()

    private fun edge(forward: Boolean): Int {
        val breaks = BreakIterator.getCharacterInstance().also { it.setText(text) }
        val edges = generateSequence(breaks.first()) { breaks.next().takeIf { it != BreakIterator.DONE } }.toList()
        return if (forward) edges.first { it > cursor } else edges.last { it < cursor }
    }

    override fun type(text: String) {
        keys += text
        this.text = this.text.substring(0, cursor) + text + this.text.substring(cursor)
        cursor += text.length
    }

    override fun tapKey(code: String) {
        keys += code
        when (code) {
            "Backspace" -> if (cursor > 0) edge(false).let { text = text.removeRange(it, cursor); cursor = it }
            "Delete" -> if (cursor < text.length) text = text.removeRange(cursor, edge(true))
            "ArrowLeft" -> if (cursor > 0) cursor = edge(false)
            "ArrowRight" -> if (cursor < text.length) cursor = edge(true)
        }
    }

    override fun toString() = text.substring(0, cursor) + "|" + text.substring(cursor)
}

class TypedTextTest {
    private val field = Field()
    private val typed = TypedText(field)
    private fun edit(change: TypedText.() -> Unit) { typed.change(); typed.sync() }

    @Test fun composingTypesEachLetterOnce() {
        for (word in listOf("h", "he", "hel", "hell", "hello")) edit { compose(word) }
        edit { finishComposing() }
        edit { commit(" ") }
        assertEquals("hello |", field.toString())
        assertEquals(listOf("h", "e", "l", "l", "o", " "), field.keys)
    }

    @Test fun correctionsRewriteOnlyWhatChanged() {
        for (word in listOf("t", "te", "teh")) edit { compose(word) }
        edit { commit("the") }
        edit { commit(" ") }
        assertEquals("the |", field.toString())
        assertEquals(listOf("t", "e", "h", "Backspace", "Backspace", "he", " "), field.keys)
    }

    @Test fun aWordCanBeTakenUpAgain() {
        edit { commit("helo ") }
        edit { delete(1, 0) }
        edit { setComposing(0, 4) }
        edit { compose("hello") }
        edit { commit("hello ") }
        assertEquals("hello |", field.toString())
    }

    @Test fun backspaceReachesTextThatWasThereBefore() {
        val field = Field("old")
        val typed = TypedText(field)
        typed.commit("a")
        typed.sync()
        typed.delete(1, 0)
        typed.sync()
        typed.delete(1, 0)
        typed.sync()
        typed.backspace()
        typed.sync()
        assertEquals("o|", field.toString())
    }

    @Test fun backspaceTakesAWholeEmoji() {
        edit { commit("a👩‍👧") }
        edit { backspace() }
        assertEquals("a|", field.toString())
        assertEquals("Backspace", field.keys.last())
        assertEquals(2, field.keys.size)
        edit { commit("👍") }
        edit { delete(2, 0) }
        assertEquals("a|", field.toString())
        assertEquals(4, field.keys.size)
    }

    @Test fun anEmojiThatGrowsIsRetyped() {
        edit { compose("👩") }
        edit { compose("👩‍👧") }
        assertEquals("👩‍👧|", field.toString())
    }

    @Test fun theCursorCanMoveAndTypeInTheMiddle() {
        edit { commit("helo there") }
        edit { select(3, 3) }
        assertEquals("hel|o there", field.toString())
        edit { commit("l") }
        assertEquals("hell|o there", field.toString())
        edit { select(11, 11) }
        edit { commit("!") }
        assertEquals("hello there!|", field.toString())
    }

    @Test fun aBatchIsSentAsOneChange() {
        edit { commit("cat") }
        field.keys.clear()
        edit {
            delete(3, 0)
            commit("cats")
        }
        assertEquals(listOf("s"), field.keys)
    }

    @Test fun forgettingLeavesTheMacAlone() {
        edit { compose("one") }
        typed.forget()
        edit { commit("two") }
        assertEquals("onetwo|", field.toString())
    }

    @Test fun anyMixOfEditsEndsUpTheSame() {
        val pieces = listOf("a", "bc", "the", "é", "e\u0301", "👍", "👩‍👧", " ", "日本", "")
        repeat(300) { seed ->
            val random = Random(seed)
            val field = Field()
            val typed = TypedText(field)
            repeat(40) {
                val cluster = BreakIterator.getCharacterInstance().also { it.setText(typed.toString()) }
                fun edge(): Int = random.nextInt(typed.length + 1).let { if (cluster.isBoundary(it)) it else cluster.preceding(it) }
                when (random.nextInt(8)) {
                    0, 1 -> typed.commit(pieces.random(random))
                    2, 3 -> typed.compose(pieces.random(random))
                    4 -> typed.finishComposing()
                    5 -> typed.setComposing(edge(), edge())
                    // At the very start, a delete reaches past what was typed.
                    6 -> if (typed.selectionStart > 0) typed.backspace()
                    7 -> edge().let { typed.select(it, it) }
                }
                if (random.nextInt(3) > 0) typed.sync()
            }
            typed.sync()
            val expected = StringBuilder(typed.toString()).insert(typed.selectionEnd, "|").toString()
            assertEquals("seed $seed", expected, field.toString())
        }
    }
}

class HeldKeysTest {
    private val sent = mutableListOf<String>()
    private val keys = HeldKeys { code, isDown, modifiers -> sent += (if (isDown) "+" else "-") + code + modifiers.joinToString("") { it.glyph } }

    @Test fun repeatsKeysButNotModifiers() {
        keys.down("ShiftLeft", setOf(Modifier.SHIFT), isRepeat = false)
        keys.down("ShiftLeft", setOf(Modifier.SHIFT), isRepeat = true)
        keys.down("KeyA", setOf(Modifier.SHIFT), isRepeat = false)
        keys.down("KeyA", setOf(Modifier.SHIFT), isRepeat = true)
        keys.up("KeyA", setOf(Modifier.SHIFT))
        keys.up("KeyA", setOf(Modifier.SHIFT))
        assertEquals(listOf("+ShiftLeft⇧", "+KeyA⇧", "+KeyA⇧", "-KeyA⇧"), sent)
    }

    @Test fun commandComingUpEndsItsShortcut() {
        keys.down("MetaLeft", setOf(Modifier.CMD), isRepeat = false)
        keys.down("ShiftLeft", setOf(Modifier.CMD, Modifier.SHIFT), isRepeat = false)
        keys.down("KeyZ", setOf(Modifier.CMD, Modifier.SHIFT), isRepeat = false)
        sent.clear()
        keys.up("MetaLeft", setOf(Modifier.SHIFT))
        assertEquals(listOf("-MetaLeft⇧", "-KeyZ"), sent)
    }

    @Test fun nothingStaysDown() {
        keys.down("MetaLeft", setOf(Modifier.CMD), isRepeat = false)
        keys.down("Tab", setOf(Modifier.CMD), isRepeat = false)
        sent.clear()
        keys.releaseAll()
        keys.releaseAll()
        assertEquals(setOf("-MetaLeft", "-Tab"), sent.toSet())
        assertEquals(2, sent.size)
        sent.clear()
        keys.down("Tab", emptySet(), isRepeat = true)
        assertTrue(sent.isEmpty())
    }
}
