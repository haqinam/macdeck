package com.roamresilient.macdeck.sample

import androidx.compose.ui.geometry.Offset
import com.roamresilient.macdeck.input.KeyMap
import com.roamresilient.macdeck.sample.SampleDesktop.App
import com.roamresilient.macdeck.sample.SampleServer.Client
import com.roamresilient.macdeck.sample.SampleServer.Request
import com.roamresilient.macdeck.sample.SampleServer.Response
import org.json.JSONObject
import java.io.File
import java.util.Base64
import java.util.UUID

/** Turns the sample's screen into pictures. */
internal interface SamplePainter {
    /** Pixels for each of the desktop's points. */
    val scale: Float
    fun screen(desktop: SampleDesktop): ByteArray
    fun wallpaper(isDark: Boolean): ByteArray
    fun icon(app: App): ByteArray
    /** 18 by 24 points, with its tip at 2, 2. */
    fun arrow(): ByteArray
}

/** A pretend Mac inside the app, to try MacDeck before setting up a real one. Nothing it does leaves this device. */
internal class SampleMac(folder: File, private val painter: SamplePainter) : SampleServer.Handler {
    val server = SampleServer(this)
    private val desktop = SampleDesktop()
    private val disk by lazy {
        SampleDisk(folder, mapOf("Dusk.jpg" to { painter.wallpaper(isDark = true) }, "Morning.jpg" to { painter.wallpaper(isDark = false) }))
    }
    private var pointer = Offset(900f, 420f)
    private var isPressed = false
    private var isDragging = false
    private var sequence = 0
    private var isDrawing = false
    private var needsDrawing = false
    private var clock = 0
    private var staysAwake = true
    private var task: Task? = null

    private data class Task(
        val request: String,
        val id: String = UUID.randomUUID().toString(),
        val state: String = "starting",
        val doing: String = "Making a plan",
        val step: Int = 0,
        val asks: Boolean = false,
        val isAllowed: Boolean = false,
        val answer: String = "",
        val unmet: List<String> = emptyList(),
    ) {
        val isOver get() = state == "done" || state == "failed" || state == "stopped"
    }

    // MARK: - Out

    override fun opened(client: Client) {
        client.send("cursor.image", "png" to Base64.getEncoder().encodeToString(painter.arrow()), "w" to 18, "h" to 24, "hx" to 2, "hy" to 2)
        client.send("glow", "c" to SampleDesktop.glow(desktop.isDark))
        client.send("route", "direct" to true, "relay" to "")
        client.send("assistant", "data" to assistant())
        report(0, client)
        sendState()
        draw()
        clock += 1
        keepTime(clock)
    }

    override fun closed() {
        clock += 1
    }

    /** Goes on until the next connection, or until there is none. */
    private fun keepTime(turn: Int): Unit = server.post(1_000) {
        if (turn == clock) {
            advanceTask()
            if (desktop.tick()) draw()
            keepTime(turn)
        }
    }

    private fun report(number: Int, client: Client) =
        client.send("cursor", "x" to pointer.x / SampleDesktop.WIDTH, "y" to pointer.y / SampleDesktop.HEIGHT, "n" to number)

    private fun say(text: String) = server.broadcast("toast", "level" to "info", "message" to text)
    private fun sendState() = server.broadcast("state", "data" to state())

    /** Draws at most one picture at a time, and always ends with the newest. */
    private fun draw() {
        if (!server.hasClients) return
        if (isDrawing) {
            needsDrawing = true
            return
        }
        isDrawing = true
        needsDrawing = false
        val picture = painter.screen(desktop)
        sequence += 1
        val width = (SampleDesktop.WIDTH * painter.scale).toInt()
        val height = (SampleDesktop.HEIGHT * painter.scale).toInt()
        val header = ByteArray(16)
        header[0] = 1
        header[1] = 1
        header[4] = (width shr 8).toByte()
        header[5] = width.toByte()
        header[6] = (height shr 8).toByte()
        header[7] = height.toByte()
        for (index in 0..3) header[8 + index] = (sequence shr (24 - index * 8)).toByte()
        server.broadcast(header + picture)
        // Leaves room for pointer moves between two pictures.
        server.post(20) {
            isDrawing = false
            if (needsDrawing) draw()
        }
    }

    private fun state(): Map<String, Any> = mapOf(
        "hostname" to NAME, "paused" to false, "activeDisplayIndex" to 0,
        "displays" to listOf(
            mapOf("index" to 0, "name" to "Built-in Display", "scale" to painter.scale.toDouble(),
                "width" to (SampleDesktop.WIDTH * painter.scale).toDouble(), "height" to (SampleDesktop.HEIGHT * painter.scale).toDouble())
        ),
        "volume" to desktop.volume, "muted" to false, "brightness" to desktop.brightness, "darkMode" to desktop.isDark, "caffeinate" to staysAwake,
        "battery" to mapOf("present" to true, "percent" to 82, "charging" to true),
        "runningApps" to App.entries.filter(desktop::isRunning).map {
            mapOf("name" to it.title, "bundleId" to it.id, "isActive" to (it == desktop.front), "isHidden" to desktop.isHidden(it))
        },
        "installedApps" to App.entries.map { mapOf("name" to it.title, "path" to it.id) },
        "permissions" to mapOf("screenRecording" to true, "accessibility" to true),
    )

