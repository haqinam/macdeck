package com.roamresilient.macdeck.stage

import com.roamresilient.macdeck.link.Vec

/** Works out where the picture goes in its view. It runs on every pointer movement, so it keeps its numbers in place. */
class PictureFrame {
    var left = 0f
        private set
    var top = 0f
        private set
    var width = 0f
        private set
    var height = 0f
        private set

    /** The normalized point of the picture at the middle of the view while zoomed. */
    private var focusX = 0.5f
    private var focusY = 0.5f

    /** [fill] goes from 0, for the whole picture, to 1, for one as wide as the view. */
    fun place(viewWidth: Float, viewHeight: Float, pictureWidth: Float, pictureHeight: Float, zoom: Float, fill: Float, pointer: Vec) {
        val fit = minOf(viewWidth / pictureWidth, viewHeight / pictureHeight)
        val magnification = maxOf(zoom, 1 + (viewWidth / (pictureWidth * fit) - 1) * fill)
        width = pictureWidth * fit * magnification
        height = pictureHeight * fit * magnification

        val overflows = width > viewWidth + 1 || height > viewHeight + 1
        focusX = if (overflows) follow(focusX, pointer.x.toFloat(), width, viewWidth) else 0.5f
        focusY = if (overflows) follow(focusY, pointer.y.toFloat(), height, viewHeight) else 0.5f
        left = origin(width, viewWidth, focusX)
        top = origin(height, viewHeight, focusY)
    }

    /** The normalized point of the picture under a point in the view. Null outside it. */
    fun pointAt(x: Float, y: Float): Vec? {
        if (width <= 0 || height <= 0 || x < left || y < top || x >= left + width || y >= top + height) return null
        return Vec(((x - left) / width).toDouble(), ((y - top) / height).toDouble())
    }

    /** While zoomed, the view holds still until the pointer nears an edge, then moves with it. */
    private fun follow(focus: Float, pointer: Float, length: Float, space: Float): Float {
        val reach = space / length / 2
        if (reach >= 0.5f) return 0.5f
        val slack = reach * 0.62f
        return minOf(maxOf(focus, pointer - slack), pointer + slack).coerceIn(reach, 1 - reach)
    }

    private fun origin(length: Float, space: Float, focus: Float) =
        if (length <= space) (space - length) / 2 else space / 2 - focus * length
}
