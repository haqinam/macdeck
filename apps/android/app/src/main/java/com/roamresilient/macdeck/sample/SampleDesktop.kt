package com.roamresilient.macdeck.sample

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import kotlin.math.max
import kotlin.math.min

/** What is on the sample's screen, in the Mac's points. [SampleArt] draws it. */
internal class SampleDesktop {
    enum class App(val title: String) {
        FILES("Files"), NOTES("Notes"), MUSIC("Music"), TERMINAL("Terminal");

        val id = title.lowercase()
    }

    data class Window(val app: App, val frame: Rect, val isHidden: Boolean = false)
    class Song(val title: String, val artist: String, val seconds: Int, val colors: List<Int>)
    class Level(val isVolume: Boolean, val value: Int, val until: Long)

    var isDark = true
    var volume = 60
        private set
    var brightness = 80
        private set
    var showsOverview = false
    var note = "Weekend trip\n\n• Book the cabin\n• Send Maya the photos\n• Finish the slides on the train\n\nTap here and type. This is a sample, so go ahead."
        private set
    private var log = "Last login: today on ttys001\n$PROMPT"
    private var typed = ""
    val terminal get() = log + typed
    var noteScroll = 0f
        private set
    var song = SONGS[0]
        private set
    var played = 64
        private set
    var isPlaying = true
        private set
    var level: Level? = null
        private set

    /** Back to front. */
    var windows = listOf(
        Window(App.FILES, box(96, 92, 700, 440)),
        Window(App.MUSIC, box(1010, 96, 400, 540)),
        Window(App.NOTES, box(380, 250, 720, 520)),
    )
        private set
    private val closed = mutableMapOf(App.TERMINAL to box(300, 190, 800, 500))

    // MARK: - Windows

    val front get() = windows.lastOrNull { !it.isHidden }?.app
    fun isRunning(app: App) = windows.any { it.app == app }
    fun isHidden(app: App) = windows.any { it.app == app && it.isHidden }

    fun open(app: App) {
        showsOverview = false
        val window = windows.firstOrNull { it.app == app } ?: Window(app, closed[app] ?: box(300, 190, 800, 500))
        windows = windows.filter { it.app != app } + window.copy(isHidden = false)
    }

    fun hide(app: App) = change(app) { it.copy(isHidden = true) }

    fun hideAll() {
        val hides = windows.any { !it.isHidden }
        windows = windows.map { it.copy(isHidden = hides) }
    }

    fun quit(app: App) {
        closed[app] = windows.firstOrNull { it.app == app }?.frame ?: return
        windows = windows.filter { it.app != app }
    }

    fun switchApp(forward: Boolean) {
        val running = App.entries.filter(::isRunning)
        if (running.isEmpty()) return
        open(running[(max(running.indexOf(front), 0) + if (forward) 1 else running.size - 1) % running.size])
    }

    private fun change(app: App?, edit: (Window) -> Window) {
        windows = windows.map { if (it.app == app) edit(it) else it }
    }

    fun tile(layout: String) {
        val app = front ?: return
        val area = Rect(12f, BAR + 12, WIDTH - 12, HEIGHT - 110)
        val gap = 6f
        val frame = when (layout) {
            "left" -> Rect(area.left, area.top, area.center.x - gap, area.bottom)
            "right" -> Rect(area.center.x + gap, area.top, area.right, area.bottom)
            "top" -> Rect(area.left, area.top, area.right, area.center.y - gap)
            "bottom" -> Rect(area.left, area.center.y + gap, area.right, area.bottom)
            "maximize", "fullscreen" -> area
            "center" -> Rect(area.center - Offset(410f, 270f), Size(820f, 540f))
            "minimize" -> return hide(app)
            "close" -> return quit(app)
            else -> return
        }
        change(app) { it.copy(frame = frame) }
    }

    /** All windows side by side, for Mission Control. */
    val overview: List<Pair<Window, Rect>>
        get() {
            val shown = windows.filter { !it.isHidden }
            val columns = min(shown.size, 2)
            if (columns == 0) return emptyList()
            val rows = (shown.size + columns - 1) / columns
            val cell = Size((WIDTH - 240) / columns, (HEIGHT - 250) / rows)
            return shown.mapIndexed { index, window ->
                val fit = minOf((cell.width - 50) / window.frame.width, (cell.height - 70) / window.frame.height, 1f)
                val size = Size(window.frame.width * fit, window.frame.height * fit)
                val middle = Offset(120 + cell.width * (index % columns + 0.5f), 90 + cell.height * (index / columns + 0.5f))
                window to Rect(middle - Offset(size.width / 2, size.height / 2), size)
            }
        }

    // MARK: - Pointer

    private fun windowAt(point: Offset) = windows.lastOrNull { !it.isHidden && it.frame.contains(point) }

    /** Whether this press takes hold of a window by its title bar. */
    fun press(point: Offset): Boolean {
        val window = if (showsOverview) null else windowAt(point)
        if (window == null) return false
        open(window.app)
        return point.y < window.frame.top + TITLE && point.x > window.frame.left + 84
    }

