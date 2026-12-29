package com.roamresilient.macdeck.deck

import android.view.HapticFeedbackConstants
import android.view.View
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.input.pointer.PointerId
import androidx.compose.ui.input.pointer.changedToDownIgnoreConsumed
import androidx.compose.ui.input.pointer.changedToUpIgnoreConsumed
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import com.roamresilient.macdeck.app.LocalSession
import com.roamresilient.macdeck.design.Glass
import com.roamresilient.macdeck.design.glass
import com.roamresilient.macdeck.link.MacSession
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlin.math.max
import com.roamresilient.macdeck.input.Modifier as Key

/** [width] is in ordinary keys. */
internal class KeyCap(
    val code: String,
    val label: String,
    val shifted: String? = null,
    val width: Float = 1f,
    val glyph: KeyGlyph? = null,
    val modifier: Key? = null,
)

private fun letters(text: String) = text.map { KeyCap("Key$it", it.toString()) }

/** Every row is 14.5 keys wide, so the arrows line up. */
internal val macKeyRows: List<List<KeyCap>> = listOf(
    listOf(KeyCap("Backquote", "`", "~")) +
        "1234567890".zip("!@#$%^&*()") { digit, shifted -> KeyCap("Digit$digit", digit.toString(), shifted.toString()) } +
        listOf(KeyCap("Minus", "-", "_"), KeyCap("Equal", "=", "+"), KeyCap("Backspace", "delete", width = 1.5f, glyph = KeyGlyph.BACKSPACE)),
    listOf(KeyCap("Tab", "tab", width = 1.5f, glyph = KeyGlyph.TAB)) +
        letters("QWERTYUIOP") +
        listOf(KeyCap("BracketLeft", "[", "{"), KeyCap("BracketRight", "]", "}"), KeyCap("Backslash", "\\", "|")),
    listOf(KeyCap("Escape", "esc", width = 1.75f)) +
        letters("ASDFGHJKL") +
        listOf(KeyCap("Semicolon", ";", ":"), KeyCap("Quote", "'", "\""), KeyCap("Enter", "return", width = 1.75f, glyph = KeyGlyph.RETURN)),
    listOf(KeyCap("ShiftLeft", "shift", width = 2.25f, glyph = KeyGlyph.SHIFT, modifier = Key.SHIFT)) +
        letters("ZXCVBNM") +
        listOf(
            KeyCap("Comma", ",", "<"), KeyCap("Period", ".", ">"), KeyCap("Slash", "/", "?"),
            KeyCap("ArrowUp", "up", glyph = KeyGlyph.UP), KeyCap("Delete", "forward delete", width = 1.25f, glyph = KeyGlyph.DELETE),
        ),
    listOf(
        KeyCap("Fn", "fn", modifier = Key.FN),
        KeyCap("ControlLeft", "control", glyph = KeyGlyph.CONTROL, modifier = Key.CTRL),
        KeyCap("AltLeft", "option", glyph = KeyGlyph.OPTION, modifier = Key.OPT),
        KeyCap("MetaLeft", "command", width = 1.35f, glyph = KeyGlyph.COMMAND, modifier = Key.CMD),
        KeyCap("Space", "space", width = 5.3f),
        KeyCap("MetaRight", "command", width = 1.35f, glyph = KeyGlyph.COMMAND, modifier = Key.CMD),
        KeyCap("ArrowLeft", "left", width = 1.25f, glyph = KeyGlyph.LEFT),
        KeyCap("ArrowDown", "down", glyph = KeyGlyph.DOWN),
        KeyCap("ArrowRight", "right", width = 1.25f, glyph = KeyGlyph.RIGHT),
    ),
)

