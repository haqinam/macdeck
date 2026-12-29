package com.roamresilient.macdeck.link

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.graphics.BitmapFactory
import android.hardware.display.DisplayManager
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.os.SystemClock
import android.view.Display
import android.view.Surface
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.unit.IntSize
import com.roamresilient.macdeck.input.KeyMap
import com.roamresilient.macdeck.link.MacSession.Button
import com.roamresilient.macdeck.link.MacSession.Phase
import com.roamresilient.macdeck.link.MacSession.PointerImage
import com.roamresilient.macdeck.link.MacSession.Route
import com.roamresilient.macdeck.sample.BitmapPainter
import com.roamresilient.macdeck.sample.SampleMac
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.plus
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import java.io.File
import kotlin.math.roundToInt
import kotlin.time.Duration.Companion.seconds
import com.roamresilient.macdeck.input.Modifier as Key

/** The live connection to the Mac: finds it, stays connected, and turns intent into messages. It lasts as long as [scope]. */
class LiveSession(context: Context, scope: CoroutineScope, override val preferences: Preferences) : MacSession {
    override var mac by mutableStateOf<SavedMac?>(null)
        private set
    override var isSample by mutableStateOf(false)
        private set
    override var hasLeft by mutableStateOf(false)
        private set
    private var saidLeaving: Long? = null
    override var phase by mutableStateOf<Phase>(Phase.Unpaired)
        private set
    override var state by mutableStateOf<MacState?>(null)
        private set
    override var latency by mutableStateOf<Double?>(null)
        private set
    override var route by mutableStateOf<Route?>(null)
        private set
    override var glow by mutableStateOf(List(8) { Color.Black })
        private set
    override var pictureSize by mutableStateOf(IntSize(16, 10))
        private set
    override var pointerImage by mutableStateOf<PointerImage?>(null)
        private set
    override var notice by mutableStateOf<String?>(null)
        private set
    override var assistant by mutableStateOf<AssistantStatus?>(null)
        private set
    override var dialogs by mutableStateOf(emptyList<MacDialog>())
        private set
    override var textFocusCount by mutableIntStateOf(0)
        private set

    private var soundIsOn by mutableStateOf(false)
    override var playsSound: Boolean
        get() = soundIsOn
        set(value) {
            if (value == soundIsOn) return
            soundIsOn = value
            audio.setEnabled(value)
            send("stream.config", "audio" to value)
        }

    private val predictor = PointerPredictor()
    override val pointer get() = predictor.position
    override var onPointer: ((Vec) -> Unit)? = null

    private val context = context.applicationContext
    // Not the immediate one: starting a connection from inside another has to wait until that has finished.
    private val scope = scope + Dispatchers.Main
    // Asynchronous, so a frame being drawn doesn't hold up the pointer.
    private val main = Handler.createAsync(Looper.getMainLooper())
    private val store = MacStore(context)
    private val video = VideoFeed()
    private val audio = AudioFeed()
    private var socket: MacSocket? = null
    private var sample: SampleMac? = null
    private var address: String? = null
    private var supervisor: Job? = null
    private var heartbeat: Job? = null
    private var noticeTimer: Job? = null
    private var loading: Job? = null
    private var lastClick = Long.MIN_VALUE / 2
    private var failures = 0
    private var isInUse = false
    private var wish: StreamWish? = null
    private var sentFrameRate = 0
    private val pressed = mutableSetOf<Button>()
    private var heldForPress = emptySet<Key>()
    private val icons = mutableMapOf<String, ImageBitmap>()

    private val savedLists = this.context.getSharedPreferences("lists", Context.MODE_PRIVATE)
    override val lists = SavedLists({ savedLists.getString("lists", null) }, { savedLists.edit().putString("lists", it).apply() })

