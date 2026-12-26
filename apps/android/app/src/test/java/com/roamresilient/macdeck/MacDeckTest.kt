package com.roamresilient.macdeck

import androidx.compose.ui.geometry.Rect
import com.roamresilient.macdeck.input.KeyMap
import com.roamresilient.macdeck.link.H264
import com.roamresilient.macdeck.link.MacFinder
import com.roamresilient.macdeck.link.MediaPacket
import com.roamresilient.macdeck.link.PointerPredictor
import com.roamresilient.macdeck.link.Vec
import com.roamresilient.macdeck.stage.StagePlan
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PointerPredictorTest {
    @Test fun confirmationReplaysWhatTheMacHasNotSeen() {
        val pointer = PointerPredictor()
        val first = pointer.moveBy(Vec(0.1, 0.0))
        pointer.moveBy(Vec(0.1, 0.0))
        assertEquals(0.7, pointer.position.x, 1e-9)
        pointer.confirm(Vec(0.61, 0.5), first)
        assertEquals(0.71, pointer.position.x, 1e-9)
    }

    @Test fun staysOnTheDisplay() {
        val pointer = PointerPredictor()
        pointer.moveBy(Vec(5.0, -5.0))
        assertEquals(Vec(1.0, 0.0), pointer.position)
        pointer.moveBy(Vec(-0.25, 0.0))
        assertEquals(0.75, pointer.position.x, 1e-9)
    }
}

class PacketTest {
    private fun bytes(vararg values: Int) = ByteArray(values.size) { values[it].toByte() }

    @Test fun readsTheHeader() {
        val packet = MediaPacket.read(bytes(2, 3, 0, 0, 0x0A, 0x00, 0x06, 0x40, 0, 0, 1, 2, 0, 0, 0, 0, 0xAA))!!
        assertEquals(MediaPacket.Kind.H264, packet.kind)
        assertTrue(packet.isKeyframe)
        assertEquals(2560, packet.width)
        assertEquals(1600, packet.height)
        assertEquals(258L, packet.sequence)
        assertEquals(1, packet.size)
        assertNull(MediaPacket.read(bytes(1, 2, 3)))
        assertNull(MediaPacket.read(ByteArray(20) { 9 }))
    }

    @Test fun findsParameterSets() {
        val stream = bytes(0, 0, 0, 1, 0x67, 1, 2, 0, 0, 0, 1, 0x68, 3, 0, 0, 0, 1, 0x65, 0, 0, 3, 1, 9)
        val sets = H264.parameterSets(stream, 0)!!
        assertArrayEquals(bytes(0, 0, 0, 1, 0x67, 1, 2), sets.first)
        assertArrayEquals(bytes(0, 0, 0, 1, 0x68, 3), sets.second)
        assertEquals(listOf(0, 7, 13), H264.starts(stream, 0))
    }
}

class PairingTest {
    @Test fun readsTheMacsCode() {
        assertEquals("https://studio.tail1234.ts.net" to "123456", MacFinder.parse("https://studio.tail1234.ts.net/?pin=123456"))
        assertEquals("http://100.101.102.103:9455" to "123456", MacFinder.parse("http://100.101.102.103:9455/?pin=123456"))
        assertEquals("http://100.101.102.103:9455" to null, MacFinder.parse(" 100.101.102.103 "))
        assertEquals("http://studio:9000" to null, MacFinder.parse("studio:9000"))
        assertNull(MacFinder.parse(""))
        assertNull(MacFinder.parse("mailto://someone"))
    }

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
