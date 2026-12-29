package com.roamresilient.macdeck.sample

import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import org.json.JSONException
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.DataInputStream
import java.io.IOException
import java.io.OutputStream
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.security.MessageDigest
import java.util.Base64
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

/**
 * Speaks the Mac app's protocol to this app only, over this device's own loopback. The rest of the app can't tell the
 * sample from a real Mac, so everything works on it without special cases. See docs/PROTOCOL.md.
 *
 * Every call to [handler] happens on one thread, and so does everything that [post] is given.
 */
class SampleServer(private val handler: Handler) {
    interface Handler {
        fun answer(request: Request): Response
        fun opened(client: Client)
        fun received(message: JSONObject, client: Client)
        fun closed()
    }

    class Request(val method: String, private val url: HttpUrl, val body: ByteArray) {
        val path: String get() = url.encodedPath
        fun query(name: String): String? = url.queryParameter(name)
        val json: JSONObject get() = try { JSONObject(String(body)) } catch (_: JSONException) { JSONObject() }
    }

    class Response(val status: Int, val type: String, val body: ByteArray) {
        companion object {
            fun json(vararg fields: Pair<String, Any?>, status: Int = 200) =
                Response(status, "application/json", JSONObject(mapOf(*fields)).toString().toByteArray())
        }
    }

    val token = UUID.randomUUID().toString()
    private val worker = Executors.newSingleThreadScheduledExecutor { Thread(it, "macdeck.sample").apply { isDaemon = true } }
    private var listener: ServerSocket? = null
    // Only touched on the worker.
    private val clients = mutableSetOf<Client>()
    val hasClients get() = clients.isNotEmpty()

    /** Returns the address to connect to, or null. The port is a new one each time the sample is opened. */
    fun start(): String? = try {
        val open = listener ?: ServerSocket(0, 16, InetAddress.getByAddress(byteArrayOf(127, 0, 0, 1))).also { socket ->
            listener = socket
            thread(isDaemon = true, name = "macdeck.sample.listen") { listen(socket) }
        }
        "http://127.0.0.1:${open.localPort}"
    } catch (_: IOException) {
        null
    }

    /** For good. */
    fun stop() {
        quietly { listener?.close() }
        post { clients.toList().forEach { it.close() } }
        worker.shutdown()
    }

    fun post(delayMillis: Long = 0, work: () -> Unit) {
        try {
            worker.schedule({ runCatching(work) }, delayMillis, TimeUnit.MILLISECONDS)
        } catch (_: RejectedExecutionException) {
            // It was stopped.
        }
    }

    fun broadcast(type: String, vararg fields: Pair<String, Any?>) = clients.toList().forEach { it.send(type, *fields) }
    fun broadcast(binary: ByteArray) = clients.toList().forEach { it.send(2, binary) }

    private fun listen(listener: ServerSocket) {
        while (true) {
            val socket = try { listener.accept() } catch (_: IOException) { return }
            thread(isDaemon = true, name = "macdeck.sample.read") {
                try {
                    socket.tcpNoDelay = true
                    serve(socket)
                } catch (_: IOException) {
                    // The app hung up.
                } finally {
                    quietly { socket.close() }
                }
            }
        }
    }

    /** One request for each connection, or a WebSocket. */
    private fun serve(socket: Socket) {
        val input = DataInputStream(BufferedInputStream(socket.getInputStream(), 1 shl 16))
        val start = line(input).split(' ')
        val url = start.getOrNull(1)?.let { "http://127.0.0.1$it".toHttpUrlOrNull() } ?: return
        val headers = generateSequence { line(input).ifEmpty { null } }
            .associate { it.substringBefore(':').lowercase() to it.substringAfter(':').trim() }
        val isAllowed = headers["authorization"] == "Bearer $token"
        val output = socket.getOutputStream()

        val key = headers["sec-websocket-key"]
        if (url.encodedPath == "/ws" && key != null && isAllowed) {
            val accept = MessageDigest.getInstance("SHA-1").digest((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").toByteArray())
            output.write(
                ("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n" +
                    "Sec-WebSocket-Accept: ${Base64.getEncoder().encodeToString(accept)}\r\n\r\n").toByteArray()
            )
            Client(socket, output).listen(input)
            return
        }

        val length = headers["content-length"]?.toIntOrNull() ?: 0
        if (length !in 0..MOST) return
        val request = Request(start[0], url, ByteArray(length).also(input::readFully))
        val response = if (isAllowed || request.path == "/api/health") ask(request) else Response.json("error" to "Unauthorized", status = 401)
        output.write("HTTP/1.1 ${response.status} Answer\r\nContent-Type: ${response.type}\r\nContent-Length: ${response.body.size}\r\nConnection: close\r\n\r\n".toByteArray())
        output.write(response.body)
        output.flush()
    }

    private fun ask(request: Request): Response = try {
        worker.submit<Response> { handler.answer(request) }.get()
    } catch (_: Exception) {
        Response.json("error" to "The sample Mac couldn't do that.", status = 500)
    }

    private fun line(input: DataInputStream): String {
        val text = StringBuilder()
        while (true) {
            val byte = input.readUnsignedByte()
            if (byte == '\n'.code) return text.toString().trimEnd('\r')
            if (text.length > 16_384) throw IOException("That isn't a request")
            text.append(byte.toChar())
        }
    }

    inner class Client internal constructor(private val socket: Socket, private val output: OutputStream) {
        fun send(type: String, vararg fields: Pair<String, Any?>) = send(1, JSONObject(mapOf("t" to type, *fields)).toString().toByteArray())

        internal fun send(kind: Int, payload: ByteArray) = quietly {
            val size = payload.size
            val lengths = when {
                size < 126 -> byteArrayOf(size.toByte())
                size < 1 shl 16 -> byteArrayOf(126, (size shr 8).toByte(), size.toByte())
                else -> byteArrayOf(127, 0, 0, 0, 0, (size shr 24).toByte(), (size shr 16).toByte(), (size shr 8).toByte(), size.toByte())
            }
            // The reading thread answers pings itself, and two messages must not mix.
            synchronized(output) { output.write(byteArrayOf((0x80 or kind).toByte()) + lengths + payload) }
        }

        internal fun close() = quietly { socket.close() }

        /** The app masks what it sends and never splits a message. */
        internal fun listen(input: DataInputStream) {
            post {
                clients += this
                handler.opened(this)
            }
            try {
                while (true) {
                    val kind = input.readUnsignedByte() and 0x0F
                    val second = input.readUnsignedByte()
                    val length = when (val short = second and 0x7F) {
                        126 -> input.readUnsignedShort().toLong()
                        127 -> input.readLong()
                        else -> short.toLong()
                    }
                    if (length !in 0..MOST) return
                    val mask = ByteArray(if (second and 0x80 != 0) 4 else 0).also(input::readFully)
                    val payload = ByteArray(length.toInt()).also(input::readFully)
                    if (mask.isNotEmpty()) for (index in payload.indices) payload[index] = (payload[index].toInt() xor mask[index % 4].toInt()).toByte()
                    when (kind) {
                        1 -> {
                            val message = try { JSONObject(String(payload)) } catch (_: JSONException) { continue }
                            post { handler.received(message, this) }
                        }
                        8 -> return
                        9 -> send(10, payload)
                    }
                }
            } finally {
                post {
                    clients -= this
                    if (clients.isEmpty()) handler.closed()
                }
            }
        }
    }

    companion object {
        private const val MOST = 110_000_000

        private inline fun quietly(work: () -> Unit) {
            try {
                work()
            } catch (_: IOException) {
                // It was already closed.
            }
        }
    }
}