    init {
        if (store.isPaired) {
            phase = Phase.Connecting
            loadMac()
        }
        video.onSizeChange = { width, height -> main.post { pictureSize = IntSize(width, height) } }
        video.onTooMuch = { main.post(::askForLess) }
        val connectivity = context.getSystemService(ConnectivityManager::class.java)
        val watcher = NetworkWatcher(isOffline = connectivity.activeNetwork == null)
        connectivity.registerDefaultNetworkCallback(watcher, main)
        scope.coroutineContext[Job]?.invokeOnCompletion {
            main.post {
                connectivity.unregisterNetworkCallback(watcher)
                resignActive()
                video.close()
                audio.close()
                sample?.server?.stop()
            }
        }
    }

    // MARK: - Pairing

    /** The key store sometimes fails for a moment, such as right after a restart, so one failed read isn't an answer. */
    private fun loadMac() {
        if (loading?.isActive == true) return
        loading = scope.launch {
            for (pause in listOf(0.2, 0.5, 1.0, 2.0, null)) {
                val saved = store.load()
                // The person may have paired again in the meantime.
                if (mac != null) return@launch
                if (saved != null) {
                    mac = saved
                    phase = Phase.Connecting
                    connect(after = 0.0)
                    return@launch
                }
                delay((pause ?: break).seconds)
            }
            phase = Phase.Unpaired
        }
    }

    override suspend fun pair(address: String, pin: String) {
        val paired = MacFinder.pair(address, pin, deviceName(Build.MANUFACTURER, Build.MODEL))
        loading?.cancel()
        store.save(paired)
        leaveSample()
        mac = paired
        lists.meetNewMac()
        // It may be a different Mac, and after a rejection the old phase would keep the pairing screen up.
        forgetState()
        phase = Phase.Connecting
        retryNow()
    }

    override fun visitSample() {
        loading?.cancel()
        leaveSample()
        val sample = SampleMac(File(context.cacheDir, "Sample Mac"), BitmapPainter(context))
        this.sample = sample
        isSample = true
        mac = SavedMac(SampleMac.NAME, sample.server.token, emptyList())
        forgetState()
        phase = Phase.Connecting
        retryNow()
        show("This is a sample. Pair your own Mac in Settings.", seconds = 6.0)
    }

    private fun leaveSample() {
        sample?.server?.stop()
        sample = null
        isSample = false
        pointerImage = null
    }

    override fun forgetMac() {
        loading?.cancel()
        disconnect()
        if (isSample) leaveSample() else store.forget()
        mac = null
        forgetState()
        phase = Phase.Unpaired
    }

    private fun forgetState() {
        hasLeft = false
        saidLeaving = null
        state = null
        assistant = null
        wish = null
        icons.clear()
        address = null
    }

    // MARK: - Staying connected

    override fun becomeActive() {
        if (isInUse) return
        isInUse = true
        if (mac == null && store.isPaired) loadMac()
        if (soundIsOn) audio.setEnabled(true)
        retryNow()
    }

    override fun resignActive() {
        isInUse = false
        audio.setEnabled(false)
        disconnect()
    }

    override fun retryNow() {
        failures = 0
        connect(after = 0.0)
    }

    private fun networkChanged() {
        // Moving from Wi-Fi to cellular leaves the old socket open but silent. Check it now, not after a timeout.
        if (!isInUse || mac == null || isSample) return
        val checked = socket
        if (phase == Phase.Live && checked != null) {
            ping()
            val asked = System.nanoTime()
            scope.launch {
                delay(2.seconds)
                if (socket === checked && phase == Phase.Live && checked.lastHeardAt - asked < 0) connectionLost()
            }
        } else if (phase != Phase.Rejected) {
            retryNow()
        }
    }

    private fun disconnect() {
        supervisor?.cancel()
        heartbeat?.cancel()
        socket?.close()
        socket = null
        video.end()
        // The Mac lets go of everything itself when a connection ends.
        pressed.clear()
        heldForPress = emptySet()
    }

    private fun connect(after: Double) {
        disconnect()
        if (!isInUse || mac == null) return
        if (phase == Phase.Live) phase = Phase.Lost(SystemClock.elapsedRealtime())
        if (state == null && phase != Phase.Rejected) phase = Phase.Connecting
        supervisor = scope.launch {
            delay(after.seconds)
            openSocket()
        }
    }

