package com.roamresilient.macdeck.deck

import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.coerceIn
import androidx.compose.ui.unit.dp
import com.roamresilient.macdeck.app.LocalControls
import com.roamresilient.macdeck.app.LocalSession
import com.roamresilient.macdeck.design.reducesMotion
import com.roamresilient.macdeck.link.MacSession
import kotlin.math.min
import com.roamresilient.macdeck.input.Modifier as Key

val CREASE_HEIGHT = 48.dp

/** The strip along the fold: modifiers on the left, keyboard and controls on the right. */
@Composable
fun Crease(modifier: Modifier = Modifier, isCompact: Boolean = false) {
    val session = LocalSession.current
    val controls = LocalControls.current
    val spacing = if (isCompact) 2.dp else 4.dp
    BoxWithConstraints(modifier.fillMaxWidth().height(CREASE_HEIGHT).padding(horizontal = 6.dp - spacing / 2)) {
        // The gaps belong to the keys, so there's nowhere to miss.
        val width = (maxWidth / 8).coerceIn(36.dp, 52.dp + spacing)
        Row(Modifier.fillMaxHeight()) {
            EscapeKey(width, spacing)
            for (key in listOf(Key.CTRL, Key.OPT, Key.CMD, Key.SHIFT)) ModifierKey(key, width, spacing)
            Spacer(Modifier.weight(1f))
            AssistantKey(width, spacing)
            CreaseKey("Keyboard", if (controls.typing) "Showing" else "Hidden", width, spacing, onClick = { controls.typing = !controls.typing }) { ink ->
                with(if (controls.typing) KeyGlyph.KEYBOARD_DOWN else KeyGlyph.KEYBOARD) { draw(GLYPH, ink) }
            }
            CreaseKey("Controls", if (controls.showsDeck) "Showing" else "Hidden", width, spacing, onClick = { controls.showsDeck = !controls.showsDeck }) { ink ->
                with(if (controls.showsDeck) KeyGlyph.GRID_LIT else KeyGlyph.GRID) { draw(GLYPH, ink) }
            }
        }
    }
}

private val GLYPH = 21.dp

@Composable
private fun EscapeKey(width: Dp, spacing: Dp) {
    val session = LocalSession.current
    val measurer = rememberTextMeasurer()
    val density = LocalDensity.current
    val word = remember(density) {
        // It grows with the person's text, as far as the key allows.
        val size = with(density) { (16.dp * min(fontScale, 1.2f)).toSp() }
        measurer.measure("esc", TextStyle(fontSize = size, fontWeight = FontWeight.Medium))
    }
    CreaseKey("Escape", null, width, spacing, onClick = { session.tapKey("Escape") }) { ink ->
        drawText(word, ink, Offset(center.x - word.size.width / 2f, center.y - word.size.height / 2f))
    }
}

/** Tap once for the next key, twice to keep it on. */
@Composable
private fun ModifierKey(key: Key, width: Dp, spacing: Dp) {
    val session = LocalSession.current
    val isLocked = key in session.locked
    CreaseKey(key.title, session.describe(key), width, spacing, isLit = key in session.activeModifiers, onClick = { session.toggle(key) }) { ink ->
        KeyGlyph.of(key)?.run { draw(GLYPH, ink) }
        if (isLocked) drawCircle(ink, 2.dp.toPx(), center + Offset(0f, 14.dp.toPx()))
    }
}

internal fun MacSession.describe(key: Key) = when (key) {
    in locked -> "Locked"
    in latched -> "On for the next key"
    else -> "Off"
}

@Composable
private fun AssistantKey(width: Dp, spacing: Dp) {
    val session = LocalSession.current
    val controls = LocalControls.current
    val task = session.assistant?.task
    val state = when {
        task == null -> null
        task.ask != null -> "Waiting for you"
        task.isOver -> "Finished"
        else -> "Working"
    }
    val pulse = if (task?.isWorking == true && !reducesMotion()) {
        rememberInfiniteTransition().animateFloat(1f, 0.35f, infiniteRepeatable(tween(800, easing = LinearEasing), RepeatMode.Reverse))
    } else null
    CreaseKey("Ask Your Mac", state, width, spacing, onClick = { controls.toggleAssistant(hasTask = task != null) }) { ink ->
        with(KeyGlyph.SPARKLES) { draw(GLYPH, ink.copy(alpha = pulse?.value ?: 1f)) }
        if (task?.ask != null) drawCircle(ink, 3.5.dp.toPx(), center + Offset(12.dp.toPx(), -10.dp.toPx()))
    }
}

/** Keys light up white, like a backlit key. Color stays on the Mac's side of the fold. */
@Composable
private fun CreaseKey(
    label: String,
    state: String?,
    width: Dp,
    spacing: Dp,
    isLit: Boolean = false,
    onClick: () -> Unit,
    legend: DrawScope.(ink: Color) -> Unit,
) {
    val touches = remember { MutableInteractionSource() }
    val isPressed by touches.collectIsPressedAsState()
    val isHovered by touches.collectIsHoveredAsState()
    // It lights at once, and takes its time to go out.
    val light by animateFloatAsState(if (isLit || isPressed) 1f else 0f, if (isLit || isPressed) snap() else tween(180))
    val glow by animateFloatAsState(if (isLit) 1f else 0f, tween(180))
    Box(
        // The whole height of the strip is the target.
        Modifier
            .width(width)
            .fillMaxHeight()
            .clickable(touches, indication = null, role = Role.Button, onClick = onClick)
            .semantics {
                contentDescription = label
                if (state != null) stateDescription = state
            }
            .drawBehind {
                val key = Size(size.width - spacing.toPx(), 40.dp.toPx())
                fun capsule(grownBy: Float, color: Color) = drawRoundRect(
                    color,
                    Offset(center.x - key.width / 2 - grownBy, center.y - key.height / 2 - grownBy),
                    Size(key.width + 2 * grownBy, key.height + 2 * grownBy),
                    CornerRadius(key.height / 2 + grownBy),
                )
                if (glow > 0f) for (step in 1..14) capsule(step * 0.7.dp.toPx(), Color.White.copy(alpha = 0.026f * glow))
                if (light > 0f) capsule(0f, Color.White.copy(alpha = light))
                else if (isHovered) capsule(0f, Color.White.copy(alpha = 0.12f))
                legend(lerp(Color.White, Color.Black, light))
            },
    )
}
