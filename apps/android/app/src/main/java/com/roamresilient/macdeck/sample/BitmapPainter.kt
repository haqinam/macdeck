package com.roamresilient.macdeck.sample

import android.content.Context
import android.graphics.Bitmap
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.text.font.createFontFamilyResolver
import java.io.ByteArrayOutputStream

/** The sample's pictures as the files a Mac would send. */
internal class BitmapPainter(context: Context) : SamplePainter {
    /** Sharp on the largest foldable, and still quick to draw without the graphics chip. */
    override val scale = 1.5f
    private val art = SampleArt(scale, createFontFamilyResolver(context))

    override fun screen(desktop: SampleDesktop) = art.screen(desktop).jpeg()
    override fun wallpaper(isDark: Boolean) = art.wallpaper(isDark).jpeg()
    override fun icon(app: SampleDesktop.App) = art.icon(app, 192).png()
    override fun arrow() = art.arrow(4f).png()

    private fun ImageBitmap.jpeg() = file(Bitmap.CompressFormat.JPEG, 88)
    private fun ImageBitmap.png() = file(Bitmap.CompressFormat.PNG, 100)

    private fun ImageBitmap.file(format: Bitmap.CompressFormat, quality: Int): ByteArray =
        ByteArrayOutputStream().also { asAndroidBitmap().compress(format, quality, it) }.toByteArray()
}
