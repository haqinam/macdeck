package com.roamresilient.macdeck.stage

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.lifecycle.compose.LifecycleStartEffect
import androidx.window.layout.FoldingFeature
import androidx.window.layout.WindowInfoTracker

/** Where a half-folded screen creases, in the window's dp. Null when the screen is flat or doesn't fold. */
@Composable
internal fun activeFold(): Rect? = crease(evenFlat = false)

/** Where the screen folds. Without [evenFlat], only while it is folded. */
@Composable
internal fun crease(evenFlat: Boolean): Rect? {
    val context = LocalContext.current
    val density = LocalDensity.current.density
    val layout by remember(context) { WindowInfoTracker.getOrCreate(context).windowLayoutInfo(context) }.collectAsState(null)
    val feature = layout?.displayFeatures?.firstNotNullOfOrNull { it as? FoldingFeature } ?: return null
    if (!evenFlat && feature.state != FoldingFeature.State.HALF_OPENED && !feature.isSeparating) return null
    val bounds = feature.bounds
    return Rect(bounds.left / density, bounds.top / density, bounds.right / density, bounds.bottom / density)
}

/**
 * Raises the light as the device opens, like lifting a laptop's lid.
 *
 * It only drives light. Layout follows the fold itself, which Android reports apart from its angle.
 */
internal class HingeLight {
    /** 0 is dark, 1 is fully lit. Devices without a hinge are always lit. */
    var lift by mutableStateOf(1f)
        private set

    fun follow(degrees: Float?, isPartlyOpen: Boolean) {
        if (degrees == null || !isPartlyOpen) {
            lift = 1f
            return
        }
        val t = ((degrees - 25) / 60).coerceIn(0f, 1f)
        val next = t * t * (3 - 2 * t)
        // The ends always count, so it never stops just short of fully lit.
        if (kotlin.math.abs(next - lift) > 0.004f || next == 0f || next == 1f) lift = next
    }
}

/** Listens to the hinge only while the screen is half folded and showing. */
@Composable
internal fun rememberHingeLight(isPartlyOpen: Boolean): HingeLight {
    val light = remember { HingeLight() }
    val context = LocalContext.current
    LifecycleStartEffect(isPartlyOpen) {
        val sensors = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
        val hinge = if (isPartlyOpen && Build.VERSION.SDK_INT >= 30) sensors.getDefaultSensor(Sensor.TYPE_HINGE_ANGLE) else null
        val listener = object : SensorEventListener {
            override fun onSensorChanged(event: SensorEvent) = light.follow(event.values[0], isPartlyOpen = true)
            override fun onAccuracyChanged(sensor: Sensor, accuracy: Int) = Unit
        }
        if (hinge != null) sensors.registerListener(listener, hinge, SensorManager.SENSOR_DELAY_UI)
        onStopOrDispose {
            sensors.unregisterListener(listener)
            light.follow(null, isPartlyOpen = false)
        }
    }
    return light
}
