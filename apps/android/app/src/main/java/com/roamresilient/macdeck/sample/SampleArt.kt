package com.roamresilient.macdeck.sample

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.BatteryFull
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.Description
import androidx.compose.material.icons.rounded.DesktopMac
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.EditNote
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.Hive
import androidx.compose.material.icons.rounded.Home
import androidx.compose.material.icons.rounded.LightMode
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.SkipNext
import androidx.compose.material.icons.rounded.SkipPrevious
import androidx.compose.material.icons.rounded.VolumeUp
import androidx.compose.material.icons.rounded.Wifi
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Canvas
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.CanvasDrawScope
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.graphics.vector.VectorGroup
import androidx.compose.ui.graphics.vector.VectorPath
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.sp
import com.roamresilient.macdeck.sample.SampleDesktop.App
import com.roamresilient.macdeck.sample.SampleDesktop.Companion.BAR
import com.roamresilient.macdeck.sample.SampleDesktop.Companion.HEIGHT
import com.roamresilient.macdeck.sample.SampleDesktop.Companion.WIDTH
import com.roamresilient.macdeck.sample.SampleDesktop.Window
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.PI
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/** Draws the sample's screen. One unit is one of the Mac's points, whatever the size of the picture. */
internal class SampleArt(private val scale: Float, fonts: FontFamily.Resolver) {
    private val measurer = TextMeasurer(fonts, Density(1f), LayoutDirection.Ltr, cacheSize = 64)
    private val glyphs = mutableMapOf<ImageVector, Path>()
    private val wallpapers = mutableMapOf<Boolean, ImageBitmap>()
    private val shadows = mutableMapOf<Size, ImageBitmap>()
    /** Drawn over again each time, so a new picture doesn't cost a new bitmap. */
    private val canvas by lazy { ImageBitmap((WIDTH * scale).toInt(), (HEIGHT * scale).toInt()) }

    private fun paint(on: ImageBitmap, scale: Float, draw: DrawScope.() -> Unit) = on.also {
        val size = Size(it.width.toFloat(), it.height.toFloat())
        CanvasDrawScope().draw(Density(1f), LayoutDirection.Ltr, Canvas(it), size) {
            withTransform({ scale(scale, scale, Offset.Zero) }, draw)
        }
    }

    // MARK: - Pictures

    /** The bitmap is used again for the next one. */
    fun screen(desktop: SampleDesktop): ImageBitmap = paint(canvas, scale) { Screen(desktop, this).draw() }

    fun icon(app: App, side: Int): ImageBitmap = paint(ImageBitmap(side, side), 1f) {
        val edge = side * 0.06f
        appIcon(app, Rect(edge, edge, side - edge, side - edge))
    }

    fun arrow(scale: Float): ImageBitmap = paint(ImageBitmap((18 * scale).toInt(), (24 * scale).toInt()), scale) {
        val shape = Path().apply {
            moveTo(2f, 2f)
            for ((x, y) in listOf(2f to 18.5f, 6f to 14.8f, 8.7f to 21f, 11.6f to 19.7f, 9f to 13.8f, 14.4f to 13.6f)) lineTo(x, y)
            close()
        }
        drawPath(shape, Color.White, style = Stroke(2.4f, join = StrokeJoin.Round))
        drawPath(shape, Color.Black)
    }

