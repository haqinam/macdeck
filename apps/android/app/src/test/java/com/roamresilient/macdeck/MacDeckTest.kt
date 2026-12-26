package com.roamresilient.macdeck

import androidx.compose.ui.geometry.Rect
import com.roamresilient.macdeck.input.KeyMap
import com.roamresilient.macdeck.stage.StagePlan
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class KeyMapTest {
    @Test fun keysCarryShift() {
        assertEquals("Slash" to true, KeyMap.forText("?")!!.let { it.code to it.needsShift })
        assertEquals("KeyC" to false, KeyMap.forText("c")!!.let { it.code to it.needsShift })
        assertNull(KeyMap.forText("é"))
    }
}

class StagePlanTest {
    private fun plan(
        width: Float, height: Float, fold: Rect? = null, top: Float = 0f, bottom: Float = 0f,
        keyboard: StagePlan.Keyboard = StagePlan.Keyboard.NONE,
    ) = StagePlan.make(width, height, StagePlan.Insets(top = top, bottom = bottom), fold, 1.54f, keyboard)

    @Test fun halfFoldedDividesAtTheFold() {
        val laptop = plan(841f, 750f, Rect(0f, 355f, 841f, 395f))
        assertEquals(StagePlan.Style.LAPTOP, laptop.style)
        assertEquals(355f, laptop.screen.bottom)
        assertEquals(395f, laptop.deck.top)
        val book = plan(841f, 750f, Rect(400f, 0f, 440f, 750f))
        assertEquals(StagePlan.Style.BOOK, book.style)
        assertEquals(400f, book.screen.right)
        assertEquals(440f, book.deck.left)
    }

    @Test fun shapeDecidesWhereControlsGo() {
        assertEquals(StagePlan.Style.IMMERSIVE, plan(915f, 412f).style)
        assertEquals(StagePlan.Style.IMMERSIVE, plan(841f, 750f).style)
        val phone = plan(412f, 915f, top = 40f, bottom = 24f)
        assertEquals(StagePlan.Style.STACKED, phone.style)
        assertTrue(phone.deck.height >= StagePlan.MINIMUM_DECK)
    }

    @Test fun keyboardNeverCoversTheCrease() {
        val typing = plan(412f, 915f, top = 40f, bottom = 330f, keyboard = StagePlan.Keyboard.SYSTEM)
        assertEquals(585f, typing.deck.bottom)
        assertTrue(typing.screen.bottom <= typing.deck.top)
    }
}
