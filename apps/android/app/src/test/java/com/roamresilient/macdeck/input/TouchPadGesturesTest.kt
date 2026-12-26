package com.roamresilient.macdeck.input

import com.roamresilient.macdeck.input.TouchPadGestures.Timer
import com.roamresilient.macdeck.input.TouchPadGestures.Touch
import com.roamresilient.macdeck.link.MacSession.Button
import com.roamresilient.macdeck.link.Vec
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs

class TouchPadGesturesTest {
    private class FakeMac : TouchPadGestures.Mac {
        val log = mutableListOf<String>()
        var moved = Vec(0.0, 0.0)
        var scrolled = Vec(0.0, 0.0)
        var zoomed = 1.0
        var moves = 0
        override var isDirect = false
        override var coversPicture = false
        override var pointerSpeed = 1.0
        /** The picture is 100 dp across, starting at the pad's corner. */
        override fun displayPoint(at: Vec) =
            Vec(at.x / 100, at.y / 100).takeIf { coversPicture && it.x in 0.0..1.0 && it.y in 0.0..1.0 }
        override fun place(point: Vec) { log += "place ${point.x} ${point.y}" }
        override fun move(by: Vec) { moved += by; moves++ }
        override fun scroll(by: Vec) { scrolled += by }
        override fun zoom(factor: Double) { zoomed *= factor }
        override fun click(button: Button, count: Int) { log += "click $button $count" }
        override fun press(button: Button, count: Int) { log += "press $button $count" }
        override fun release(button: Button, count: Int) { log += "release $button $count" }
        override fun gesture(name: String) { log += name }
        override fun feel(isHeavy: Boolean) {}
    }

    private class FakeClock : TouchPadGestures.Clock {
        var pending: (() -> Unit)? = null
        var frame: ((Double) -> Unit)? = null
        override fun after(milliseconds: Long, action: () -> Unit): Timer {
            assertEquals(420L, milliseconds)
            pending = action
            return Timer { if (pending === action) pending = null }
        }
        override fun everyFrame(step: (Double) -> Unit): Timer {
            frame = step
            return Timer { frame = null }
        }
        fun hold() { pending?.also { pending = null }?.invoke() }
    }

    private val mac = FakeMac()
    private val clock = FakeClock()
    private val pad = TouchPadGestures(mac, clock)

    private fun at(x: Number, y: Number) = Vec(x.toDouble(), y.toDouble())
    private fun move(time: Long, vararg points: Pair<Int, Vec>) = pad.moved(points.map { Touch(it.first.toLong(), it.second) }, time)
    private fun tap(time: Long, x: Number = 50, y: Number = 50) {
        pad.began(1, at(x, y), time)
        pad.ended(1, at(x, y), time + 60)
    }

    @Test fun tapsClickAndCountUpToThree() {
        tap(0)
        tap(200)
        tap(400)
        tap(600)
        tap(2000)
        tap(2200, x = 120)
        assertEquals(listOf(1, 2, 3, 3, 1, 1).map { "click LEFT $it" }, mac.log)
    }

    @Test fun slowOrWanderingTouchesAreNotTaps() {
        pad.began(1, at(0, 0), 0)
        pad.ended(1, at(0, 0), 300)
        pad.began(1, at(0, 0), 1000)
        move(1050, 1 to at(20, 0))
        pad.ended(1, at(20, 0), 1100)
        assertEquals(emptyList<String>(), mac.log)
    }

    @Test fun twoFingersTapForARightClick() {
        pad.began(1, at(0, 0), 0)
        pad.began(2, at(40, 0), 10)
        pad.ended(1, at(0, 0), 80)
        pad.ended(2, at(40, 0), 90)
        assertEquals(listOf("click RIGHT 1"), mac.log)
    }

    @Test fun pointerFollowsAFinger() {
        pad.began(1, at(0, 0), 0)
        move(8, 1 to at(2, 0))
        assertEquals(0.0, mac.moved.x, 0.0)
        // Three dp in 100 ms is slow, so it moves less than the finger does.
        move(108, 1 to at(5, 0))
        assertEquals(3 * 0.85, mac.moved.x, 1e-9)
        assertEquals("a touch that moves isn't held", null, clock.pending)
        pad.ended(1, at(5, 0), 120)
        assertEquals(emptyList<String>(), mac.log)
    }

    @Test fun gainGrowsWithSpeed() {
        assertEquals(0.85, TouchPadGestures.gain(0.0), 1e-9)
        assertEquals(0.85 + 3.1 / 2, TouchPadGestures.gain(590.0), 1e-9)
        assertEquals(3.95, TouchPadGestures.gain(9000.0), 1e-9)
    }