    /** Long, soft hills under a glowing sky. */
    fun wallpaper(isDark: Boolean): ImageBitmap = wallpapers.getOrPut(isDark) {
        paint(ImageBitmap((WIDTH * scale).toInt(), (HEIGHT * scale).toInt()), scale) {
            val sky = if (isDark) listOf(0x0E1240, 0x3A2380, 0x9A3D86, 0xF08A5D) else listOf(0x4E9BE6, 0x9CC8F2, 0xF6D9C4, 0xFBC58F)
            fill(Rect(0f, 0f, WIDTH, HEIGHT), sky.map(::rgb))
            val sun = Offset(WIDTH * 0.66f, HEIGHT * 0.6f)
            drawCircle(Brush.radialGradient(listOf(Color.White.copy(alpha = if (isDark) 0.55f else 0.85f), Color.White.copy(alpha = 0f)), sun, 420f), 420f, sun)
            val hills = if (isDark) listOf(0x7A3383, 0x552A7C, 0x36206A, 0x1C1650, 0x0C0D33) else listOf(0xE79C8F, 0xB98BB8, 0x7F86C9, 0x4F78BF, 0x2C5C9E)
            hills.forEachIndexed { depth, color ->
                val base = HEIGHT * (0.60f + depth * 0.082f)
                val ridge = Path().apply {
                    moveTo(0f, HEIGHT)
                    for (x in 0..WIDTH.toInt() step 6) {
                        val t = x / WIDTH * PI.toFloat()
                        lineTo(x.toFloat(), base - sin(t * (1.3f + depth * 0.35f) + depth * 1.7f) * (58 - depth * 5) - sin(t * (3.1f + depth * 0.4f) + depth) * 16)
                    }
                    lineTo(WIDTH, HEIGHT)
                    close()
                }
                val hill = rgb(color)
                drawPath(ridge, Brush.verticalGradient(listOf(lerp(hill, Color.White, if (isDark) 0.10f else 0.22f), hill), base - 80, HEIGHT))
            }
        }
    }

    /** A soft edge, drawn small and stretched, because blurring at full size takes too long to do for every picture. */
    private fun shadow(size: Size): ImageBitmap = shadows.getOrPut(size) {
        if (shadows.size > 12) shadows.clear()
        paint(ImageBitmap(((size.width + SOFT * 2) / 8).toInt(), ((size.height + SOFT * 2) / 8).toInt()), 1 / 8f) {
            val layers = 16
            for (layer in 0 until layers) {
                val inset = SOFT * 2f * layer / layers
                drawRoundRect(
                    Color.Black.copy(alpha = 0.012f * layer), Offset(inset, inset),
                    Size(size.width + SOFT * 2 - inset * 2, size.height + SOFT * 2 - inset * 2), CornerRadius(max(SOFT + 18 - inset, 18f)),
                )
            }
        }
    }

    // MARK: - The screen

