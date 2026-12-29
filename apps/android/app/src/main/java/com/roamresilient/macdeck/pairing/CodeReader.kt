package com.roamresilient.macdeck.pairing

import com.google.zxing.BinaryBitmap
import com.google.zxing.PlanarYUVLuminanceSource
import com.google.zxing.ReaderException
import com.google.zxing.common.GlobalHistogramBinarizer
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.qrcode.QRCodeReader
import java.nio.ByteBuffer
import kotlin.math.abs
import kotlin.math.max

/** Finds a QR code in the brightness of a camera picture, on the device itself. */
internal class CodeReader {
    private val reader = QRCodeReader()
    private var bytes = ByteArray(0)

    /** [rowStride] is how many bytes a row takes, which can be more than its [width]. */
    fun read(brightness: ByteBuffer, rowStride: Int, width: Int, height: Int): String? {
        // The last row can end where its pixels do.
        val size = rowStride * (height - 1) + width
        if (brightness.remaining() < size) return null
        if (bytes.size != rowStride * height) bytes = ByteArray(rowStride * height)
        brightness.get(bytes, 0, size)
        val picture = PlanarYUVLuminanceSource(bytes, rowStride, height, 0, 0, width, height, false)
        // The first copes with a glare across the screen, the second with the stripes a camera sees on one.
        return read(BinaryBitmap(HybridBinarizer(picture))) ?: read(BinaryBitmap(GlobalHistogramBinarizer(picture)))
    }

    private fun read(picture: BinaryBitmap): String? = try {
        reader.decode(picture).text
    } catch (_: ReaderException) {
        null
    }
}

/** How a camera's picture has to be scaled and then turned, both around the middle, to fill a view without being distorted. */
internal data class PreviewFit(val scaleX: Float, val scaleY: Float, val degrees: Float) {
    companion object {
        /**
         * Android turns the picture upright for the way the device is normally held, and stretches it over the view.
         *
         * [quarterTurns] is how far the display is turned from there, as in `Display.getRotation`.
         */
        fun of(viewWidth: Int, viewHeight: Int, pictureWidth: Int, pictureHeight: Int, sensorDegrees: Int, quarterTurns: Int): PreviewFit {
            val isSensorSideways = sensorDegrees % 180 != 0
            val width = (if (isSensorSideways) pictureHeight else pictureWidth).toFloat()
            val height = (if (isSensorSideways) pictureWidth else pictureHeight).toFloat()
            val isTurned = quarterTurns % 2 != 0
            val scale = max(viewWidth / (if (isTurned) height else width), viewHeight / (if (isTurned) width else height))
            return PreviewFit(width * scale / viewWidth, height * scale / viewHeight, -90f * quarterTurns)
        }

        /** Sharp enough to read a code across a desk, and small enough to look at many times a second. */
        fun bestSize(sizes: List<Pair<Int, Int>>): Pair<Int, Int>? {
            val wanted = 1920 * 1080
            return sizes.filter { (width, height) -> width * height <= wanted }.maxByOrNull { (width, height) -> width * height }
                ?: sizes.minByOrNull { (width, height) -> abs(width.toLong() * height - wanted) }
        }
    }
}
