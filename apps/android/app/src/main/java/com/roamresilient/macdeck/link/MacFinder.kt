package com.roamresilient.macdeck.link

import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull
import okhttp3.Call
import okhttp3.Callback
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import org.json.JSONException
import org.json.JSONObject
import java.io.IOException
import java.net.Proxy
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlin.time.Duration.Companion.seconds
import kotlin.time.TimeSource

/** Finds which of a Mac's addresses answers, and pairs with it. */
object MacFinder {
    class Health(val hostname: String, val port: Int, val tailscaleIP: String?, val tailscaleDNS: String?, val tailscaleUrl: String?)

    class PairingException(message: String) : Exception(message)

    const val UNREACHABLE = "Your Mac didn't answer. Check that MacDeck is running on it, and that Tailscale is on here and on the Mac."
    const val WRONG_CODE = "That code didn't match. Codes work once, so use the one your Mac shows now."
    const val TOO_MANY_TRIES = "Too many tries. Wait five minutes, then scan the code again."
    const val NOT_MACDECK = "That code isn't from MacDeck. Click MacDeck in your Mac's menu bar to see the right one."

    private class Answer(val status: Int, val body: ByteArray)

    private val client = OkHttpClient.Builder()
        .connectTimeout(5, TimeUnit.SECONDS)
        .callTimeout(10, TimeUnit.SECONDS)
        .proxy(Proxy.NO_PROXY)
        .build()

    /** For the one request that is meant to take long. */

    /** Reads what the Mac's code or the person typed: a link with a PIN, or a bare name or address. */
    fun parse(text: String): Pair<String, String?>? {
        var link = text.trim()
        val hasScheme = "://" in link
        if (!hasScheme) {
            // An IPv6 address is full of colons, so in a link it goes in brackets.
            if (!link.startsWith("[") && link.count { it == ':' } > 1) link = "[$link]"
            link = "http://$link"
        }
        val url = link.toHttpUrlOrNull() ?: return null
        val authority = link.substringAfter("://").takeWhile { it !in "/?#" }
        val namesPort = authority.substringAfterLast(']').contains(Regex(":\\d+$"))
        val port = if (namesPort) ":${url.port}" else if (hasScheme) "" else ":$PORT"
        return "${url.scheme}://${inLink(url.host)}$port" to url.queryParameter("pin")
    }

    private fun inLink(host: String) = if (':' in host) "[$host]" else host

    /** Asks every address at once and returns the first that answers. */
    suspend fun firstToAnswer(addresses: List<String>): Pair<String, Health>? = coroutineScope {
        val answers = Channel<Pair<String, Health>?>(addresses.size)
        val asking = addresses.map { address -> launch { answers.send(health(address)?.let { address to it }) } }
        var winner: Pair<String, Health>? = null
        for (attempt in addresses) {
            winner = answers.receive()
            if (winner != null) break
        }
        asking.forEach { it.cancel() }
        winner
    }

    private suspend fun health(address: String): Health? {
        // The client's own timeout doesn't end a name lookup that hangs.
        val answer = withTimeoutOrNull(6.seconds) { ask(address, "api/health") } ?: return null
        return try {
            val json = JSONObject(String(answer.body))
            if (json.optString("app") != "MacDeck") return null
            Health(
                hostname = json.text("hostname").ifEmpty { "Mac" },
                port = json.optInt("port", PORT),
                tailscaleIP = json.text("tailscaleIP").ifEmpty { null },
                tailscaleDNS = json.text("tailscaleDNS").ifEmpty { null },
                tailscaleUrl = json.text("tailscaleUrl").ifEmpty { null },
            )
        } catch (error: JSONException) {
            null
        }
    }

    /** Throws [PairingException]. */
    suspend fun pair(address: String, pin: String, deviceName: String): SavedMac {
        // Tailscale and Wi-Fi can take a moment to be ready, and the first tries fail while they aren't.
        val start = TimeSource.Monotonic.markNow()
        var found = firstToAnswer(listOf(address))
        while (found == null && start.elapsedNow() < 8.seconds) {
            delay(1.seconds)
            found = firstToAnswer(listOf(address))
        }
        val health = found?.second ?: throw PairingException(UNREACHABLE)

        val body = JSONObject().put("pin", pin).put("deviceName", deviceName).toString()
        val answer = ask(address, "api/pair") { post(body.toRequestBody("application/json".toMediaType())) }
        when (answer?.status) {
            200 -> Unit
            429 -> throw PairingException(TOO_MANY_TRIES)
            401 -> throw PairingException(WRONG_CODE)
            else -> throw PairingException(UNREACHABLE)
        }
        val token = try {
            JSONObject(String(answer.body)).getString("token")
        } catch (error: JSONException) {
            ""
        }
        // It goes in a header, which can't hold just anything.
        if (token.isEmpty() || token.any { it !in '!'..'~' }) throw PairingException(NOT_MACDECK)
        return SavedMac(health.hostname, token, addresses(health, address))
    }

