package com.roamresilient.macdeck.design

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.CacheDrawScope
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Canvas
import androidx.compose.ui.graphics.ClipOp
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.ImageShader
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PointMode
import androidx.compose.ui.graphics.ShaderBrush
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.addOutline
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.unit.dp
import com.roamresilient.macdeck.link.MacSession
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.random.Random

/** Where a pane is across the window, which decides the light that reaches it. In steps, so a moving pane isn't redrawn for nothing. */
internal class Place {
    var left by mutableStateOf(0f)
    var right by mutableStateOf(1f)
}

/** Eight colors that drift to the next eight. They're read while drawing, so nothing recomposes as the light changes. */
@Stable
internal class Light(colors: List<Color>) {
    private var from = colors.vivid()
    private var to = from
    private val progress = Animatable(1f)

    fun color(index: Int): Color = lerp(from[index], to[index], progress.value)

    /** The light along the picture's bottom edge, from 0 at its left to 1 at its right. */
    fun along(x: Float): Color = blend(x) { color(4 + it) }

    suspend fun follow(colors: List<Color>) {
        val next = colors.vivid()
        if (next == to) return
        val now = List(8) { color(it) }
        progress.snapTo(0f)
        from = now
        to = next
        progress.animateTo(1f, tween(500))
    }

    private fun List<Color>.vivid(): List<Color> = (if (size == 8) this else dawn).map(::vivid)
}

/** An average of a whole corner of the screen comes out gray, so it gets its color back. */
private fun vivid(color: Color): Color {
    val gray = 0.213f * color.red + 0.715f * color.green + 0.072f * color.blue
    fun channel(value: Float) = (gray + (value - gray) * 1.5f + 0.04f).coerceIn(0f, 1f)
    return Color(channel(color.red), channel(color.green), channel(color.blue))
}

/** Four colors laid out from 0 to 1, eased so that no edge shows between them. */
private inline fun blend(x: Float, color: (Int) -> Color): Color {
    val at = x.coerceIn(0f, 1f) * 3
    val index = at.toInt().coerceAtMost(2)
    return lerp(color(index), color(index + 1), (1 - cos((at - index) * PI.toFloat())) / 2)
}

internal val LocalAmbience = staticCompositionLocalOf { Light(dawn) }

/** Lights every pane of glass inside it with the colors on the Mac's screen. */
@Composable
fun ProvideLight(colors: List<Color> = dawn, content: @Composable () -> Unit) {
    CompositionLocalProvider(LocalAmbience provides rememberLight(colors), content = content)
}

@Composable
internal fun rememberLight(colors: List<Color>): Light {
    val light = remember { Light(colors) }
    LaunchedEffect(colors) { light.follow(colors) }
    return light
}

/** Light leaving the picture's edge. It's strongest there and dies away smoothly toward the far side. */
internal fun CacheDrawScope.spill(light: Light, edge: Float, isSideways: Boolean): DrawScope.(Float) -> Unit {
    val width = size.width
    val height = size.height
    val along = if (isSideways) Offset(0f, height) else Offset(width, 0f)
    val across = if (isSideways) Offset(width, 0f) else Offset(0f, height)

    // Beside a book's picture, only its near side gives light.
    fun near(index: Int) = when {
        !isSideways -> light.color(4 + index)
        index < 2 -> lerp(light.color(3), light.color(2), index * 0.6f)
        else -> lerp(light.color(7), light.color(6), (3 - index) * 0.6f + 0.2f)
    }
    val colors = Brush.linearGradient(List(19) { blend(it / 18f, ::near) }, Offset.Zero, along)
    val falloff = Brush.linearGradient(List(33) { step ->
        val at = step / 32f
        val strength = if (at < edge) 0.3f + 0.6f * smooth(at / edge) else 0.9f * (1 - (at - edge) / (1 - edge)).pow(1.7f)
        Color.Black.copy(alpha = 1 - strength)
    }, Offset.Zero, across)

    // Pools of light, so it falls like light and not like stripes.
    fun pool(x: Float, y: Float, radius: Float, color: Color, alpha: Float) =
        Brush.radialGradient(List(9) { color.copy(alpha = alpha * (1 - smooth(it / 8f))) }, Offset(width * x, height * y), radius)
    val reach = maxOf(width, height) * 0.5f
    val pools = if (isSideways) {
        listOf(pool(edge, 0.3f, reach, near(0), 0.22f), pool(edge + 0.12f, 0.85f, reach, near(3), 0.22f))
    } else {
        listOf(
            pool(0.1f, 0f, reach, light.color(0), 0.3f), pool(0.9f, 0f, reach, light.color(3), 0.3f),
            pool(0.22f, edge + (1 - edge) * 0.3f, reach * 0.8f, near(1), 0.24f), pool(0.86f, edge + (1 - edge) * 0.16f, reach * 0.8f, near(2), 0.22f),
        )
    }
    return { alpha ->
        drawRect(colors, alpha = alpha)
        drawRect(falloff, alpha = alpha)
        pools.forEach { drawRect(it, alpha = alpha) }
    }
}