    // MARK: - In

    override fun received(message: JSONObject, client: Client) {
        val type = message.optString("t")
        val name = message.optString("name")
        fun number(key: String) = message.optDouble(key, 0.0).toFloat()
        fun app(key: String) = App.entries.firstOrNull { it.id == message.optString(key) }

        // The assistant stops as soon as the person takes over, as on a real Mac.
        if ((type.startsWith("mouse.") || type.startsWith("key.")) && task?.state == "working") change { it.copy(state = "paused") }
        when (type) {
            "ping" -> return client.send("pong", "ts" to message.optDouble("ts", 0.0))
            "stream.ack", "stream.config" -> return
            "stream.keyframe" -> Unit
            "mouse.move" -> move(pointer + Offset(number("dx"), number("dy")))
            "mouse.abs" -> move(Offset(number("x") * SampleDesktop.WIDTH, number("y") * SampleDesktop.HEIGHT))
            "mouse.down" -> {
                isPressed = message.optString("button") == "left"
                if (isPressed) isDragging = desktop.press(pointer)
            }
            "mouse.up" -> {
                if (isPressed && !isDragging) click(client)
                isPressed = false
                isDragging = false
            }
            "mouse.click" -> if (message.optString("button") == "right") say("Right-click") else click(client, isDouble = message.optInt("count") > 1)
            "mouse.scroll" -> desktop.scroll(number("dy"), pointer)
            "gesture" -> when (name) {
                "mission_control", "app_expose" -> desktop.showsOverview = !desktop.showsOverview
                "space_left", "space_right" -> desktop.switchApp(forward = name == "space_right")
                "show_desktop" -> desktop.hideAll()
            }
            "shortcut" -> say(if (name == "spotlight") "Spotlight opens on a real Mac" else "Works on a real Mac")
            "key.tap", "key.down" -> {
                val held = message.optJSONArray("modifiers")
                key(message.optString("code"), List(held?.length() ?: 0) { held?.optString(it) }.toSet())
            }
            "key.text" -> enter(message.optString("text"))
            "sys.volume" -> desktop.volume(message.optInt("value"))
            "sys.brightness" -> desktop.brightness(message.optInt("value"))
            "sys.media" -> desktop.media(message.optString("action"))
            "sys.toggle" -> if (name == "dark_mode") {
                desktop.isDark = message.optBoolean("value", !desktop.isDark)
                server.broadcast("glow", "c" to SampleDesktop.glow(desktop.isDark))
            } else {
                staysAwake = message.optBoolean("value", !staysAwake)
            }
            "sys.power" -> say("Your own Mac would lock now")
            "app.activate" -> app("bundleId")?.let(desktop::open)
            "app.launch" -> app("nameOrPath")?.let(desktop::open)
            "app.hide" -> app("bundleId")?.let(desktop::hide)
            "app.quit" -> app("bundleId")?.let(desktop::quit)
            "window.tile" -> desktop.tile(message.optString("layout"))
            "clipboard.get" -> client.send("clipboard", "text" to desktop.note)
            "clipboard.set" -> {
                enter(message.optString("text"))
                say("Pasted")
            }
            "assistant.start" -> if (task?.isOver != false) {
                task = Task(message.optString("text"))
                sendAssistant()
            }
            "assistant.pause" -> if (task?.state == "working") change { it.copy(state = "paused") }
            "assistant.resume" -> if (task?.state == "paused") change { it.copy(state = "working") }
            "assistant.guide" -> say("Note added")
            "assistant.stop" -> if (task?.isOver == false) change { it.copy(state = "stopped", asks = false) }
            "assistant.clear" -> {
                if (task?.isOver == true) task = null
                sendAssistant()
            }
            "assistant.decide" -> decide(message.optBoolean("allow"))
            else -> return
        }
        if (type.startsWith("mouse.") && message.has("n")) report(message.optInt("n"), client)
        // A pointer that only moves changes neither the picture nor the state. The app draws it.
        val isMove = type == "mouse.move" || type == "mouse.abs"
        if (isMove && !isDragging) return
        if (!isMove && !type.startsWith("assistant.")) sendState()
        draw()
    }

    private fun move(to: Offset) {
        val next = Offset(to.x.coerceIn(0f, SampleDesktop.WIDTH - 1), to.y.coerceIn(0f, SampleDesktop.HEIGHT - 1))
        if (isDragging) desktop.dragFront(next - pointer)
        pointer = next
    }

    private fun click(client: Client, isDouble: Boolean = false) = client.send("focus", "text" to desktop.click(pointer, isDouble))

