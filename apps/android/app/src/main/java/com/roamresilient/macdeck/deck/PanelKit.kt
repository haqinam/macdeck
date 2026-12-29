package com.roamresilient.macdeck.deck

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.MutableTransitionState
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.PathBuilder
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Popup
import androidx.compose.ui.window.PopupPositionProvider
import com.roamresilient.macdeck.design.Glass
import com.roamresilient.macdeck.design.Pressable
import com.roamresilient.macdeck.design.glass
import com.roamresilient.macdeck.design.reducesMotion
import com.roamresilient.macdeck.design.stageMotion
import kotlin.math.roundToInt

/** Second in line, but still readable when the light behind the glass is colorful. */
internal val quiet = Color.White.copy(alpha = 0.75f)

/** What a control is cut from: a little more light than the glass around it. */
internal val faint = Color.White.copy(alpha = 0.1f)

/** Text this large gets named lists instead of rows of icons. */
@Composable
internal fun usesLargeText() = LocalDensity.current.fontScale >= 1.5f

/** The last [value] that wasn't null, so what is leaving can still be drawn. */
@Composable
internal fun <T : Any> lastKnown(value: T?): T? {
    val holder = remember { arrayOfNulls<Any>(1) }
    if (value != null) holder[0] = value
    @Suppress("UNCHECKED_CAST")
    return holder[0] as T?
}

/** Opens a space for [value] when there is one, and closes it when there isn't. */
@Composable
internal fun <T : Any> Unfolding(value: T?, content: @Composable (T) -> Unit) {
    val reduceMotion = reducesMotion()
    val shown = lastKnown(value)
    AnimatedVisibility(
        visible = value != null,
        enter = fadeIn(stageMotion(reduceMotion)) + expandVertically(stageMotion(reduceMotion)),
        exit = fadeOut(stageMotion(reduceMotion)) + shrinkVertically(stageMotion(reduceMotion)),
    ) { if (shown != null) content(shown) }
}

/** Softens the edges where there is more to scroll to, so nothing looks finished when it isn't. */
internal fun Modifier.fadesAtEdges(scroll: ScrollState, depth: Dp = 22.dp) = this
    .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
    .drawWithContent {
        drawContent()
        val edge = depth.toPx().coerceAtMost(size.height / 3)
        val above = scroll.value.toFloat().coerceAtMost(edge)
        val below = (scroll.maxValue - scroll.value).toFloat().coerceIn(0f, edge)
        if (above > 0) drawRect(Brush.verticalGradient(listOf(Color.Transparent, Color.Black), 0f, above), size = Size(size.width, above), blendMode = BlendMode.DstIn)
        if (below > 0) {
            val top = size.height - below
            drawRect(Brush.verticalGradient(listOf(Color.Black, Color.Transparent), top, size.height), Offset(0f, top), Size(size.width, below), blendMode = BlendMode.DstIn)
        }
    }

/** Keeps one line of text whole by shrinking it, however large the person's text is. */
internal fun Modifier.shrinksToFit() = layout { measurable, constraints ->
    val whole = measurable.measure(Constraints())
    val scale = if (whole.width > constraints.maxWidth) constraints.maxWidth / whole.width.toFloat() else 1f
    layout((whole.width * scale).roundToInt(), (whole.height * scale).roundToInt()) {
        whole.placeWithLayer(0, 0) {
            scaleX = scale
            scaleY = scale
            transformOrigin = TransformOrigin(0f, 0f)
        }
    }
}

/** Rows of [columns] equal cells. */
@Composable
internal fun TileGrid(columns: Int, spacing: Dp, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    Layout(content, modifier) { measurables, constraints ->
        val gap = spacing.roundToPx()
        val cell = ((constraints.maxWidth - gap * (columns - 1)) / columns).coerceAtLeast(0)
        val rows = measurables.map { it.measure(Constraints(minWidth = cell, maxWidth = cell)) }.chunked(columns)
        val heights = rows.map { row -> row.maxOf { it.height } }
        layout(constraints.maxWidth, heights.sum() + gap * (rows.size - 1).coerceAtLeast(0)) {
            var y = 0
            rows.forEachIndexed { index, row ->
                row.forEachIndexed { column, tile -> tile.placeRelative(column * (cell + gap), y) }
                y += heights[index] + gap
            }
        }
    }
}

@Composable
internal fun Spinner(modifier: Modifier = Modifier) {
    val turn by rememberInfiniteTransition().animateFloat(0f, 360f, infiniteRepeatable(tween(900, easing = LinearEasing)))
    Canvas(modifier.size(14.dp)) {
        val line = 2.dp.toPx()
        val inset = Offset(line / 2, line / 2)
        val ring = Size(size.width - line, size.height - line)
        drawArc(Color.White.copy(alpha = 0.2f), 0f, 360f, false, inset, ring, style = Stroke(line))
        drawArc(Color.White, turn, 90f, false, inset, ring, style = Stroke(line, cap = StrokeCap.Round))
    }
}

/** Room for a menu's shadow, which its window would cut off. */
private val SHADOW = 14.dp

internal class MenuItem(val title: String, val icon: ImageVector, val color: Color = Color.White, val onClick: () -> Unit)