    private suspend fun openSocket() {
        var mac = mac ?: return
        val wish = wish ?: withContext(Dispatchers.Default) {
            StreamWish(if (Decoders.prefersHEVC) StreamWish.HEVC else StreamWish.H264)
        }.also { wish = it }
        sample?.let { sample ->
            val address = withContext(Dispatchers.IO) { sample.server.start() }
            mac = mac.copy(addresses = listOfNotNull(address), lastWorking = address)
        }
        // The address that worked last time is almost always right. Ask all of them only after it fails.
        var target = mac.lastWorking
        var answered = false
        if (!isSample && (target == null || failures > 0)) {
            MacFinder.firstToAnswer(mac.candidates)?.let { (winner, health) ->
                target = winner
                answered = true
                mac = mac.copy(name = health.hostname, addresses = MacFinder.addresses(health, mac.addresses, winner))
            }
        }
        val address = target
        val url = address?.let { socketURL(it, wish) }
        if (address == null || url == null) {
            connectionLost()
            return
        }
        // Give up early on a remembered address when there are others to ask.
        val deadline = if (failures == 0 && mac.candidates.size > 1) 2_500L else 8_000L
        socket = MacSocket(url, mac.token, Link(mac, address, mayBeRejected = answered)).apply { open(deadline) }
    }

    private fun socketURL(address: String, wish: StreamWish): HttpUrl? = address.toHttpUrlOrNull()?.newBuilder()
        ?.addPathSegment("ws")
        ?.addQueryParameter("device", deviceName(Build.MANUFACTURER, Build.MODEL))
        ?.addQueryParameter("cursor", "client")
        ?.addQueryParameter("codec", wish.codec)
        ?.addQueryParameter("fps", wish.frameRate(frameRate).toString())
        ?.addQueryParameter("quality", "90")
        ?.addQueryParameter("scale", wish.scale.toString())
        ?.build()

    /** What one socket brings, on its own thread. A frame is acknowledged and shown without waiting for the UI. */
    private inner class Link(val mac: SavedMac, val address: String, val mayBeRejected: Boolean) : MacSocket.Listener {
        /** Anything from the last connection must not touch this one, such as confirm its pointer moves. */
        private fun onMain(from: MacSocket, action: () -> Unit) {
            main.post { if (socket === from) action() }
        }

        override fun onOpen(socket: MacSocket) {
            Process.setThreadPriority(Process.THREAD_PRIORITY_URGENT_DISPLAY)
            video.begin { socket.send("stream.keyframe") }
            onMain(socket) { opened(mac, address) }
        }

        override fun onBinary(socket: MacSocket, bytes: ByteArray) {
            val packet = MediaPacket.read(bytes) ?: return
            if (packet.kind == MediaPacket.Kind.AUDIO) {
                audio.receive(packet)
            } else {
                socket.send("stream.ack", "seq" to packet.sequence)
                video.receive(packet)
            }
        }

        override fun onText(socket: MacSocket, text: String) {
            val message = IncomingMessage.read(text) ?: return
            if (message is IncomingMessage.PointerImage) {
                val image = BitmapFactory.decodeByteArray(message.png, 0, message.png.size)?.asImageBitmap() ?: return
                val pointer = PointerImage(image, message.width, message.height, message.hotX, message.hotY)
                onMain(socket) { pointerImage = pointer }
            } else {
                onMain(socket) { handle(message) }
            }
        }

        override fun onClose(socket: MacSocket) = onMain(socket) { closed(socket, address, mayBeRejected) }
    }

    /** More frames than the screen can show would only slow the link down. */
    private val frameRate: Int
        get() {
            if (!preferences.smoothMotion) return 60
            val display = context.getSystemService(DisplayManager::class.java).getDisplay(Display.DEFAULT_DISPLAY)
            val fastest = display?.supportedModes?.maxOfOrNull { it.refreshRate } ?: 60f
            return fastest.roundToInt().coerceIn(60, 120)
        }