    private fun key(code: String, modifiers: Set<String?>) {
        if ("cmd" in modifiers) {
            when (code) {
                "KeyW", "KeyQ" -> desktop.front?.let(desktop::quit)
                "KeyM", "KeyH" -> desktop.front?.let(desktop::hide)
                "Tab" -> desktop.switchApp(forward = "shift" !in modifiers)
            }
            return
        }
        if ("ctrl" in modifiers || "opt" in modifiers) return
        when (code) {
            "Backspace" -> desktop.erase()
            "Enter", "NumpadEnter" -> enter("\n")
            "Escape" -> desktop.showsOverview = false
            else -> KeyMap.textFor(code, isShifted = "shift" in modifiers)?.let(::enter)
        }
    }

    private fun enter(text: String) = desktop.type(text) { disk.run(it).output }

    // MARK: - Ask Your Mac

    private fun change(edit: (Task) -> Task) {
        task = edit(task ?: return)
        sendAssistant()
    }

    private fun sendAssistant() = server.broadcast("assistant", "data" to assistant())

    private fun decide(isAllowed: Boolean) {
        if (task?.asks != true) return
        change {
            if (isAllowed) it.copy(asks = false, isAllowed = true, state = "working", doing = "Moving the files")
            else it.copy(asks = false, state = "failed", answer = "Nothing was moved.", unmet = listOf("You didn't allow the files to be moved."))
        }
    }

    /** Acts out one task, so its plan, questions and controls can be seen. */
    private fun advanceTask() {
        val task = task ?: return
        when {
            task.state == "starting" -> change { it.copy(state = "working", doing = "Looking at the screen") }
            task.state != "working" -> Unit
            task.step == 2 && !task.isAllowed -> change { it.copy(state = "asking", asks = true) }
            task.step >= STEPS.size - 1 -> change {
                it.copy(state = "done", step = STEPS.size, answer = "This is how a finished task looks. On your own Mac, it does what you ask.")
            }
            else -> change { it.copy(step = it.step + 1, doing = "Working in Files") }
        }
    }

    private fun assistant(): Map<String, Any> {
        val place = mapOf("id" to "sample", "name" to "This Mac", "isThisMac" to true)
        val task = task ?: return mapOf("places" to listOf(place))
        val steps = STEPS.mapIndexed { index, title ->
            val state = if (index < task.step) "done" else if (index == task.step && !task.isOver) "working" else "waiting"
            mapOf("id" to "$index", "title" to title, "state" to state)
        }
        val ask = mapOf(
            "id" to task.id, "question" to "Approve this action?",
            "actions" to listOf(mapOf("title" to "Run a command", "detail" to "mv ~/Desktop/Screenshot*.png ~/Desktop/Screenshots/")),
        )
        val data = mapOf(
            "id" to task.id, "request" to task.request, "place" to place, "state" to task.state, "doing" to task.doing, "answer" to task.answer,
            "unmet" to task.unmet, "problem" to "", "isLost" to false, "steps" to if (task.state == "starting") emptyList() else steps,
        )
        return mapOf("places" to listOf(place), "task" to if (task.asks) data + ("ask" to ask) else data)
    }

    // MARK: - HTTP

    override fun answer(request: Request): Response = when ("${request.method} ${request.path}") {
        "GET /api/health" -> Response.json("app" to "MacDeck", "hostname" to NAME)
        "GET /api/state" -> Response.json(*state().toList().toTypedArray())
        "GET /api/icon" -> {
            val id = request.query("bundle") ?: request.query("path")
            App.entries.firstOrNull { it.id == id }?.let { Response(200, "image/png", painter.icon(it)) } ?: Response.json("error" to "Not found", status = 404)
        }
        "GET /api/reachability" -> Response.json("items" to listOf(
            finding("login", "good", "Opens by itself", "At login, and again if it ever crashes or freezes."),
            finding("restart", "warning", "A restart needs you at the Mac", "FileVault keeps a Mac locked, and off Tailscale, until someone enters the password on it."),
            finding("tailscale", "good", "Tailscale is on", "On your own Mac, this shows how long you stay signed in."),
            finding("power", "good", "Stays awake", "While it's plugged in and the lid is open."),
        ))
        "GET /api/files" -> disk.list(request.query("path"))
        "GET /api/files/download" -> disk.read(request.query("path"))
        "POST /api/files/upload" -> disk.write(request.body, request.query("name"), request.query("dir"))
        "POST /api/files/reveal" -> {
            desktop.open(App.FILES)
            sendState()
            draw()
            Response.json("ok" to true)
        }
        "POST /api/terminal/exec" -> {
            val (code, output) = disk.run(request.json.optString("command"))
            Response.json("exitCode" to code, "stdout" to if (code == 0) output else "", "stderr" to if (code == 0) "" else output)
        }
        else -> Response.json("error" to "Not found", status = 404)
    }

    private fun finding(id: String, level: String, title: String, detail: String) = mapOf("id" to id, "level" to level, "title" to title, "detail" to detail)

    companion object {
        const val NAME = "Sample Mac"
        private val STEPS = listOf("Look at the desktop", "Make a folder called Screenshots", "Move the screenshots into it", "Check that nothing was missed")
    }
}
