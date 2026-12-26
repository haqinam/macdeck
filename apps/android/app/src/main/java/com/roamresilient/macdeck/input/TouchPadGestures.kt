package com.roamresilient.macdeck.input

import com.roamresilient.macdeck.link.MacSession.Button
import com.roamresilient.macdeck.link.Vec
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow

/**
 * Turns fingers into what a Mac trackpad would do. Distances are in dp, which match the iPhone app's points,
 * and times are in milliseconds.
 */
class TouchPadGestures(private val mac: Mac, private val clock: Clock) {
    /** What the gestures act on. */
    interface Mac {
        /** Whether touching the picture touches the Mac there, instead of moving its pointer. */
        val isDirect: Boolean
        val coversPicture: Boolean
        val pointerSpeed: Double
        /** The point on the Mac's display under a point in the pad. Null when the pad isn't over the picture. */
        fun displayPoint(at: Vec): Vec?
        fun place(point: Vec)
        fun move(by: Vec)
        fun scroll(by: Vec)
        fun zoom(factor: Double)
        fun click(button: Button, count: Int)
        fun press(button: Button, count: Int)
        fun release(button: Button, count: Int)
        fun gesture(name: String)
        fun feel(isHeavy: Boolean)
    }

    interface Clock {
        fun after(milliseconds: Long, action: () -> Unit): Timer
        /** Calls [step] on every frame with the seconds since the last one. */
        fun everyFrame(step: (Double) -> Unit): Timer
    }

    fun interface Timer { fun cancel() }

    class Touch(val id: Long, val at: Vec)

    private enum class Mode { UNDECIDED, POINTING, DRAGGING, SCROLLING, ZOOMING, SWIPING, IGNORING }
    private class Finger(val start: Vec, var last: Vec)
    private class Tap(val time: Long, val at: Vec, val count: Int)
    private class Step(val from: Long, val to: Long, val distance: Double)

    private val fingers = LinkedHashMap<Long, Finger>()
    private var mode = Mode.UNDECIDED
    private var mostFingers = 0
    private var beganAt = 0L
    private var lastTime = 0L
    private var travel = 0.0
    private var lastTap: Tap? = null
    private var pinchDistance = 0.0
    private var startPinchDistance = 0.0
    private var hold: Timer? = null

    private var velocity = Vec(0.0, 0.0)
    private var lastScrollAt = 0L
    private var glide: Timer? = null
    private val recent = ArrayDeque<Step>()

    // Several samples can arrive at once. They're worked out one by one and sent as one.
    private var moved = Vec(0.0, 0.0)
    private var scrolled = Vec(0.0, 0.0)

    fun owns(id: Long) = id in fingers

    /** [scrolls] is for an attached trackpad, whose scrolling Android describes as a finger. */
    fun began(id: Long, at: Vec, time: Long, scrolls: Boolean = false) {
        stopGlide()
        // A drag belongs to the finger that began it. Others landing now are ignored until it lifts.
        if (mode == Mode.DRAGGING) return
        if (fingers.isEmpty()) {
            mode = if (scrolls) Mode.SCROLLING else Mode.UNDECIDED
            mostFingers = 0
            travel = 0.0
            beganAt = time
            recent.clear()
        }
        lastTime = time
        fingers[id] = Finger(at, at)
        mostFingers = max(mostFingers, fingers.size)
        hold?.cancel()
        if (fingers.size == 1) {
            hold = clock.after(HOLD_TIME) {
                val finger = fingers.values.singleOrNull()
                if (mode == Mode.UNDECIDED && finger != null) beginDrag(finger.start)
            }
            return
        }
        if (mode == Mode.POINTING || scrolls) mode = Mode.UNDECIDED
        if (fingers.size == 2) {
            pinchDistance = spread()
            startPinchDistance = pinchDistance
        }
    }

    /** One moment's positions. [isLast] is false when newer ones follow at once. */
    fun moved(touches: List<Touch>, time: Long, isLast: Boolean = true) {
        var total = Vec(0.0, 0.0)
        var hasMoved = false
        for (touch in touches) {
            val finger = fingers[touch.id] ?: continue
            if (touch.at == finger.last) continue
            hasMoved = true
            total += touch.at - finger.last
            finger.last = touch.at
        }
        if (hasMoved) {
            val delta = total * (1.0 / fingers.size)
            travel += delta.length
            when (fingers.size) {
                1 -> moveOne(delta, time)
                2 -> moveTwo(delta, time)
                3 -> moveThree()
            }
            lastTime = time
        }
        if (isLast) flush()
    }