    private fun opened(mac: SavedMac, address: String) {
        val found = mac.copy(lastWorking = address)
        if (found != this.mac) {
            this.mac = found
            if (!isSample) store.save(found)
        }
        this.address = address
        saidLeaving = null
        hasLeft = false
        latency = null
        val wish = wish ?: return
        sentFrameRate = wish.frameRate(frameRate)
        video.expect(sentFrameRate, triesAnyway = wish.easier(frameRate) == null)
        predictor.reset()
        route = null
        dialogs = emptyList()
        phase = Phase.Live
        refreshLists()
        if (soundIsOn) send("stream.config", "audio" to true)
        heartbeat = scope.launch {
            while (true) {
                ping()
                keepFrameRate()
                delay(1.seconds)
                // The first picture is big. Until it is through, silence is more likely a slow link than a dead one.
                val limit = if (latency == null) 10 else 5
                val heard = socket?.lastHeardAt ?: return@launch
                if (System.nanoTime() - heard > limit * 1_000_000_000L) {
                    connectionLost()
                    return@launch
                }
            }
        }
    }

    private fun keepFrameRate() {
        val wish = wish ?: return
        val wanted = wish.frameRate(frameRate)
        if (wanted == sentFrameRate) return
        sentFrameRate = wanted
        video.expect(wanted, triesAnyway = wish.easier(frameRate) == null)
        send("stream.config", "fps" to wanted)
    }

    /** Called when this device can't play what the Mac sends. */
    private fun askForLess() {
        val next = wish?.easier(frameRate) ?: return
        ask(next)
    }

    private fun ask(next: StreamWish) {
        wish = next
        sentFrameRate = next.frameRate(frameRate)
        video.expect(sentFrameRate, triesAnyway = next.easier(frameRate) == null)
        send("stream.config", "codec" to next.codec, "fps" to sentFrameRate, "scale" to next.scale)
    }

    private fun closed(socket: MacSocket, address: String, mayBeRejected: Boolean) {
        val mac = mac
        // Only worth asking an address that just answered. A silent one would hold up the next try.
        if (!mayBeRejected || phase == Phase.Live || mac == null) {
            connectionLost()
            return
        }
        scope.launch {
            val isRejected = MacFinder.isTokenRejected(mac, address)
            // Something else may have started a new connection meanwhile.
            if (this@LiveSession.socket !== socket) return@launch
            if (isRejected) {
                disconnect()
                phase = Phase.Rejected
            } else {
                connectionLost()
            }
        }
    }

    private fun connectionLost() {
        if (phase !is Phase.Lost && phase != Phase.Rejected) phase = Phase.Lost(SystemClock.elapsedRealtime())
        if (saidLeaving?.let { SystemClock.elapsedRealtime() - it < 120_000 } == true) hasLeft = true
        saidLeaving = null
        latency = null
        failures += 1
        connect(after = retryDelay(failures))
    }

    /** Notices when this device moves to another network. */
    private inner class NetworkWatcher(isOffline: Boolean) : ConnectivityManager.NetworkCallback() {
        private var network: Network? = null
        private var carriers = emptyList<Int>()
        private var addresses = emptySet<Any>()
        // The first report only describes the network the app started on.
        private var last: Any? = if (isOffline) OFFLINE else null
        private var settling: Job? = null

        override fun onAvailable(network: Network) {
            this.network = network
            report()
        }

        override fun onLost(network: Network) {
            this.network = null
            report()
        }

        // Under a VPN such as Tailscale, a move from Wi-Fi to cellular shows only here.
        override fun onCapabilitiesChanged(network: Network, capabilities: NetworkCapabilities) {
            carriers = CARRIERS.filter(capabilities::hasTransport)
            report()
        }

        override fun onLinkPropertiesChanged(network: Network, properties: LinkProperties) {
            addresses = properties.linkAddresses.map { it.address }.toSet()
            report()
        }

        /** One change arrives as several reports in a row. */
        private fun report() {
            settling?.cancel()
            settling = scope.launch {
                delay(100)
                val now = network?.let { listOf(it, carriers, addresses) } ?: OFFLINE
                val isNews = last != null && last != now
                last = now
                if (isNews && now != OFFLINE) networkChanged()
            }
        }
    }

