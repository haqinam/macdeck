package com.roamresilient.macdeck.stage

import android.view.View
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.roamresilient.macdeck.link.Vec

/** Lets touch surfaces elsewhere on screen zoom and hit-test the picture. */
class ScreenController : TouchPadTarget {
    var isZoomed by mutableStateOf(false)
        private set

    override fun displayPoint(x: Float, y: Float, source: View): Vec? = TODO()
    override fun zoomBy(factor: Float): Unit = TODO()
    fun resetZoom(): Unit = TODO()
}