    fun dragFront(by: Offset) = change(front) { window ->
        val moved = window.frame.translate(by)
        window.copy(frame = moved.translate(0f, max(BAR - moved.top, 0f)))
    }

    /** Returns whether the click landed where text can be typed. */
    fun click(point: Offset, isDouble: Boolean): Boolean {
        val docked = App.entries.firstOrNull { dock(it).contains(point) }
        if (docked != null) {
            open(docked)
            return false
        }
        if (showsOverview) {
            val picked = overview.lastOrNull { it.second.contains(point) }
            if (picked != null) open(picked.first.app) else showsOverview = false
            return false
        }
        val window = windowAt(point) ?: return false
        open(window.app)
        val inside = point - window.frame.topLeft
        if (inside.y < TITLE) {
            when {
                isDouble -> tile("maximize")
                inside.x in 10f..32f -> quit(window.app)
                inside.x in 32f..53f -> hide(window.app)
                inside.x in 53f..76f -> tile("maximize")
            }
            return false
        }
        if (window.app == App.MUSIC && inside.y > window.frame.height - 90) {
            media(if (inside.x < window.frame.width * 0.4f) "prev" else if (inside.x > window.frame.width * 0.6f) "next" else "play_pause")
        }
        return window.app == App.NOTES || window.app == App.TERMINAL
    }

    fun scroll(by: Float, point: Offset) {
        if (windowAt(point)?.app == App.NOTES) noteScroll = (noteScroll + by).coerceIn(0f, 400f)
    }

    // MARK: - Keyboard

    /** [run] answers a command typed into Terminal. */
    fun type(text: String, run: (String) -> String) {
        when (front) {
            App.NOTES -> note += text
            App.TERMINAL -> for (character in text) {
                if (character != '\n') {
                    typed += character
                    continue
                }
                val output = if (typed == "clear") "" else run(typed)
                log = (if (typed == "clear") "" else log + typed + "\n") + (if (output.isEmpty()) "" else output + "\n") + PROMPT
                typed = ""
            }
            App.MUSIC -> if (text == " ") media("play_pause")
            else -> Unit
        }
    }

    fun erase() {
        when (front) {
            App.NOTES -> note = note.withoutLast()
            App.TERMINAL -> typed = typed.withoutLast()
            else -> Unit
        }
    }

    /** An emoji can take two characters. */
    private fun String.withoutLast() = if (isEmpty()) this else substring(0, offsetByCodePoints(length, -1))

    // MARK: - Sound and light

    fun volume(value: Int) {
        volume = value.coerceIn(0, 100)
        level = Level(isVolume = true, volume, now() + 1_500)
    }

    fun brightness(value: Int) {
        brightness = value.coerceIn(0, 100)
        level = Level(isVolume = false, brightness, now() + 1_500)
    }

    fun media(action: String) {
        val step = when (action) {
            "next" -> 1
            "prev" -> SONGS.size - 1
            else -> {
                isPlaying = !isPlaying
                return
            }
        }
        song = SONGS[(SONGS.indexOf(song) + step) % SONGS.size]
        played = 0
        isPlaying = true
    }

    /** Called every second. Returns whether the picture changed. */
    fun tick(): Boolean {
        if (isPlaying) {
            played += 1
            if (played >= song.seconds) media("next")
        }
        val levelIsOver = level?.let { it.until < now() } ?: false
        if (levelIsOver) level = null
        return levelIsOver || isPlaying && windows.any { it.app == App.MUSIC && !it.isHidden }
    }

    private fun now() = System.nanoTime() / 1_000_000

    companion object {
        const val WIDTH = 1512f
        const val HEIGHT = 982f
        const val BAR = 34f
        const val TITLE = 44f
        private const val PROMPT = "sample@mac ~ % "

        private val SONGS = listOf(
            Song("Blue Hour", "The Hinges", 214, listOf(0x2F6FD0, 0x8A4FB0, 0xE08A5C)),
            Song("Paper Boats", "Marlow & June", 187, listOf(0x0FA3A3, 0x2F6FD0, 0x1B2A6B)),
            Song("Slow Light", "Northwindow", 241, listOf(0xF2994A, 0xD0609A, 0x5B2A86)),
        )

        private fun box(x: Int, y: Int, width: Int, height: Int) = Rect(Offset(x.toFloat(), y.toFloat()), Size(width.toFloat(), height.toFloat()))

        /** Where an app sits in the dock. */
        fun dock(app: App): Rect {
            val side = 62f
            val gap = 14f
            val count = App.entries.size
            val start = (WIDTH - side * count - gap * (count - 1)) / 2
            return Rect(Offset(start + app.ordinal * (side + gap), HEIGHT - 90), Size(side, side))
        }

        /** The screen's average colors, as the Mac would send them. */
        fun glow(isDark: Boolean) =
            if (isDark) listOf(0x1B1F5E, 0x34267E, 0x4A2C8C, 0x5B2F86, 0x6A2F8F, 0xA8437F, 0xD9665F, 0xE58A54)
            else listOf(0x5FA8E8, 0x7FB9EE, 0xA5C9F0, 0xC5D3F0, 0xF0B8A8, 0xF5C7A0, 0xF7D3A5, 0xF9DDB0)
    }
}
