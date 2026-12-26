package com.roamresilient.macdeck.pairing

import com.google.zxing.BarcodeFormat
import com.google.zxing.qrcode.QRCodeWriter
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.nio.ByteBuffer
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

class CodeReaderTest {
    private val link = "http://100.101.102.103:9455/?pin=123456"

    /** A code on a dim screen, turned and off to the side, as a camera with padded rows would see it. */
    private fun picture(text: String, degrees: Double, side: Int = 200, width: Int = 1440, height: Int = 1080, rowStride: Int = 1472): ByteBuffer {
        val code = QRCodeWriter().encode(text, BarcodeFormat.QR_CODE, side, side)
        val bytes = ByteArray(rowStride * (height - 1) + width)
        val turn = Math.toRadians(degrees)
        for (y in 0 until height) for (x in 0 until width) {
            val fromX = x - width * 0.4
            val fromY = y - height * 0.55
            val codeX = (fromX * cos(turn) + fromY * sin(turn) + side / 2).roundToInt()
            val codeY = (-fromX * sin(turn) + fromY * cos(turn) + side / 2).roundToInt()
            val isInside = codeX in 0 until side && codeY in 0 until side
            val light = if (!isInside) 60 + x % 7 else if (code[codeX, codeY]) 40 else 190
            bytes[y * rowStride + x] = light.toByte()
        }
        return ByteBuffer.wrap(bytes)
    }

    @Test
    fun `reads the Mac's code whichever way the camera is held`() {
        val reader = CodeReader()
        for (degrees in listOf(0.0, 12.0, 90.0, 180.0, 270.0)) {
            assertEquals("$degrees°", link, reader.read(picture(link, degrees), 1472, 1440, 1080))
        }
    }

    @Test
    fun `finds nothing in a picture without a code, or in half a picture`() {
        val reader = CodeReader()
        assertNull(reader.read(ByteBuffer.allocate(1472 * 1080), 1472, 1440, 1080))
        assertNull(reader.read(ByteBuffer.allocate(100), 1472, 1440, 1080))
    }

    @Test
    fun `the preview fills the view without distortion`() {
        for ((viewWidth, viewHeight) in listOf(1080 to 2520, 1968 to 2184, 2184 to 1968)) for (sensor in listOf(0, 90, 270)) for (turns in 0..3) {
            val fit = PreviewFit.of(viewWidth, viewHeight, 1440, 1080, sensor, turns)
            val width = viewWidth * fit.scaleX
            val height = viewHeight * fit.scaleY
            assertEquals(if (sensor % 180 == 0) 4 / 3f else 3 / 4f, width / height, 0.001f)
            val (shownWidth, shownHeight) = if (turns % 2 == 0) width to height else height to width
            assertEquals(true, shownWidth >= viewWidth - 0.5f && shownHeight >= viewHeight - 0.5f)
            assertEquals(-90f * turns, fit.degrees)
        }
    }

    @Test
    fun `takes the largest size that is quick to read`() {
        assertEquals(1920 to 1080, PreviewFit.bestSize(listOf(4000 to 3000, 1920 to 1080, 1440 to 1080, 640 to 480)))
        assertEquals(2560 to 1440, PreviewFit.bestSize(listOf(4000 to 3000, 2560 to 1440)))
        assertNull(PreviewFit.bestSize(emptyList()))
    }
}