    /**
     * Tailscale's own address first: it skips name lookup and the extra HTTPS proxy, and Tailscale
     * already encrypts it. A local address is kept only if the person paired with one, because
     * outside Tailscale nothing encrypts the connection.
     */
    fun addresses(health: Health, pairedAt: String): List<String> = listOfNotNull(
        health.tailscaleIP?.let { "http://${inLink(it)}:${health.port}" },
        health.tailscaleDNS?.let { "http://$it:${health.port}" },
        health.tailscaleUrl?.trimEnd('/'),
        pairedAt,
    ).distinct()

    /**
     * Refreshes the addresses of a paired Mac. After a restart it can answer before its Tailscale is up,
     * and forgetting the Tailscale addresses then would strand this device once it leaves the building.
     */
    fun addresses(health: Health, known: List<String>, winner: String): List<String> =
        if (health.tailscaleIP != null || known.isEmpty()) addresses(health, known.lastOrNull() ?: winner) else known

    suspend fun isTokenRejected(mac: SavedMac, address: String): Boolean =
        ask(address, "api/state") { signed(mac) }?.status == 401

    suspend fun reachability(mac: SavedMac, address: String): Reachability.Answer {
        val answer = ask(address, "api/reachability", patience = 25) { signed(mac) } ?: return Reachability.Answer.Unreachable
        return when (answer.status) {
            200 -> try {
                Reachability.Answer.Report(Reachability.read(JSONObject(String(answer.body))))
            } catch (error: JSONException) {
                Reachability.Answer.OlderMac
            }
            // An older MacDeck doesn't know the question, and says so only while it isn't paused.
            404, 423 -> Reachability.Answer.OlderMac
            else -> Reachability.Answer.Unreachable
        }
    }

    /** An app's icon, found by its `bundle` or its `path`. */
    suspend fun icon(name: String, value: String, mac: SavedMac, address: String): ByteArray? =
        ask(address, "api/icon", { addQueryParameter(name, value) }) { signed(mac) }?.takeIf { it.status == 200 }?.body

    /** Waits until the Mac has something else to say than [known], or for most of a minute. Returns the status and the answer. */
    suspend fun waitForDialogs(mac: SavedMac, address: String, known: List<String>): Pair<Int, String>? =
        ask(address, "api/dialogs", { addQueryParameter("known", known.joinToString(",")).addQueryParameter("wait", "50") }, patience = 65) { signed(mac) }
            ?.let { it.status to String(it.body) }

    /** Null if the Mac didn't answer. */
    suspend fun answerDialog(mac: SavedMac, address: String, id: String, allow: Boolean): Int? {
        val body = JSONObject().put("id", id).put("allow", allow).toString()
        return ask(address, "api/dialogs/answer") { signed(mac).post(body.toRequestBody("application/json".toMediaType())) }?.status
    }

    private fun Request.Builder.signed(mac: SavedMac) = header("Authorization", "Bearer ${mac.token}")

    /** Null if there was no complete answer within [patience] seconds. */
    private suspend fun ask(
        address: String,
        path: String,
        query: HttpUrl.Builder.() -> Unit = {},
        patience: Long = 10,
        request: Request.Builder.() -> Unit = {},
    ): Answer? {
        val url = address.toHttpUrlOrNull()?.newBuilder()?.addPathSegments(path)?.apply(query)?.build() ?: return null
        val client = if (patience == 10L) client else {
            client.newBuilder().callTimeout(patience, TimeUnit.SECONDS).readTimeout(patience, TimeUnit.SECONDS).build()
        }
        val call = client.newCall(Request.Builder().url(url).apply(request).build())
        return suspendCancellableCoroutine { waiting ->
            waiting.invokeOnCancellation { call.cancel() }
            call.enqueue(object : Callback {
                override fun onFailure(call: Call, e: IOException) = waiting.resume(null)

                override fun onResponse(call: Call, response: Response) {
                    val answer = try {
                        response.use { Answer(it.code, it.body.bytes()) }
                    } catch (error: IOException) {
                        null
                    }
                    waiting.resume(answer)
                }
            })
        }
    }

    private const val PORT = 9455
}
