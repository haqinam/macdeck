package com.roamresilient.macdeck.input

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Rect
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.Choreographer
import android.view.HapticFeedbackConstants
import android.view.InputDevice
import android.view.MotionEvent
import android.view.PointerIcon.TYPE_NULL
import android.view.View
import android.view.ViewConfiguration
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.PointerEvent
import androidx.compose.ui.input.pointer.PointerIcon
import androidx.compose.ui.input.pointer.PointerInputChange
import androidx.compose.ui.input.pointer.PointerType
import androidx.compose.ui.input.pointer.changedToDownIgnoreConsumed
import androidx.compose.ui.input.pointer.changedToUpIgnoreConsumed
import androidx.compose.ui.input.pointer.motionEventSpy
import androidx.compose.ui.input.pointer.pointerHoverIcon
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import com.roamresilient.macdeck.link.MacSession
import com.roamresilient.macdeck.link.MacSession.Button
import com.roamresilient.macdeck.link.Vec
import com.roamresilient.macdeck.stage.TouchPadTarget
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import kotlin.math.min

/** A multi-touch surface that behaves like a Mac trackpad, or like touching the Mac's screen directly. */
@OptIn(ExperimentalComposeUiApi::class)
@Composable
fun TouchPad(session: MacSession, target: TouchPadTarget?, modifier: Modifier = Modifier, coversPicture: Boolean = false) {
    val density = LocalDensity.current.density
    val scope = rememberCoroutineScope()
    val pad = remember(session, density) { Pad(session, density, Bloom(scope)) }
    pad.target = target
    pad.coversPicture = coversPicture
    DisposableEffect(pad) { onDispose { pad.gestures.stop() } }

    Box(
        modifier
            .clipToBounds()
            .drawBehind {
                // Light under the fingertip, so the glass answers a touch before the Mac does.
                val strength = pad.bloom.strength.value
                if (strength > 0f && !pad.coversPicture) {
                    val light = Brush.radialGradient(
                        0f to Color.White.copy(alpha = 0.26f * strength),
                        0.4f to Color.White.copy(alpha = 0.07f * strength),
                        1f to Color.Transparent,
                        center = pad.bloom.center, radius = 95.dp.toPx(),
                    )
                    drawCircle(light, 95.dp.toPx(), pad.bloom.center)
                }
            }
            // The Mac's own pointer is drawn in the picture, so Android's would be a second one.
            .then(if (coversPicture) Modifier.pointerHoverIcon(PointerIcon(TYPE_NULL)) else Modifier)
            .onGloballyPositioned { pad.origin = it.positionInRoot() }
            .motionEventSpy(pad::saw)
            .pointerInput(pad) { awaitPointerEventScope { while (true) pad.handle(awaitPointerEvent()) } }
            .semantics {
                contentDescription = "Trackpad"
                onClick {
                    session.click()
                    true
                }
            },
    ) {
        AndroidView(factory = { PadView(it).also { view -> pad.view = view } }, modifier = Modifier.matchParentSize(), update = {
            it.keepsEdges = !coversPicture
        })
    }
}

/** Stands for the pad where Android needs a view. It takes no touches itself. */
@SuppressLint("ViewConstructor")
private class PadView(context: Context) : View(context) {
    /** A swipe that starts at the pad's edge should move the pointer, not go back. Over the picture, going back wins. */
    var keepsEdges = false
        set(value) {
            if (field == value) return
            field = value
            keepEdges()
        }

    init {
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
    }

    override fun onLayout(changed: Boolean, left: Int, top: Int, right: Int, bottom: Int) {
        super.onLayout(changed, left, top, right, bottom)
        if (changed) keepEdges()
    }

    private fun keepEdges() {
        if (Build.VERSION.SDK_INT >= 29) systemGestureExclusionRects = if (keepsEdges) listOf(Rect(0, 0, width, height)) else emptyList()
    }
}

private class Bloom(private val scope: CoroutineScope) {
    var center by mutableStateOf(Offset.Zero)
        private set
    val strength = Animatable(0f)
    private var isOn = false

    fun light(at: Offset) {
        center = at
        if (isOn) return
        isOn = true
        scope.launch { strength.snapTo(1f) }
    }

