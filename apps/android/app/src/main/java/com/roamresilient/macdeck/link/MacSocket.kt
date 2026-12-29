package com.roamresilient.macdeck.link

import okhttp3.HttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import okio.ByteString
import java.net.InetAddress
import java.net.Proxy
import java.net.Socket
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import javax.net.SocketFactory

/** One WebSocket to the Mac. It is used once: reconnecting makes a new one. */
class MacSocket(private val url: HttpUrl, private val token: String, private val listener: Listener) {
    /** All of these are called on the socket's reading thread, and never after [close] has returned, except [onText]. */
    interface Listener {
        fun onOpen(socket: MacSocket)
        fun onBinary(socket: MacSocket, bytes: ByteArray)
        /** One that is being read while the socket closes can still arrive. */
        fun onText(socket: MacSocket, text: String)
        /** Can come from any thread. */
        fun onClose(socket: MacSocket)
    }

    private val lock = Any()
    // Both are guarded by the lock.
    private var isOpen = false
    private var isOver = false
    @Volatile private var webSocket: WebSocket? = null

    /** When anything last arrived, in `System.nanoTime()`. Video counts: a slow link can be busy with one for seconds. */
    @Volatile var lastHeardAt = System.nanoTime()
        private set

    /** The client's own timeouts don't cover a name lookup that hangs, so [deadlineMillis] covers everything up to the open socket. */
    fun open(deadlineMillis: Long) {
        val request = Request.Builder().url(url).header("Authorization", "Bearer $token").build()
        webSocket = client.newWebSocket(request, Events())
        timer.schedule({ if (synchronized(lock) { !isOpen }) finish() }, deadlineMillis, TimeUnit.MILLISECONDS)
    }

    fun close() {
        synchronized(lock) { isOver = true }
        webSocket?.cancel()
    }

    /** Does nothing if the socket isn't open or a field is a number JSON can't carry. */
    fun send(type: String, vararg fields: Pair<String, Any>) {
        webSocket?.send(messageText(type, *fields) ?: return)
    }

    private fun finish() {
        synchronized(lock) {
            if (isOver) return
            isOver = true
        }
        webSocket?.cancel()
        listener.onClose(this)
    }

    /** Holding the lock keeps an old socket's last frame from overlapping a new one's first. */
    private inline fun deliver(body: () -> Unit) {
        lastHeardAt = System.nanoTime()
        synchronized(lock) { if (!isOver) body() }
    }

    private inner class Events : WebSocketListener() {
        override fun onOpen(webSocket: WebSocket, response: Response) {
            this@MacSocket.webSocket = webSocket
            deliver {
                isOpen = true
                listener.onOpen(this@MacSocket)
            }
        }

        override fun onMessage(webSocket: WebSocket, bytes: ByteString) {
            val message = bytes.toByteArray()
            deliver { listener.onBinary(this@MacSocket, message) }
        }

        override fun onMessage(webSocket: WebSocket, text: String) {
            lastHeardAt = System.nanoTime()
            if (!synchronized(lock) { isOver }) listener.onText(this@MacSocket, text)
        }

        override fun onClosing(webSocket: WebSocket, code: Int, reason: String) = finish()
        override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) = finish()
    }

    private companion object {
        val timer = Executors.newSingleThreadScheduledExecutor { Thread(it, "macdeck.deadline").apply { isDaemon = true } }

        /** Shared with nothing else, so its threads only ever read a Mac's socket. The session sends its own pings. */
        val client = OkHttpClient.Builder()
            .connectTimeout(5, TimeUnit.SECONDS)
            .proxy(Proxy.NO_PROXY)
            .socketFactory(PromptSockets)
            .build()
    }
}

/** OkHttp leaves the system's delay for small packets on, which would hold back every pointer move. */
private object PromptSockets : SocketFactory() {
    private val system = getDefault()

    private fun Socket.promptly() = apply { tcpNoDelay = true }

    override fun createSocket() = system.createSocket().promptly()
    override fun createSocket(host: String, port: Int) = system.createSocket(host, port).promptly()
    override fun createSocket(host: String, port: Int, local: InetAddress, localPort: Int) =
        system.createSocket(host, port, local, localPort).promptly()
    override fun createSocket(host: InetAddress, port: Int) = system.createSocket(host, port).promptly()
    override fun createSocket(host: InetAddress, port: Int, local: InetAddress, localPort: Int) =
        system.createSocket(host, port, local, localPort).promptly()
}