    @Test fun theSameSwipeGoesAsFarOnAFasterScreen() {
        fun distance(interval: Long): Double {
            val mac = FakeMac()
            val pad = TouchPadGestures(mac, FakeClock())
            pad.began(1, at(0, 0), 0)
            for (time in interval..240 step interval) pad.moved(listOf(Touch(1, at(time * 0.6, 0))), time)
            return mac.moved.x
        }
        assertEquals(distance(8), distance(2), distance(8) * 0.05)
        assertEquals(distance(8), distance(16), distance(8) * 0.05)
    }

    @Test fun samplesThatArriveTogetherAreSentAsOne() {
        pad.began(1, at(0, 0), 0)
        pad.moved(listOf(Touch(1, at(10, 0))), 4, isLast = false)
        pad.moved(listOf(Touch(1, at(20, 0))), 8, isLast = false)
        pad.moved(listOf(Touch(1, at(30, 0))), 12)
        assertEquals(1, mac.moves)
        assertTrue(mac.moved.x > 30)
    }

    @Test fun tapThenDragHoldsTheButton() {
        tap(0)
        pad.began(1, at(52, 50), 150)
        move(170, 1 to at(60, 50))
        move(180, 1 to at(70, 50))
        pad.ended(1, at(70, 50), 200)
        assertEquals(listOf("click LEFT 1", "press LEFT 1", "release LEFT 1"), mac.log)
        assertTrue(mac.moved.x > 0)
    }

    @Test fun holdingStillStartsADrag() {
        pad.began(1, at(0, 0), 0)
        clock.hold()
        move(500, 1 to at(1, 0))
        assertTrue(mac.moved.x > 0)
        pad.ended(1, at(1, 0), 510)
        assertEquals(listOf("press LEFT 1", "release LEFT 1"), mac.log)
    }

    @Test fun aSecondFingerEndsTheHold() {
        pad.began(1, at(0, 0), 0)
        pad.began(2, at(40, 0), 100)
        clock.hold()
        assertEquals(emptyList<String>(), mac.log)
    }

    @Test fun extraFingersDontDisturbADrag() {
        pad.began(1, at(0, 0), 0)
        clock.hold()
        pad.began(2, at(80, 0), 500)
        assertFalse(pad.owns(2))
        move(510, 1 to at(5, 0), 2 to at(0, 90))
        assertEquals(0.0, mac.moved.y, 0.0)
        pad.ended(2, at(0, 90), 520)
        assertEquals(listOf("press LEFT 1"), mac.log)
        pad.ended(1, at(5, 0), 530)
        assertEquals("release LEFT 1", mac.log.last())
    }

    @Test fun twoFingersScrollThenGlideToAStop() {
        pad.began(1, at(0, 0), 0)
        pad.began(2, at(40, 0), 0)
        for (step in 1..10) move(step * 8L, 1 to at(0, step * 6), 2 to at(40, step * 6))
        assertEquals(60 * 1.7, mac.scrolled.y, 1e-9)
        assertEquals(0.0, mac.moved.y, 0.0)
        pad.ended(1, at(0, 60), 85)
        pad.ended(2, at(40, 60), 90)
        val atLift = mac.scrolled.y
        var frames = 0
        while (clock.frame != null && frames < 1000) { clock.frame!!(1.0 / 120); frames++ }
        assertTrue(mac.scrolled.y > atLift + 100)
        assertTrue(frames in 60..600)
        assertEquals(emptyList<String>(), mac.log)
    }

    @Test fun stoppingBeforeLiftingDoesntGlide() {
        pad.began(1, at(0, 0), 0)
        pad.began(2, at(40, 0), 0)
        for (step in 1..10) move(step * 8L, 1 to at(0, step * 6), 2 to at(40, step * 6))
        pad.ended(1, at(0, 60), 300)
        pad.ended(2, at(40, 60), 300)
        assertEquals(null, clock.frame)
    }

    @Test fun aTouchStopsTheGlide() {
        pad.began(1, at(0, 0), 0)
        pad.began(2, at(40, 0), 0)
        for (step in 1..10) move(step * 8L, 1 to at(0, step * 6), 2 to at(40, step * 6))
        pad.ended(1, at(0, 60), 85)
        pad.ended(2, at(40, 60), 85)
        assertTrue(clock.frame != null)
        pad.began(1, at(0, 0), 200)
        assertEquals(null, clock.frame)
    }

    @Test fun theFingerLeftAfterTwoDoesntMoveThePointer() {
        pad.began(1, at(0, 0), 0)
        pad.began(2, at(40, 0), 0)
        pad.ended(2, at(40, 0), 50)
        move(60, 1 to at(30, 30))
        move(70, 1 to at(60, 60))
        pad.ended(1, at(60, 60), 80)
        assertEquals(Vec(0.0, 0.0), mac.moved)
        assertEquals(emptyList<String>(), mac.log)
    }