    fun fade() {
        if (!isOn) return
        isOn = false
        scope.launch { strength.animateTo(0f, tween(600)) }
    }
}

/** Reads Android's events, and does what the gestures say. */
@OptIn(ExperimentalComposeUiApi::class)
private class Pad(private val session: MacSession, private val density: Float, val bloom: Bloom) : TouchPadGestures.Mac {
    val gestures = TouchPadGestures(this, FrameClock)
    var view: View? = null
    var target: TouchPadTarget? = null
    var origin = Offset.Zero
    override var coversPicture = false

    override val isDirect get() = coversPicture && session.preferences.touchesDirectly
    override val pointerSpeed get() = session.preferences.pointerSpeed.toDouble()

    override fun displayPoint(at: Vec): Vec? =
        view?.let { target?.displayPoint((at.x * density).toFloat(), (at.y * density).toFloat(), it) }

    override fun place(point: Vec) = session.placePointer(point)
    override fun move(by: Vec) = session.movePointer(by.x, by.y)
    override fun scroll(by: Vec) = session.scroll(by.x, by.y)
    override fun zoom(factor: Double) { target?.zoomBy(factor.toFloat()) }
    override fun click(button: Button, count: Int) = session.click(button, count)
    override fun press(button: Button, count: Int) = session.press(button, count)
    override fun release(button: Button, count: Int) = session.release(button, count)
    override fun gesture(name: String) = session.gesture(name)
    override fun feel(isHeavy: Boolean) {
        if (!session.preferences.haptics) return
        view?.performHapticFeedback(if (isHeavy) HapticFeedbackConstants.LONG_PRESS else HapticFeedbackConstants.CONTEXT_CLICK)
    }

    private fun Offset.toDp() = Vec(x.toDouble() / density, y.toDouble() / density)

    // Compose splits touches between the controls they landed on, so a finger on ⌘ is never taken for one on the pad.
    // It doesn't say everything a mouse does, though, so a mouse is read from Android's own event, seen just before.

    private var isMouse = false
    private var isTrackpadGesture = false
    private var isPalm = false

    fun saw(event: MotionEvent) {
        isMouse = event.isFromSource(InputDevice.SOURCE_MOUSE)
        // A palm that Android has recognized was never meant.
        isPalm = event.actionMasked == MotionEvent.ACTION_POINTER_UP && event.flags and MotionEvent.FLAG_CANCELED != 0
        if (isMouse) {
            mouse(event)
        } else if (event.actionMasked == MotionEvent.ACTION_DOWN) {
            // Without this, Android holds moves back until the next frame.
            view?.requestUnbufferedDispatch(event)
        }
    }

    fun handle(event: PointerEvent) {
        val changes = event.changes
        // Compose reports a cancelled touch as one that was lifted and already used.
        val isCancelled = changes.any { it.changedToUpIgnoreConsumed() && (it.isConsumed || isPalm) }
        if (isCancelled) {
            gestures.cancelled()
            bloom.fade()
        } else if (!isMouse) {
            val (stylus, fingers) = changes.partition { coversPicture && (it.type == PointerType.Stylus || it.type == PointerType.Eraser) }
            stylus.forEach(::point)
            if (fingers.isNotEmpty()) touch(fingers)
        }
        changes.forEach { it.consume() }
    }

    private fun touch(changes: List<PointerInputChange>) {
        for (change in changes) if (change.changedToDownIgnoreConsumed()) gestures.began(change.id.value, change.position.toDp(), change.uptimeMillis)
        val moving = changes.filter { it.pressed && it.previousPressed }
        moving.firstOrNull()?.historical?.forEachIndexed { index, moment ->
            val touches = moving.mapNotNull { change ->
                change.historical.getOrNull(index)?.let { TouchPadGestures.Touch(change.id.value, it.position.toDp()) }
            }
            gestures.moved(touches, moment.uptimeMillis, isLast = false)
        }
        moving.firstOrNull()?.let { first ->
            gestures.moved(moving.map { TouchPadGestures.Touch(it.id.value, it.position.toDp()) }, first.uptimeMillis)
        }
        for (change in changes) if (change.changedToUpIgnoreConsumed()) gestures.ended(change.id.value, change.position.toDp(), change.uptimeMillis)
        val finger = changes.firstOrNull { it.pressed }
        if (finger != null) bloom.light(finger.position) else bloom.fade()
    }

