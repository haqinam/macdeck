package com.roamresilient.macdeck.stage

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import com.roamresilient.macdeck.design.reducesMotion
import kotlin.math.abs
import kotlin.math.exp

/** Opening the phone opens the app: light gathers in the crease, then the Mac's screen spreads out from it. */
val LocalUnfolding = staticCompositionLocalOf { Unfolding() }

/** How far the reveal has come. It follows the hand on the hinge, and finishes by itself once the hand stops. */
class Unfolding {
    /** 0 is dark but for the crease, 1 is fully open. */
    var openness by mutableStateOf(1f)
        private set
    /** How brightly the crease has lit up, from 0 to 1. */
    var spark by mutableStateOf(1f)
        private set
    /** Goes up each time the phone is unfolded. */
    var count by mutableStateOf(0)
        private set
    val isRunning get() = openness < 1f

    private var target = 0f
    private var lastAngle: Float? = null
    private var stillFor = 0f

    fun begin() {
        openness = 0f
        spark = 0f
        target = 0f
        lastAngle = null
        stillFor = 0f
        count++
    }

    fun finish() {
        openness = 1f
        spark = 1f
    }

    fun follow(degrees: Float) {
        val last = lastAngle
        if (last == null || abs(degrees - last) > 1.5f) {
            lastAngle = degrees
            stillFor = 0f
        }
        // It only ever opens. Closing the phone a little mustn't take the picture away again.
        target = maxOf(target, ((degrees - DARK) / (LIT - DARK)).coerceIn(0f, 1f))
    }

    /** Moves on by a frame. */
    fun advance(seconds: Float) {
        if (!isRunning) return
        val step = seconds.coerceIn(0f, 0.05f)
        spark = minOf(spark + step / 0.22f, 1f)
        if (spark < 1f) return
        stillFor += step
        if (stillFor > 0.16f) target = 1f
        val next = openness + (target - openness) * (1 - exp(-step * 6.5f))
        openness = if (next > 0.997f) 1f else next
    }

    private companion object {
        /** An inner screen turns on at about this angle, and is as good as flat at the other. */
        const val DARK = 70f
        const val LIT = 165f
    }
}

@Composable
fun rememberUnfolding(onOpen: () -> Unit): Unfolding {
    val context = LocalContext.current
    val opened by rememberUpdatedState(onOpen)
    val unfolding = remember { Unfolding() }
    // The sensor itself, because not every device that has one also lists it as a feature.
    val hinge = remember(context) {
        val sensors = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
        if (Build.VERSION.SDK_INT >= 30) sensors.getDefaultSensor(Sensor.TYPE_HINGE_ANGLE) else null
    }
    // The outer screen is as narrow as any phone. The inner one never is.
    val isWide = LocalConfiguration.current.smallestScreenWidthDp >= 560
    val reduceMotion = reducesMotion()
    val last = remember { booleanArrayOf(isWide) }
    // Here and not in an effect, so the first frame on the inner screen is already dark.
    if (last[0] != isWide) {
        last[0] = isWide
        if (isWide && hinge != null && !reduceMotion) unfolding.begin() else unfolding.finish()
    }

    LaunchedEffect(unfolding.count) {
        if (!unfolding.isRunning) return@LaunchedEffect
        val sensors = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
        val listener = object : SensorEventListener {
            override fun onSensorChanged(event: SensorEvent) = unfolding.follow(event.values[0])
            override fun onAccuracyChanged(sensor: Sensor, accuracy: Int) = Unit
        }
        if (hinge != null) sensors.registerListener(listener, hinge, SensorManager.SENSOR_DELAY_GAME)
        try {
            var before = withFrameNanos { it }
            while (unfolding.isRunning) {
                withFrameNanos { now ->
                    unfolding.advance((now - before) / 1e9f)
                    before = now
                }
            }
            opened()
        } finally {
            sensors.unregisterListener(listener)
        }
    }
    return unfolding
}