    private inner class Screen(private val desktop: SampleDesktop, private val scope: DrawScope) {
        private val paper = if (desktop.isDark) rgb(0x1F2028) else rgb(0xFBFBFD)
        private val ink = if (desktop.isDark) rgb(0xF2F2F6) else rgb(0x1C1C22)
        private val faint = ink.copy(alpha = 0.55f)

        fun draw() = with(scope) {
            val whole = Rect(0f, 0f, WIDTH, HEIGHT)
            drawImage(wallpaper(desktop.isDark), dstSize = IntSize(WIDTH.toInt(), HEIGHT.toInt()), filterQuality = FilterQuality.None)
            if (desktop.showsOverview) {
                fill(whole, Color.Black.copy(alpha = 0.3f))
                for ((window, frame) in desktop.overview) {
                    withTransform({
                        translate(frame.left, frame.top)
                        scale(frame.width / window.frame.width, frame.height / window.frame.height, Offset.Zero)
                        translate(-window.frame.left, -window.frame.top)
                    }) { window(window, isFront = true) }
                    text(window.app.title, 17, FontWeight.SemiBold, Color.White, Offset(frame.center.x, frame.bottom + 14), At.CENTER)
                }
            } else {
                for (window in desktop.windows) if (!window.isHidden) window(window, window.app == desktop.front)
            }
            menuBar()
            dock()
            desktop.level?.let { level(it) }
            if (desktop.brightness < 60) fill(whole, Color.Black.copy(alpha = (60 - desktop.brightness) / 85f))
        }

        private fun DrawScope.menuBar() {
            fill(Rect(0f, 0f, WIDTH, BAR), Color.Black.copy(alpha = if (desktop.isDark) 0.28f else 0.16f))
            glyph(Icons.Rounded.Hive, 20f, Color.White, Offset(28f, BAR / 2))
            var x = 52f
            listOf(desktop.front?.title ?: "Files", "File", "Edit", "View", "Window", "Help").forEachIndexed { index, item ->
                x += text(item, 14, if (index == 0) FontWeight.Bold else FontWeight.Medium, Color.White, Offset(x, 8f)) + 22
            }
            val time = SimpleDateFormat("EEE MMM d  h:mm a", Locale.US).format(Date())
            val width = text(time, 14, FontWeight.Medium, Color.White, Offset(WIDTH - 20, 8f), At.END)
            listOf(Icons.Rounded.BatteryFull, Icons.Rounded.Wifi, Icons.Rounded.VolumeUp).forEachIndexed { index, icon ->
                glyph(icon, 19f, Color.White, Offset(WIDTH - width - 44 - index * 34, BAR / 2))
            }
        }

        private fun DrawScope.dock() {
            val frames = App.entries.map(SampleDesktop::dock)
            val shelf = Rect(frames.first().left - 13, frames.first().top - 8, frames.last().right + 13, frames.last().bottom + 14)
            round(shelf, 26f, Color.White.copy(alpha = if (desktop.isDark) 0.17f else 0.38f))
            outline(shelf, 26f, Color.White.copy(alpha = 0.25f))
            for ((app, frame) in App.entries.zip(frames)) {
                appIcon(app, frame)
                if (desktop.isRunning(app)) drawCircle(Color.White.copy(alpha = 0.9f), 2f, Offset(frame.center.x, frame.bottom + 7))
            }
        }

        private fun DrawScope.level(level: SampleDesktop.Level) {
            val frame = Rect(Offset(WIDTH - 300, 50f), Size(280f, 58f))
            round(frame, 22f, Color(0xDB1F1F1F))
            glyph(if (level.isVolume) Icons.Rounded.VolumeUp else Icons.Rounded.LightMode, 24f, Color.White, Offset(frame.left + 32, frame.center.y))
            bar(Offset(frame.left + 60, frame.center.y - 3), 196f, 6f, level.value / 100f, Color.White.copy(alpha = 0.25f), Color.White)
        }

        private fun DrawScope.window(window: Window, isFront: Boolean) {
            val frame = window.frame
            drawImage(
                shadow(frame.size), alpha = if (isFront) 0.8f else 0.5f, filterQuality = FilterQuality.Low,
                dstOffset = IntOffset((frame.left - SOFT).toInt(), (frame.top - SOFT + if (isFront) 22 else 10).toInt()),
                dstSize = IntSize((frame.width + SOFT * 2).toInt(), (frame.height + SOFT * 2).toInt()),
            )
            round(frame, 18f, if (window.app == App.TERMINAL) rgb(0x101216) else paper)
            clipPath(rounded(frame, 18f)) {
                when (window.app) {
                    App.FILES -> files(frame)
                    App.NOTES -> notes(frame)
                    App.MUSIC -> music(frame)
                    App.TERMINAL -> terminal(frame)
                }
            }
            listOf(0xFF5F57, 0xFEBC2E, 0x28C840).forEachIndexed { index, color ->
                drawCircle(if (isFront) rgb(color) else Color.Gray.copy(alpha = 0.5f), 6.5f, frame.topLeft + Offset(22.5f + index * 21, 22.5f))
            }
            outline(frame, 18f, Color.White.copy(alpha = if (desktop.isDark) 0.14f else 0.5f))
        }

        private fun DrawScope.files(frame: Rect) {
            val side = Rect(frame.left, frame.top, frame.left + 170, frame.bottom)
            fill(side, ink.copy(alpha = 0.06f))
            val places = listOf(Icons.Rounded.Home to "Home", Icons.Rounded.DesktopMac to "Desktop", Icons.Rounded.Description to "Documents", Icons.Rounded.Download to "Downloads")
            places.forEachIndexed { index, (icon, name) ->
                val y = frame.top + 66 + index * 36
                glyph(icon, 20f, rgb(0x3B8CFF), Offset(side.left + 30, y + 9))
                text(name, 15, FontWeight.Normal, ink, Offset(side.left + 50, y))
            }
            text("Home", 16, FontWeight.Bold, ink, Offset(side.right + 24, frame.top + 14))
            val columns = max(((frame.width - 190) / 124).toInt(), 1)
            listOf("Desktop", "Documents", "Downloads", "Pictures").forEachIndexed { index, name ->
                val middle = Offset(side.right + 78 + index % columns * 124, frame.top + 118 + index / columns * 128)
                glyph(Icons.Rounded.Folder, 88f, rgb(0x4DA8FF), middle)
                text(name, 14, FontWeight.Medium, ink, Offset(middle.x, middle.y + 38), At.CENTER)
            }
        }

        private fun DrawScope.notes(frame: Rect) {
            val list = Rect(frame.left, frame.top, frame.left + 220, frame.bottom)
            fill(list, ink.copy(alpha = 0.05f))
            val first = desktop.note.substringBefore('\n').ifEmpty { "New note" }
            listOf(first to "Now", "Slides" to "Yesterday", "Recipes" to "Monday").forEachIndexed { index, (title, time) ->
                val row = Rect(Offset(list.left + 12, list.top + 58 + index * 66), Size(196f, 58f))
                if (index == 0) round(row, 12f, rgb(0xF5B52E).copy(alpha = if (desktop.isDark) 0.32f else 0.42f))
                text(title, 15, FontWeight.SemiBold, ink, row.topLeft + Offset(14f, 9f), width = 168)
                text(time, 13, FontWeight.Normal, faint, row.topLeft + Offset(14f, 31f))
            }
            val page = Rect(list.right + 30, frame.top + 58, frame.right - 20, frame.bottom - 16)
            if (page.width < 20 || page.height < 20) return
            val words = AnnotatedString.Builder(desktop.note).apply {
                addStyle(SpanStyle(fontSize = 28.sp, fontWeight = FontWeight.Bold), 0, desktop.note.substringBefore('\n').length)
                if (desktop.front == App.NOTES) {
                    pushStyle(SpanStyle(color = rgb(0xF5B52E)))
                    append("|")
                }
            }.toAnnotatedString()
            val laid = measurer.measure(words, TextStyle(ink, 18.sp, lineHeight = 28.sp), constraints = Constraints(maxWidth = page.width.toInt()))
            // Follows the typing once the page is full, unless it was scrolled back.
            val above = max(max(laid.size.height - page.height, 0f) - desktop.noteScroll, 0f)
            clipRect(page.left, page.top, page.right, page.bottom) { drawText(laid, topLeft = Offset(page.left, page.top - above)) }
        }

        private fun DrawScope.music(frame: Rect) {
            val song = desktop.song
            val colors = song.colors.map(::rgb)
            fill(frame, listOf(lerp(colors[2], paper, 0.55f), paper))
            val side = max(min(frame.width - 100, frame.height - 250), 0f)
            val art = Rect(Offset(frame.center.x - side / 2, frame.top + 58), Size(side, side))
            clipPath(rounded(art, 20f)) {
                fill(art, colors)
                for (ring in 0 until 5) drawCircle(Color.White.copy(alpha = 0.10f), side * (0.62f - ring * 0.11f), Offset(art.right - side * 0.3f, art.bottom - side * 0.22f))
            }
            text(song.title, 22, FontWeight.Bold, ink, Offset(frame.center.x, art.bottom + 20), At.CENTER)
            text(song.artist, 16, FontWeight.Normal, faint, Offset(frame.center.x, art.bottom + 50), At.CENTER)
            bar(Offset(frame.left + 40, frame.bottom - 100), frame.width - 80, 5f, desktop.played / song.seconds.toFloat(), ink.copy(alpha = 0.18f), ink.copy(alpha = 0.8f))
            val buttons = listOf(Icons.Rounded.SkipPrevious, if (desktop.isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, Icons.Rounded.SkipNext)
            buttons.forEachIndexed { index, icon -> glyph(icon, if (index == 1) 50f else 38f, ink, Offset(frame.center.x + (index - 1) * 84, frame.bottom - 48)) }
        }

        private fun DrawScope.terminal(frame: Rect) {
            text("sample — zsh", 14, FontWeight.SemiBold, Color(0xFFBFBFBF), Offset(frame.center.x, frame.top + 14), At.CENTER)
            val rows = max(((frame.height - 70) / 22).toInt(), 1)
            val lines = (desktop.terminal + if (desktop.front == App.TERMINAL) "▌" else "").split('\n').takeLast(rows)
            lines.forEachIndexed { index, line ->
                text(line, 15, FontWeight.Normal, rgb(0xB9F5C8), Offset(frame.left + 20, frame.top + 52 + index * 22), family = FontFamily.Monospace)
            }
        }
    }

    // MARK: - Pieces

    private enum class At { START, CENTER, END }

    /** Returns how wide it came out. A [width] cuts it off there. */
    private fun DrawScope.text(
        text: String, size: Int, weight: FontWeight, color: Color, point: Offset, at: At = At.START, width: Int? = null, family: FontFamily? = null,
    ): Int {
        val laid: TextLayoutResult = measurer.measure(
            text, TextStyle(color, size.sp, weight, fontFamily = family), TextOverflow.Ellipsis, softWrap = false, maxLines = 1,
            constraints = Constraints(maxWidth = width ?: Constraints.Infinity),
        )
        val shift = when (at) {
            At.START -> 0f
            At.CENTER -> laid.size.width / 2f
            At.END -> laid.size.width.toFloat()
        }
        drawText(laid, topLeft = Offset(point.x - shift, point.y))
        return laid.size.width
    }

    private fun DrawScope.glyph(icon: ImageVector, side: Float, color: Color, center: Offset) {
        val shape = glyphs.getOrPut(icon) { Path().also { gather(icon.root, it) } }
        withTransform({
            translate(center.x - side / 2, center.y - side / 2)
            scale(side / icon.viewportWidth, side / icon.viewportHeight, Offset.Zero)
        }) { drawPath(shape, color) }
    }

    private fun gather(group: VectorGroup, into: Path) {
        for (node in group) {
            if (node is VectorPath) into.addPath(PathParser().addPathNodes(node.pathData).toPath()) else if (node is VectorGroup) gather(node, into)
        }
    }

    private fun DrawScope.appIcon(app: App, frame: Rect) {
        val (icon, top, bottom) = when (app) {
            App.FILES -> Triple(Icons.Rounded.Folder, 0x5AC8FA, 0x1D6FE0)
            App.NOTES -> Triple(Icons.Rounded.EditNote, 0xFFD75E, 0xF29B1D)
            App.MUSIC -> Triple(Icons.Rounded.GraphicEq, 0xFF7EB3, 0xC13BCB)
            App.TERMINAL -> Triple(Icons.Rounded.ChevronRight, 0x4A4F5C, 0x16181D)
        }
        drawPath(rounded(frame, frame.width * 0.23f), Brush.verticalGradient(listOf(rgb(top), rgb(bottom)), frame.top, frame.bottom))
        glyph(icon, frame.width * 0.64f, Color.White, frame.center)
    }

    private fun DrawScope.bar(start: Offset, width: Float, height: Float, part: Float, back: Color, front: Color) {
        round(Rect(start, Size(width, height)), height / 2, back)
        round(Rect(start, Size(width * part.coerceIn(0f, 1f), height)), height / 2, front)
    }

    private fun DrawScope.fill(area: Rect, color: Color) = drawRect(color, area.topLeft, area.size)

    /** Top to bottom. */
    private fun DrawScope.fill(area: Rect, colors: List<Color>) = drawRect(Brush.verticalGradient(colors, area.top, area.bottom), area.topLeft, area.size)

    private fun DrawScope.round(area: Rect, radius: Float, color: Color) = drawRoundRect(color, area.topLeft, area.size, CornerRadius(radius))
    private fun DrawScope.outline(area: Rect, radius: Float, color: Color) = drawRoundRect(color, area.topLeft, area.size, CornerRadius(radius), Stroke(1f))
    private fun rounded(area: Rect, radius: Float) = Path().apply { addRoundRect(RoundRect(area, CornerRadius(radius))) }

    private companion object {
        /** How far a window's shadow reaches. */
        const val SOFT = 48f
        fun rgb(value: Int) = Color(value or (0xFF shl 24))
    }
}