    /** A stylus on the picture points exactly, like a mouse. Elsewhere it is one more finger. */
    private fun point(change: PointerInputChange) {
        val at = change.position.toDp()
        if (change.pressed || change.previousPressed) {
            gestures.mouse(if (change.pressed) setOf(Button.LEFT) else emptySet(), at, change.uptimeMillis)
        } else {
            gestures.hovered(at)
        }
    }

    private fun mouse(event: MotionEvent) {
        fun position(index: Int) = Offset(event.getX(index) - origin.x, event.getY(index) - origin.y).toDp()
        fun id(index: Int) = event.getPointerId(index).toLong()
        val index = event.actionIndex
        val action = event.actionMasked
        // An attached trackpad scrolls and pinches with fingers that press no button.
        if (action == MotionEvent.ACTION_DOWN) isTrackpadGesture = event.buttonState == 0
        when (action) {
            MotionEvent.ACTION_HOVER_ENTER, MotionEvent.ACTION_HOVER_MOVE -> gestures.hovered(position(0))
            MotionEvent.ACTION_SCROLL -> {
                val scale = ViewConfiguration.get(view?.context ?: return)
                gestures.wheeled(Vec(
                    -event.getAxisValue(MotionEvent.AXIS_HSCROLL).toDouble() * scale.scaledHorizontalScrollFactor / density,
                    event.getAxisValue(MotionEvent.AXIS_VSCROLL).toDouble() * scale.scaledVerticalScrollFactor / density,
                ))
            }
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN ->
                if (isTrackpadGesture) gestures.began(id(index), position(index), event.eventTime, scrolls = true)
                else gestures.mouse(buttons(event), position(0), event.eventTime)
            MotionEvent.ACTION_MOVE, MotionEvent.ACTION_BUTTON_PRESS, MotionEvent.ACTION_BUTTON_RELEASE ->
                if (isTrackpadGesture) gestures.moved(List(event.pointerCount) { TouchPadGestures.Touch(id(it), position(it)) }, event.eventTime)
                else gestures.mouse(buttons(event), position(0), event.eventTime)
            MotionEvent.ACTION_UP, MotionEvent.ACTION_POINTER_UP ->
                if (isTrackpadGesture) gestures.ended(id(index), position(index), event.eventTime)
                else gestures.mouse(emptySet(), position(0), event.eventTime)
        }
    }

    private fun buttons(event: MotionEvent) = buildSet {
        if (event.isButtonPressed(MotionEvent.BUTTON_PRIMARY)) add(Button.LEFT)
        if (event.isButtonPressed(MotionEvent.BUTTON_SECONDARY)) add(Button.RIGHT)
        if (event.isButtonPressed(MotionEvent.BUTTON_TERTIARY)) add(Button.MIDDLE)
    }
}

private object FrameClock : TouchPadGestures.Clock {
    private val handler by lazy { Handler(Looper.getMainLooper()) }

    override fun after(milliseconds: Long, action: () -> Unit): TouchPadGestures.Timer {
        val run = Runnable(action)
        handler.postDelayed(run, milliseconds)
        return TouchPadGestures.Timer { handler.removeCallbacks(run) }
    }

    override fun everyFrame(step: (Double) -> Unit): TouchPadGestures.Timer {
        val choreographer = Choreographer.getInstance()
        val frame = object : Choreographer.FrameCallback {
            var last = 0L
            var isRunning = true

            override fun doFrame(now: Long) {
                val elapsed = if (last == 0L) 1.0 / 120 else min((now - last) / 1e9, 0.05)
                last = now
                step(elapsed)
                if (isRunning) choreographer.postFrameCallback(this)
            }
        }
        choreographer.postFrameCallback(frame)
        return TouchPadGestures.Timer {
            frame.isRunning = false
            choreographer.removeFrameCallback(frame)
        }
    }
}