/** A full Mac keyboard on one slab of glass. The space bar doubles as a small trackpad. */
@Composable
fun MacKeyboard(legendLight: Float, modifier: Modifier = Modifier) {
    val session = LocalSession.current
    val scope = rememberCoroutineScope()
    val density = LocalDensity.current.density
    val typist = remember(session, density) { Typist(session, scope, density) }
    // Every key reaches to the middle of the gaps around it, so a finger between two keys still presses one.
    Column(modifier.glass(RoundedCornerShape(28.dp), Glass.CLEAR).padding(5.5.dp)) {
        for (row in macKeyRows) {
            Row(Modifier.weight(1f)) {
                for (key in row) Cap(key, typist, legendLight, Modifier.weight(key.width).fillMaxHeight())
            }
        }
        // Android gives a key's tick only through a view.
        AndroidView(::View, Modifier.size(0.dp), update = { typist.view = it })
    }
}

/** What a key does. Only the newest key repeats, as on any keyboard. */
private class Typist(private val session: MacSession, private val scope: CoroutineScope, private val density: Float) {
    var view: View? = null
    private var repeating: Pair<KeyCap, Job>? = null

    fun press(key: KeyCap) {
        if (session.preferences.haptics) view?.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
        repeating?.second?.cancel()
        repeating = null
        if (key.modifier != null) {
            session.toggle(key.modifier)
            return
        }
        // The space bar waits for the finger to lift, because it may be about to move the pointer.
        if (key.code == "Space") return
        session.tapKey(key.code)
        repeating = key to scope.launch {
            delay(420)
            while (isActive) {
                session.tapKey(key.code)
                delay(38)
            }
        }
    }

    fun space() = session.tapKey("Space")

    fun glide(by: Offset) {
        val gain = 1.9 * session.preferences.pointerSpeed / density
        session.movePointer(by.x * gain, by.y * gain)
    }

    fun letGo(key: KeyCap) {
        if (repeating?.first !== key) return
        repeating?.second?.cancel()
        repeating = null
    }
}

@Composable
private fun Cap(key: KeyCap, typist: Typist, legendLight: Float, modifier: Modifier) {
    val session = LocalSession.current
    val scope = rememberCoroutineScope()
    val press = remember { Animatable(0f) }
    var isGliding by remember { mutableStateOf(false) }
    val isOn = key.modifier != null && key.modifier in session.activeModifiers
    val on by animateFloatAsState(if (isOn) 1f else 0f, spring(stiffness = 1200f))
    val usesShift = Key.SHIFT in session.activeModifiers
    val legend = rememberLegend(key)
    val corners = remember(key) { corners(key) }

    Box(
        modifier
            .pointerInput(key, typist) {
                val fingers = mutableSetOf<PointerId>()
                var start = Offset.Zero
                fun letGo() {
                    typist.letGo(key)
                    fingers.clear()
                    isGliding = false
                    scope.launch { press.animateTo(0f, spring(dampingRatio = 0.7f, stiffness = 500f)) }
                }
                try {
                    awaitPointerEventScope {
                        while (true) {
                            for (change in awaitPointerEvent().changes) {
                                if (change.changedToDownIgnoreConsumed()) {
                                    // A second thumb can land on a key before the first has left it.
                                    fingers.add(change.id)
                                    if (fingers.size == 1) start = change.position
                                    typist.press(key)
                                    scope.launch { press.snapTo(1f) }
                                } else if (change.id in fingers && change.changedToUpIgnoreConsumed()) {
                                    fingers.remove(change.id)
                                    // A touch that Android takes away arrives already used.
                                    if (key.code == "Space" && !isGliding && !change.isConsumed) typist.space()
                                    if (fingers.isEmpty()) letGo()
                                } else if (key.code == "Space" && change.id == fingers.firstOrNull()) {
                                    if (isGliding) typist.glide(change.position - change.previousPosition)
                                    else if ((change.position - start).getDistance() > 10.dp.toPx()) isGliding = true
                                }
                                change.consume()
                            }
                        }
                    }
                } finally {
                    if (fingers.isNotEmpty()) letGo()
                }
            }
            .semantics {
                contentDescription = key.label
                role = Role.Button
                if (key.modifier != null) stateDescription = session.describe(key.modifier)
                onClick {
                    typist.press(key)
                    if (key.code == "Space") typist.space()
                    typist.letGo(key)
                    true
                }
            }
            .drawBehind {
                val pressed = press.value
                val lit = max(pressed, on).coerceIn(0f, 1f)
                // Light spills onto the keys around, where it shows past a finger.
                if (pressed > 0f) {
                    val radius = size.minDimension * 0.75f + 34.dp.toPx()
                    drawCircle(Brush.radialGradient(listOf(Color.White.copy(alpha = 0.34f * pressed.coerceAtMost(1f)), Color.Transparent), radius = radius), radius)
                }
                scale(1 - 0.05f * pressed) {
                    drawCap(lit, corners)
                    val ink = lerp(Color.White, Color.Black, lit).copy(alpha = 0.35f + 0.65f * legendLight)
                    if (key.code == "Space") {
                        val bar = Size(34.dp.toPx(), 3.dp.toPx())
                        val strength = if (isGliding) 1f else 0.4f
                        drawRoundRect(ink.copy(alpha = ink.alpha * strength), center - Offset(bar.width / 2, bar.height / 2), bar, CornerRadius(bar.height / 2))
                    } else if (key.glyph != null) {
                        with(key.glyph) { draw(21.dp, ink, glow = legendLight * (1 - lit)) }
                    } else {
                        drawLegend(legend, ink, glow = legendLight * (1 - lit), usesShift)
                    }
                }
            },
    )
}