/** The dark that the light pushes aside. [crease] is in dp; without one the screen is taken to fold down the middle. */
@Composable
fun UnfoldReveal(unfolding: Unfolding, crease: Rect?, colors: List<Color>, modifier: Modifier = Modifier) {
    if (!unfolding.isRunning) return
    Canvas(modifier.fillMaxSize()) {
        val isUpright = crease == null || crease.height >= crease.width
        val length = if (isUpright) size.height else size.width
        val span = if (isUpright) size.width else size.height
        val middle = when {
            crease == null -> span / 2
            isUpright -> crease.center.x.dp.toPx()
            else -> crease.center.y.dp.toPx()
        }
        reveal(Fold(isUpright, middle, span, length), unfolding.openness, unfolding.spark, colors)
    }
}

/** A crease running along the screen, and the space on both sides of it. */
private class Fold(val isUpright: Boolean, val middle: Float, val span: Float, val length: Float) {
    fun across(from: Float, to: Float, stops: Array<Pair<Float, Color>>): Brush =
        if (isUpright) Brush.horizontalGradient(*stops, startX = from, endX = to) else Brush.verticalGradient(*stops, startY = from, endY = to)

    fun along(colors: List<Color>): Brush = if (isUpright) Brush.verticalGradient(colors) else Brush.horizontalGradient(colors)

    fun point(across: Float, along: Float) = if (isUpright) Offset(across, along) else Offset(along, across)
}

private fun DrawScope.reveal(fold: Fold, openness: Float, spark: Float, colors: List<Color>) {
    val reach = maxOf(fold.middle, fold.span - fold.middle)
    val feather = reach * 0.55f
    val edge = openness * (reach + feather)
    // The same on both sides: [profile] gives how strong something is at a distance from the crease.
    fun mirrored(profile: (Float) -> Color): Brush {
        val stops = Array(2 * STEPS + 1) { index ->
            val position = index / (2f * STEPS)
            position to profile(abs(position * 2 - 1) * reach)
        }
        return fold.across(fold.middle - reach, fold.middle + reach, stops)
    }

    drawRect(mirrored { Color.Black.copy(alpha = smooth((it - edge + feather) / feather)) })

    // The Mac's colors ride the edge of the light as it spreads.
    val fade = (1 - openness) * spark
    drawIntoCanvas { it.saveLayer(Rect(Offset.Zero, size), Paint().apply { blendMode = BlendMode.Plus }) }
    drawRect(fold.along(colors.take(4) + colors.first()))
    drawRect(
        mirrored {
            val near = 1 - abs(it - edge + feather * 0.6f) / (feather * 0.75f)
            Color.Black.copy(alpha = smooth(near) * 0.62f * fade)
        },
        blendMode = BlendMode.DstIn,
    )
    drawIntoCanvas { it.restore() }

    // The crease itself: a line of white light that runs out to both ends.
    val half = fold.length / 2 * smooth(0.12f + 0.88f * spark)
    val halo = 26.dp.toPx()
    val glow = Array(2 * STEPS + 1) { index ->
        val position = index / (2f * STEPS)
        val near = 1 - abs(position * 2 - 1)
        position to Color.White.copy(alpha = near * near * near * 0.6f * fade)
    }
    val corner = fold.point(fold.middle - halo, fold.length / 2 - half)
    val area = fold.point(halo * 2, half * 2)
    drawRect(fold.across(fold.middle - halo, fold.middle + halo, glow), corner, Size(area.x, area.y))
    drawLine(
        Color.White.copy(alpha = fade), fold.point(fold.middle, fold.length / 2 - half), fold.point(fold.middle, fold.length / 2 + half),
        1.6.dp.toPx(), StrokeCap.Round,
    )
}

private const val STEPS = 14

private fun smooth(x: Float): Float {
    val t = x.coerceIn(0f, 1f)
    return t * t * (3 - 2 * t)
}

/** The picture comes up out of the crease as it is revealed. */
internal fun Rect.rising(openness: Float, window: Size): Rect {
    if (openness >= 1f) return this
    val scale = 0.88f + 0.12f * smooth(openness)
    val middle = Offset(window.width / 2, window.height / 2)
    fun x(value: Float) = middle.x + (value - middle.x) * scale
    fun y(value: Float) = middle.y + (value - middle.y) * scale
    return Rect(x(left), y(top), x(right), y(bottom))
}