/** A small pane of choices beside the thing it was opened from. */
@Composable
internal fun GlassMenu(isOpen: Boolean, onDismiss: () -> Unit, vararg items: MenuItem) {
    val state = remember { MutableTransitionState(false) }
    state.targetState = isOpen
    if (!isOpen && !state.currentState) return

    var isAbove by remember { mutableStateOf(false) }
    val margin = with(LocalDensity.current) { SHADOW.roundToPx() }
    val place = remember(margin) { Beside(margin) { isAbove = it } }
    val reduceMotion = reducesMotion()
    BackHandler(isOpen, onDismiss)
    // It never takes the window's focus, because that would bring the system bars back.
    Popup(place, onDismiss) {
        val origin = TransformOrigin(0.5f, if (isAbove) 1f else 0f)
        AnimatedVisibility(
            state,
            Modifier.padding(SHADOW),
            enter = fadeIn(tween(120)) + if (reduceMotion) fadeIn() else scaleIn(spring(0.75f, 500f), 0.7f, origin),
            exit = fadeOut(tween(120)) + if (reduceMotion) fadeOut() else scaleOut(tween(120), 0.9f, origin),
        ) {
            Column(
                Modifier
                    .glass(RoundedCornerShape(22.dp), Glass.SOLID)
                    .width(IntrinsicSize.Max)
                    .widthIn(min = 168.dp, max = 280.dp)
                    .heightIn(max = 320.dp)
                    .verticalScroll(rememberScrollState())
                    .padding(6.dp)
            ) {
                for (item in items) {
                    Pressable({ onDismiss(); item.onClick() }, item.title, Modifier.fillMaxWidth()) {
                        Row(
                            Modifier.fillMaxWidth().heightIn(min = 46.dp).padding(horizontal = 14.dp),
                            Arrangement.spacedBy(14.dp),
                            Alignment.CenterVertically,
                        ) {
                            Text(item.title, Modifier.weight(1f), item.color, maxLines = 2, style = MaterialTheme.typography.bodyLarge)
                            Icon(item.icon, null, Modifier.size(20.dp), item.color)
                        }
                    }
                }
            }
        }
    }
}

/** Below what was pressed when there's room, and above it otherwise. The content brings its own margin. */
private class Beside(private val margin: Int, private val onPlace: (isAbove: Boolean) -> Unit) : PopupPositionProvider {
    override fun calculatePosition(anchorBounds: IntRect, windowSize: IntSize, layoutDirection: LayoutDirection, popupContentSize: IntSize): IntOffset {
        val lift = margin / 2
        val below = anchorBounds.bottom - lift
        val above = anchorBounds.top + lift - popupContentSize.height
        val isAbove = below + popupContentSize.height > windowSize.height && above >= 0
        onPlace(isAbove)
        return IntOffset(
            (anchorBounds.center.x - popupContentSize.width / 2).coerceIn(0, maxOf(windowSize.width - popupContentSize.width, 0)),
            if (isAbove) above else below.coerceIn(0, maxOf(windowSize.height - popupContentSize.height, 0)),
        )
    }
}

/** Shapes Material has no icon for. */
internal object PanelIcons {
    val playPause = icon("PlayPause") {
        path(fill = SolidColor(Color.White), stroke = SolidColor(Color.White), strokeLineWidth = 1.6f, strokeLineCap = StrokeCap.Round, strokeLineJoin = StrokeJoin.Round) {
            moveTo(3.4f, 6.4f); lineTo(3.4f, 17.6f); lineTo(11.6f, 12f); close()
        }
        path(stroke = SolidColor(Color.White), strokeLineWidth = 2.6f, strokeLineCap = StrokeCap.Round) {
            moveTo(15.6f, 6.9f); lineTo(15.6f, 17.1f)
            moveTo(20.4f, 6.9f); lineTo(20.4f, 17.1f)
        }
    }
    val leftHalf = window(5f, 7f, 11.5f, 17f)
    val rightHalf = window(12.5f, 7f, 19f, 17f)
    val fill = window(5f, 7f, 19f, 17f)
    val center = window(8f, 9.2f, 16f, 14.8f)

    /** A screen, with the part a window would take filled in. */
    private fun window(left: Float, top: Float, right: Float, bottom: Float) = icon("Window") {
        path(stroke = SolidColor(Color.White), strokeLineWidth = 1.7f) { box(2.6f, 4.6f, 21.4f, 19.4f, 3.4f) }
        path(fill = SolidColor(Color.White)) { box(left, top, right, bottom, 1.4f) }
    }

    private fun PathBuilder.box(left: Float, top: Float, right: Float, bottom: Float, radius: Float) {
        moveTo(left + radius, top)
        lineTo(right - radius, top); arcTo(radius, radius, 0f, false, true, right, top + radius)
        lineTo(right, bottom - radius); arcTo(radius, radius, 0f, false, true, right - radius, bottom)
        lineTo(left + radius, bottom); arcTo(radius, radius, 0f, false, true, left, bottom - radius)
        lineTo(left, top + radius); arcTo(radius, radius, 0f, false, true, left + radius, top)
        close()
    }

    private fun icon(name: String, draw: ImageVector.Builder.() -> Unit) =
        ImageVector.Builder(name, 24.dp, 24.dp, 24f, 24f).apply(draw).build()
}