    // MARK: - Messages in

    private fun handle(message: IncomingMessage) {
        when (message) {
            is IncomingMessage.State -> state = message.state
            is IncomingMessage.Pong -> {
                // Only now has the connection proved itself. One that opens and drops at once keeps backing off.
                failures = 0
                val sample = (clock - message.sentAt) * 1000
                latency = latency?.let { it * 0.7 + sample * 0.3 } ?: sample
            }
            is IncomingMessage.Pointer -> {
                predictor.confirm(message.at, message.number)
                onPointer?.invoke(pointer)
            }
            is IncomingMessage.PointerImage -> Unit
            is IncomingMessage.Glow -> glow = message.colors
            is IncomingMessage.Route -> route = message.route
            // Only answer the person's own click. A window that opens by itself shouldn't raise a keyboard.
            is IncomingMessage.TextFocus -> if (message.isText && SystemClock.elapsedRealtime() - lastClick < 1_200) textFocusCount += 1
            is IncomingMessage.Clipboard -> copy(message.text)
            is IncomingMessage.Notice -> show(message.text)
            is IncomingMessage.Assistant -> assistant = message.status
            is IncomingMessage.Dialogs -> dialogs = message.dialogs
            IncomingMessage.Leaving -> saidLeaving = SystemClock.elapsedRealtime()
        }
    }