    @Test fun pinchingZooms() {
        pad.began(1, at(0, 0), 0)
        pad.began(2, at(100, 0), 0)
        // Perfectly even, so the fingers' middle never moves.
        for (step in 1..20) move(step * 8L, 1 to at(-step * 5, 0), 2 to at(100 + step * 5, 0))
        assertEquals(300.0 / 120, mac.zoomed, 1e-9)
        assertEquals(Vec(0.0, 0.0), mac.scrolled)
    }

    @Test fun threeFingersSwipeOnce() {
        fun swipe(x: Int, y: Int, time: Long) {
            for (id in 1..3) pad.began(id.toLong(), at(id * 30, 0), time)
            for (step in 1..4) move(time + step * 8, *(1..3).map { it to at(it * 30 + x * step, y * step) }.toTypedArray())
            for (id in 1..3) pad.ended(id.toLong(), at(id * 30 + x * 4, y * 4), time + 50)
        }
        swipe(-20, 0, 0)
        swipe(20, 3, 1000)
        swipe(0, -20, 2000)
        swipe(3, 20, 3000)
        assertEquals(listOf("space_right", "space_left", "mission_control", "app_expose"), mac.log)
    }

    @Test fun cancellingLetsGoOfTheButton() {
        pad.began(1, at(0, 0), 0)
        clock.hold()
        pad.cancelled()
        pad.cancelled()
        assertEquals(listOf("press LEFT 1", "release LEFT 1"), mac.log)
        tap(2000)
        assertEquals("click LEFT 1", mac.log.last())
    }

    @Test fun directTouchClicksWhereItLands() {
        mac.coversPicture = true
        mac.isDirect = true
        tap(0, x = 25, y = 75)
        assertEquals(listOf("place 0.25 0.75", "click LEFT 1"), mac.log)
        // Beside the picture there's nothing to click.
        tap(2000, x = 150)
        assertEquals(2, mac.log.size)
    }

    @Test fun directTouchScrollsAndDrags() {
        mac.coversPicture = true
        mac.isDirect = true
        pad.began(1, at(50, 50), 0)
        move(8, 1 to at(50, 60))
        assertEquals(17.0, mac.scrolled.y, 1e-9)
        pad.ended(1, at(50, 60), 200)
        pad.began(1, at(50, 50), 1000)
        clock.hold()
        move(1500, 1 to at(75, 50))
        pad.ended(1, at(75, 50), 1600)
        assertEquals(listOf("place 0.5 0.5", "press LEFT 1", "place 0.75 0.5", "release LEFT 1"), mac.log)
        pad.began(1, at(150, 50), 3000)
        clock.hold()
        pad.ended(1, at(150, 50), 3500)
        assertEquals(4, mac.log.size)
    }

    @Test fun aMousePointsPressesAndCounts() {
        mac.coversPicture = true
        pad.hovered(at(10, 10))
        pad.mouse(setOf(Button.LEFT), at(10, 10), 0)
        pad.mouse(emptySet(), at(10, 10), 50)
        pad.mouse(setOf(Button.LEFT), at(10, 10), 200)
        pad.mouse(emptySet(), at(10, 10), 250)
        pad.mouse(setOf(Button.RIGHT), at(10, 10), 300)
        pad.mouse(emptySet(), at(10, 10), 350)
        assertEquals(
            listOf("press LEFT 1", "release LEFT 1", "press LEFT 2", "release LEFT 2", "press RIGHT 1", "release RIGHT 1"),
            mac.log.filterNot { it.startsWith("place") },
        )
    }

    @Test fun aMousePressedBesideThePictureStaysUnpressed() {
        mac.coversPicture = true
        pad.mouse(setOf(Button.LEFT), at(150, 10), 0)
        pad.mouse(setOf(Button.LEFT), at(50, 10), 20)
        pad.mouse(emptySet(), at(50, 10), 40)
        assertTrue(mac.log.none { "LEFT" in it })
        // A pad has no picture under it, so a click there lands where the pointer is.
        mac.coversPicture = false
        pad.mouse(setOf(Button.LEFT), at(150, 10), 1000)
        pad.cancelled()
        assertEquals(listOf("press LEFT 1", "release LEFT 1"), mac.log.takeLast(2))
    }

    @Test fun anAttachedTrackpadScrollsWithOneFingerAndPinchesWithTwo() {
        pad.began(0, at(0, 0), 0, scrolls = true)
        for (step in 1..10) move(step * 8L, 0 to at(0, step * 6))
        pad.ended(0, at(0, 60), 84)
        assertEquals(60 * 1.7, mac.scrolled.y, 1e-9)
        assertTrue(clock.frame != null)
        pad.began(0, at(0, 0), 1000, scrolls = true)
        pad.began(1, at(100, 0), 1000, scrolls = true)
        for (step in 1..10) move(1000 + step * 8L, 0 to at(-step * 5, 0), 1 to at(100 + step * 5, 0))
        assertTrue(abs(mac.zoomed) > 1.5)
        assertEquals(emptyList<String>(), mac.log)
    }
}