private val gap = 5.dp

/** Keys in the slab's corners follow its curve. */
private fun DrawScope.drawCap(lit: Float, corners: List<Float>) {
    fun outline(inset: Float) = Path().apply {
        val (topLeft, topRight, bottomRight, bottomLeft) = corners.map { CornerRadius(it.dp.toPx() - inset) }
        val edge = gap.toPx() / 2 + inset
        addRoundRect(RoundRect(edge, edge, size.width - edge, size.height - edge, topLeft, topRight, bottomRight, bottomLeft))
    }
    drawPath(outline(0f), Color.White.copy(alpha = 0.1f + 0.9f * lit))
    val line = 0.75.dp.toPx()
    drawPath(outline(line / 2), Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.28f), Color.White.copy(alpha = 0.04f))), style = Stroke(line))
}

private fun corners(key: KeyCap): List<Float> {
    val slab = listOf(macKeyRows.first().first(), macKeyRows.first().last(), macKeyRows.last().last(), macKeyRows.last().first())
    return slab.map { if (it === key) 20f else 11f }
}

/** What's written on a key. Its size belongs to the key, not to the text size the person chose, which couldn't fit. */
@Composable
private fun rememberLegend(key: KeyCap): List<TextLayoutResult> {
    val measurer = rememberTextMeasurer()
    val density = LocalDensity.current
    return remember(key, density) {
        if (key.glyph != null || key.code == "Space") return@remember emptyList()
        val size = if (key.shifted != null) 14 else if (key.label.length > 1) 13 else 18
        val style = TextStyle(fontSize = with(density) { size.dp.toSp() }, fontWeight = FontWeight.Medium)
        listOfNotNull(key.shifted, key.label).map { measurer.measure(it, style) }
    }
}

private fun DrawScope.drawLegend(lines: List<TextLayoutResult>, ink: Color, glow: Float, usesShift: Boolean) {
    // Two lines sit closer than text usually does.
    val step = 16.dp.toPx()
    lines.forEachIndexed { index, line ->
        val isBright = lines.size == 1 || (index == 0) == usesShift
        val y = center.y + (index - (lines.size - 1) / 2f) * step
        drawText(
            line,
            color = if (isBright) ink else ink.copy(alpha = ink.alpha * 0.55f),
            topLeft = Offset(center.x - line.size.width / 2f, y - line.size.height / 2f),
            shadow = Shadow(Color.White.copy(alpha = 0.55f * glow), blurRadius = 10.dp.toPx()),
        )
    }
}