    fun ended(id: Long, at: Vec, time: Long) {
        fingers.remove(id) ?: return
        if (fingers.isNotEmpty()) return
        hold?.cancel()
        flush()
        when (mode) {
            Mode.DRAGGING -> mac.release(Button.LEFT, 1)
            // Fingers that stopped before lifting meant to stop there.
            Mode.SCROLLING -> if (time - lastScrollAt < 100) startGlide() else velocity = Vec(0.0, 0.0)
            Mode.UNDECIDED -> if (time - beganAt < TAP_TIME && travel < TAP_TRAVEL) tapped(at, time)
            else -> {}
        }
        mode = Mode.UNDECIDED
    }

    fun cancelled() {
        hold?.cancel()
        flush()
        if (mode == Mode.DRAGGING) mac.release(Button.LEFT, 1)
        fingers.clear()
        mode = Mode.UNDECIDED
        releaseMouse()
    }

    /** The pad is going away. */
    fun stop() {
        cancelled()
        stopGlide()
    }

    private fun flush() {
        if (moved != Vec(0.0, 0.0)) mac.move(moved)
        if (scrolled != Vec(0.0, 0.0)) mac.scroll(scrolled)
        moved = Vec(0.0, 0.0)
        scrolled = Vec(0.0, 0.0)
    }

    // One finger

    private fun moveOne(delta: Vec, time: Long) {
        // After lifting one of two fingers, the other shouldn't start moving the pointer.
        if (mostFingers != 1 && mode != Mode.DRAGGING) return
        val finger = fingers.values.first()
        if (mode == Mode.UNDECIDED) {
            if (travel <= 2.5) return
            hold?.cancel()
            if (followsTap(beganAt, finger.start)) {
                beginDrag(finger.start)
            } else {
                mode = if (mac.isDirect) Mode.SCROLLING else Mode.POINTING
            }
        }
        when (mode) {
            Mode.SCROLLING -> scroll(delta, time)
            Mode.POINTING, Mode.DRAGGING ->
                if (mode == Mode.DRAGGING && mac.isDirect) {
                    mac.displayPoint(finger.last)?.let(mac::place)
                } else {
                    moved += delta * (gain(speed(delta.length, time)) * mac.pointerSpeed)
                }
            else -> {}
        }
    }

    /** Over the last few samples, because a single one is too short to time well. */
    private fun speed(distance: Double, time: Long): Double {
        recent.addLast(Step(lastTime, time, distance))
        while (time - recent.first().to > 16) recent.removeFirst()
        return recent.sumOf { it.distance } / seconds(recent.first().from, time)
    }

    private fun seconds(from: Long, to: Long) = max(to - from, 1) / 1000.0

    private fun followsTap(time: Long, at: Vec): Boolean {
        val tap = lastTap ?: return false
        return time - tap.time < DOUBLE_TAP_TIME && (at - tap.at).length < DOUBLE_TAP_DISTANCE
    }

    private fun beginDrag(at: Vec) {
        if (mac.isDirect) {
            // Beside the picture there is nothing under the finger to drag.
            val point = mac.displayPoint(at)
            if (point == null) {
                mode = Mode.IGNORING
                return
            }
            mac.place(point)
        }
        mode = Mode.DRAGGING
        mac.press(Button.LEFT, 1)
        mac.feel(isHeavy = true)
    }

    private fun tapped(at: Vec, time: Long) {
        if (mac.isDirect) mac.place(mac.displayPoint(at) ?: return)
        mac.feel(isHeavy = false)
        when (mostFingers) {
            1 -> {
                val count = if (followsTap(time, at)) min(lastTap!!.count + 1, 3) else 1
                lastTap = Tap(time, at, count)
                mac.click(Button.LEFT, count)
            }
            2 -> mac.click(Button.RIGHT, 1)
        }
    }

    // Two fingers

