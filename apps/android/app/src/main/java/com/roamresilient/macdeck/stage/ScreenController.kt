package com.roamresilient.macdeck.stage

import android.view.View
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.roamresilient.macdeck.link.Vec

/** Lets touch surfaces elsewhere on screen zoom and hit-test the picture. */
class ScreenController : TouchPadTarget {
    internal var view: MacScreenView? = null
    var isZoomed by mutableStateOf(false)
        private set

    override fun displayPoint(x: Float, y: Float, source: View): Vec? = view?.displayPoint(x, y, source)

    override fun zoomBy(factor: Float) {
        val view = view ?: return
        view.zoom = (view.zoom * factor).coerceIn(1f, 6f)
        isZoomed = view.zoom > 1.02f
    }

    fun resetZoom() {
        view?.resetZoom()
        isZoomed = false
    }
}