private fun smooth(t: Float) = t * t * (3 - 2 * t)

/** Noise too faint to see, which hides the steps a dark gradient would show. */
internal fun grain(): Brush {
    val side = 96
    val image = ImageBitmap(side, side)
    val canvas = Canvas(image)
    val paint = Paint().apply { strokeWidth = 1f; strokeCap = StrokeCap.Square; blendMode = BlendMode.Src; isAntiAlias = false }
    val random = Random(7)
    val points = List(side * side) { Offset(it % side + 0.5f, it / side + 0.5f) }.groupBy { random.nextInt(8) }
    points.forEach { (level, spots) ->
        paint.color = (if (level < 4) Color.Black else Color.White).copy(alpha = (level % 4 + 1) / 255f)
        canvas.drawPoints(PointMode.Points, spots, paint)
    }
    return ShaderBrush(ImageShader(image, TileMode.Repeated, TileMode.Repeated))
}

/** A soft shadow, drawn only outside the pane. Android's own would show through the glass. */
internal fun Modifier.shade(shape: Shape, strength: Float = 1f): Modifier = drawWithCache {
    val edge = Path().apply { addOutline(shape.createOutline(size, layoutDirection, this@drawWithCache)) }
    // Closer together near the pane, so the shadow thins out to nothing.
    val widths = List(12) { Stroke((2 + 24 * (it / 11f).pow(1.8f)).dp.toPx()) }
    val shadow = Color.Black.copy(alpha = 0.02f * strength)
    val drop = 2.dp.toPx()
    onDrawBehind {
        clipPath(edge, ClipOp.Difference) {
            translate(top = drop) { widths.forEach { drawPath(edge, shadow, style = it) } }
        }
    }
}

/** Light around a line that lies flat or stands upright. It needs no blur, which Android can't do everywhere. */
internal fun DrawScope.glow(start: Offset, end: Offset, color: Color, radius: Float, alpha: Float) {
    val isUpright = end.y - start.y > end.x - start.x
    val fade = List(12) {
        val distance = it / 11f
        color.copy(alpha = alpha * (exp(-5.5f * distance) * (1 - distance * distance)))
    }
    val ends = Size(radius * 2, radius * 2)
    if (isUpright) {
        drawRect(Brush.horizontalGradient(fade.reversed() + fade.drop(1), start.x - radius, start.x + radius), Offset(start.x - radius, start.y), Size(radius * 2, end.y - start.y))
        drawArc(Brush.radialGradient(fade, start, radius), 180f, 180f, true, start - Offset(radius, radius), ends)
        drawArc(Brush.radialGradient(fade, end, radius), 0f, 180f, true, end - Offset(radius, radius), ends)
    } else {
        drawRect(Brush.verticalGradient(fade.reversed() + fade.drop(1), start.y - radius, start.y + radius), Offset(start.x, start.y - radius), Size(end.x - start.x, radius * 2))
        drawArc(Brush.radialGradient(fade, start, radius), 90f, 180f, true, start - Offset(radius, radius), ends)
        drawArc(Brush.radialGradient(fade, end, radius), 270f, 180f, true, end - Offset(radius, radius), ends)
    }
}

class ConnectionQuality(session: MacSession) {
    private val latency = session.latency
    private val route = session.route
    val isLive = session.phase == MacSession.Phase.Live

    val color: Color = when {
        !isLive || latency == null || latency < 60 -> Color.White
        latency < 130 -> Color(1f, 0.78f, 0.36f)
        else -> Color(1f, 0.42f, 0.32f)
    }

    val summary: String = when {
        !isLive || latency == null -> "Not connected"
        route == null -> "${latency.roundToInt()} ms"
        route.isDirect -> "${latency.roundToInt()} ms, direct"
        else -> "${latency.roundToInt()} ms, relayed"
    }

    /** Only said when there's something the person can act on. */
    val advice: String? =
        if (isLive && route?.isDirect == false) "Tailscale is relaying this connection, which adds delay. It usually goes direct after a moment, or on another network." else null
}