    private fun moveTwo(delta: Vec, time: Long) {
        val distance = spread()
        if (mode == Mode.UNDECIDED) {
            val pinched = abs(distance - startPinchDistance)
            if (pinched > 14 && pinched > travel) {
                mode = Mode.ZOOMING
                pinchDistance = distance
            } else if (travel > 4) {
                mode = Mode.SCROLLING
            }
        }
        if (mode == Mode.ZOOMING && pinchDistance > 0) {
            mac.zoom(distance / pinchDistance)
            pinchDistance = distance
        } else if (mode == Mode.SCROLLING) {
            scroll(delta, time)
        }
    }

    private fun spread(): Double {
        val (first, second) = fingers.values.map { it.last }
        return (first - second).length
    }

    private fun scroll(delta: Vec, time: Long) {
        val step = delta * 1.7
        scrolled += step
        lastScrollAt = time
        val elapsed = seconds(lastTime, time)
        // Screens report touches at very different rates, so what's kept depends on the time, not the count.
        val kept = 0.6.pow(elapsed * 120)
        velocity = velocity * kept + step * ((1 - kept) / elapsed)
    }

    private fun startGlide() {
        if (velocity.length <= 120) {
            velocity = Vec(0.0, 0.0)
            return
        }
        glide = clock.everyFrame { elapsed ->
            mac.scroll(velocity * elapsed)
            velocity *= 0.045.pow(elapsed)
            if (velocity.length < 12) stopGlide()
        }
    }

    private fun stopGlide() {
        glide?.cancel()
        glide = null
        velocity = Vec(0.0, 0.0)
    }

    // Three fingers

    private fun moveThree() {
        if (mode == Mode.IGNORING) return
        mode = Mode.SWIPING
        val move = fingers.values.fold(Vec(0.0, 0.0)) { sum, finger -> sum + (finger.last - finger.start) } * (1.0 / 3)
        if (max(abs(move.x), abs(move.y)) <= 36) return
        mode = Mode.IGNORING
        mac.feel(isHeavy = false)
        mac.gesture(
            // Pushing left brings in the space on the right, as on a Mac.
            if (abs(move.x) > abs(move.y)) if (move.x < 0) "space_right" else "space_left"
            else if (move.y < 0) "mission_control" else "app_expose",
        )
    }

    // A mouse, an attached trackpad, or a stylus on the picture

    private var mouseButtons = emptySet<Button>()
    private val pressed = mutableSetOf<Button>()
    private var clicks = 1
    private var lastPress: Tap? = null
    private var lastButton = Button.LEFT

    fun hovered(at: Vec) {
        if (mac.coversPicture) mac.displayPoint(at)?.let(mac::place)
    }

    fun wheeled(by: Vec) {
        stopGlide()
        mac.scroll(by)
    }

    /** [buttons] are the ones that are down now. */
    fun mouse(buttons: Set<Button>, at: Vec, time: Long) {
        val point = mac.displayPoint(at)
        point?.let(mac::place)
        val lifted = mouseButtons - buttons
        val landed = buttons - mouseButtons
        mouseButtons = buttons
        for (button in lifted) if (pressed.remove(button)) mac.release(button, clicks)
        for (button in landed) {
            stopGlide()
            // Beside the picture there is nothing to press.
            if (point == null && mac.coversPicture) continue
            val last = lastPress
            val follows = last != null && button == lastButton && time - last.time < 400 && (at - last.at).length < 6
            clicks = if (follows) min(clicks + 1, 3) else 1
            lastPress = Tap(time, at, clicks)
            lastButton = button
            pressed.add(button)
            mac.press(button, clicks)
        }
    }

    private fun releaseMouse() {
        pressed.forEach { mac.release(it, 1) }
        pressed.clear()
        mouseButtons = emptySet()
    }

    companion object {
        private const val TAP_TRAVEL = 9
        private const val TAP_TIME = 240
        private const val DOUBLE_TAP_TIME = 320
        private const val DOUBLE_TAP_DISTANCE = 40
        private const val HOLD_TIME = 420L

        /** Slow fingers get precision, fast fingers get distance. [speed] is in dp a second. */
        fun gain(speed: Double): Double {
            val t = ((speed - 40) / 1100).coerceIn(0.0, 1.0)
            return 0.85 + 3.1 * t * t * (3 - 2 * t)
        }
    }
}

private operator fun Vec.minus(other: Vec) = Vec(x - other.x, y - other.y)
private operator fun Vec.times(factor: Double) = Vec(x * factor, y * factor)
private val Vec.length get() = hypot(x, y)