    private fun copy(text: String) {
        if (text.isEmpty()) {
            show("There is no text to copy on your Mac")
            return
        }
        try {
            context.getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText("", text))
        } catch (error: RuntimeException) {
            // Android can't pass around more than about half a million characters.
            show("That's too much text to copy")
            return
        }
        // From Android 13 on, the system itself shows what was copied.
        if (Build.VERSION.SDK_INT < 33) show("Copied from your Mac")
    }

    override fun show(text: String, seconds: Double) {
        notice = text
        noticeTimer?.cancel()
        noticeTimer = scope.launch {
            delay(seconds.seconds)
            notice = null
        }
    }

    // MARK: - Messages out

    private fun send(type: String, vararg fields: Pair<String, Any>) {
        if (phase == Phase.Live) socket?.send(type, *fields)
    }

    /** Seconds since the app started counting. How long the device has been on is nobody else's business. */
    private val clockStart = System.nanoTime()
    private val clock get() = (System.nanoTime() - clockStart) / 1e9

    private fun ping() = send("ping", "ts" to clock)

    /** The Mac ignores input while it is paused, so predicting a move then would only drift. */
    private val canPoint get() = phase == Phase.Live && state?.paused != true

    override fun setVideoSurface(surface: Surface?) = video.setSurface(surface)

    override fun movePointer(dx: Double, dy: Double) {
        if (!canPoint) return
        val display = state?.activeDisplay
        val width = maxOf(display?.pointWidth ?: 1512.0, 1.0)
        val height = maxOf(display?.pointHeight ?: 982.0, 1.0)
        val number = predictor.moveBy(Vec(dx / width, dy / height))
        onPointer?.invoke(pointer)
        send("mouse.move", "dx" to dx, "dy" to dy, "n" to number, "confine" to true)
    }

    override fun placePointer(at: Vec) {
        if (!canPoint) return
        val number = predictor.placeAt(at)
        onPointer?.invoke(pointer)
        send("mouse.abs", "x" to at.x, "y" to at.y, "n" to number)
    }

    /** Sends the [count]th click of a multi-click. Earlier clicks were already sent as they happened. */
    override fun click(button: Button, count: Int) {
        if (button == Button.LEFT) lastClick = SystemClock.elapsedRealtime()
        // A click can't carry modifier keys itself, so they are held around it.
        val held = activeModifiers
        hold(held)
        send("mouse.click", "button" to button.wire, "count" to count, "onlyLast" to true)
        letGo(held)
        latched = emptySet()
    }

    /** Modifiers held on screen stay down until the release, for an ⌥-drag or a ⇧-drag. */
    override fun press(button: Button, count: Int) {
        if (phase != Phase.Live || button in pressed) return
        if (pressed.isEmpty()) {
            heldForPress = activeModifiers
            hold(heldForPress)
            latched = emptySet()
        }
        pressed += button
        send("mouse.down", "button" to button.wire, "count" to count)
    }

    /** Does nothing if the press was on a connection that has since dropped. */
    override fun release(button: Button, count: Int) {
        if (!pressed.remove(button)) return
        send("mouse.up", "button" to button.wire, "count" to count)
        if (pressed.isNotEmpty()) return
        letGo(heldForPress)
        heldForPress = emptySet()
    }

    private fun hold(keys: Set<Key>) = keys.forEach { send("key.down", "code" to it.code, "modifiers" to listOf(it.wire)) }
    private fun letGo(keys: Set<Key>) = keys.forEach { send("key.up", "code" to it.code) }

    override fun scroll(dx: Double, dy: Double) {
        if (!canPoint) return
        val sign = if (preferences.naturalScrolling) 1 else -1
        send("mouse.scroll", "dx" to dx * sign, "dy" to dy * sign)
    }

    override fun gesture(name: String) = send("gesture", "name" to name)
    override fun shortcut(name: String) = send("shortcut", "name" to name)

    // MARK: - Keyboard

    override var latched by mutableStateOf(emptySet<Key>())
        private set
    override var locked by mutableStateOf(emptySet<Key>())
        private set

    override fun toggle(modifier: Key) {
        when (modifier) {
            in locked -> locked -= modifier
            in latched -> {
                latched -= modifier
                locked += modifier
            }
            else -> latched += modifier
        }
    }

    override fun tapKey(code: String, extra: Set<Key>) {
        send("key.tap", "code" to code, "modifiers" to (activeModifiers + extra).map { it.wire })
        latched = emptySet()
    }

    override fun hardwareKey(code: String, isDown: Boolean, modifiers: Set<Key>) =
        send(if (isDown) "key.down" else "key.up", "code" to code, "modifiers" to modifiers.map { it.wire })

    override fun type(text: String) {
        val key = if (activeModifiers.isEmpty()) null else KeyMap.forText(text)
        if (key != null) {
            tapKey(key.code, if (key.needsShift) setOf(Key.SHIFT) else emptySet())
            return
        }
        for (stroke in Stroke.read(text)) {
            when (stroke) {
                is Stroke.Key -> tapKey(stroke.code)
                is Stroke.Text -> {
                    // No key types this, so there is nothing for a modifier to apply to.
                    latched = emptySet()
                    send("key.text", "text" to stroke.text)
                }
            }
        }
    }

    override fun reply(text: String) {
        if (!typeAsIs(text)) return
        val typedOn = socket
        scope.launch {
            // Terminal apps take text and Return that arrive together for something pasted, and don't send it.
            delay(200)
            if (socket === typedOn) send("key.tap", "code" to "Enter", "modifiers" to emptyList<String>())
        }
    }

    override fun typePath(path: String) {
        val text = MacRemote.typedPath(path) ?: return
        if (typeAsIs("$text ")) show("Typed into ${state?.activeApp?.name ?: "your Mac"}")
    }

    /** Leaves out held modifiers, which would turn a short reply into a shortcut. */
    private fun typeAsIs(text: String): Boolean {
        if (!canPoint) return false
        latched = emptySet()
        locked = emptySet()
        send("key.text", "text" to text)
        return true
    }

    // MARK: - Files, commands and saved lists

    /** Also between connections: picking a photo leaves the app, and sending it starts before the picture is back. */
    override val remote get() = address?.let { address -> mac?.let { MacRemote(address, it.token) } }

    override fun refreshLists() {
        // The sample keeps no lists, and mustn't count as the Mac these were last shared with.
        val remote = remote.takeUnless { isSample } ?: return
        scope.launch { lists.sync(remote) }
    }

    override fun changeLists(edit: (SavedLists.Content) -> SavedLists.Content) {
        lists.change(edit)
        refreshLists()
    }

    // MARK: - Ask Your Mac

    override fun startTask(text: String, place: AssistantStatus.Place?) {
        if (place == null) send("assistant.start", "text" to text) else send("assistant.start", "text" to text, "place" to place.id)
    }

    override fun guideTask(text: String) = send("assistant.guide", "text" to text)
    override fun pauseTask() = send("assistant.pause")
    override fun resumeTask() = send("assistant.resume")
    override fun stopTask() = send("assistant.stop")
    override fun clearTask() = send("assistant.clear")
    override fun answer(ask: AssistantStatus.Ask, text: String) = send("assistant.answer", "id" to ask.id, "text" to text)
    override fun decide(ask: AssistantStatus.Ask, allows: Boolean, forWholeTask: Boolean) =
        send("assistant.decide", "id" to ask.id, "allow" to allows, "always" to forWholeTask)

    override fun answer(dialog: MacDialog, button: MacDialog.Button) = send("dialog.answer", "id" to dialog.id, "button" to button.id)

    // MARK: - The Mac itself

    override fun activate(app: MacState.App) = send("app.activate", "bundleId" to app.bundleId)
    override fun hide(app: MacState.App) = send("app.hide", "bundleId" to app.bundleId)
    override fun quit(app: MacState.App) = send("app.quit", "bundleId" to app.bundleId)
    override fun launch(app: MacState.InstalledApp) = send("app.launch", "nameOrPath" to app.path)
    override fun tile(layout: String) = send("window.tile", "layout" to layout)
    override fun media(action: String) = send("sys.media", "action" to action)
    override fun setVolume(value: Int) = send("sys.volume", "value" to value)
    override fun setBrightness(value: Int) = send("sys.brightness", "value" to value)
    override fun lockMac() = send("sys.power", "action" to "lock")
    override fun setKeepAwake(on: Boolean) = send("sys.toggle", "name" to "caffeinate", "value" to on)
    override fun setDarkMode(on: Boolean) = send("sys.toggle", "name" to "dark_mode", "value" to on)
    override fun copyFromMac() = send("clipboard.get")
    override fun pasteToMac(text: String) = send("clipboard.set", "text" to text, "paste" to true)

    override fun showDisplay(index: Int) {
        send("sys.display", "index" to index)
        // What was too much on one display may be fine on another.
        wish?.takeIf { it != it.best }?.let { ask(it.best) }
    }

    override suspend fun reachability(): Reachability.Answer {
        val mac = mac ?: return Reachability.Answer.Unreachable
        return MacFinder.reachability(mac, address ?: return Reachability.Answer.Unreachable)
    }

    override suspend fun icon(app: MacState.App) = icon(app.id, "bundle", app.bundleId)
    override suspend fun icon(app: MacState.InstalledApp) = icon(app.path, "path", app.path)

    private suspend fun icon(key: String, name: String, value: String): ImageBitmap? {
        icons[key]?.let { return it }
        val png = MacFinder.icon(name, value, mac ?: return null, address ?: return null) ?: return null
        val image = withContext(Dispatchers.Default) { BitmapFactory.decodeByteArray(png, 0, png.size) }?.asImageBitmap() ?: return null
        icons[key] = image
        return image
    }

    private companion object {
        const val OFFLINE = "offline"
        val CARRIERS = listOf(
            NetworkCapabilities.TRANSPORT_WIFI, NetworkCapabilities.TRANSPORT_CELLULAR,
            NetworkCapabilities.TRANSPORT_ETHERNET, NetworkCapabilities.TRANSPORT_VPN,
        )
    }
}
