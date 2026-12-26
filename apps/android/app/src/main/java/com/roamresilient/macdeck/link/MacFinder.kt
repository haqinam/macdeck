package com.roamresilient.macdeck.link

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.runInterruptible
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject
import java.util.concurrent.TimeUnit

/** Finds which of a Mac's addresses answers, and pairs with it. */
object MacFinder {
    class Health(val hostname: String, val port: Int, val tailscaleIP: String?, val tailscaleDNS: String?, val tailscaleUrl: String?)

    class PairingException(message: String) : Exception(message)

    const val NOT_MACDECK = "That code isn't from MacDeck. Click MacDeck in your Mac's menu bar to see the right one."

    private val client = OkHttpClient.Builder()
        .connectTimeout(5, TimeUnit.SECONDS)
        .callTimeout(8, TimeUnit.SECONDS)
        .build()

    /** Reads what the Mac's code or the person typed: a link with a PIN, or a bare name or address. */
    fun parse(text: String): Pair<String, String?>? {
        val trimmed = text.trim()
        if (trimmed.isEmpty()) return null
        val hasScheme = "://" in trimmed
        val url = (if (hasScheme) trimmed else "http://$trimmed").toHttpUrlOrNull() ?: return null
        val named = trimmed.substringBefore('/').contains(Regex(":\\d+$"))
        val port = if (!hasScheme && !named) 9455 else url.port
        val host = if (':' in url.host) "[${url.host}]" else url.host
        val isDefault = port == if (url.isHttps) 443 else 80
        return "${url.scheme}://$host${if (isDefault) "" else ":$port"}" to url.queryParameter("pin")
    }

    /** Asks every address at once and returns the first that answers. */
    suspend fun firstToAnswer(addresses: List<String>): Pair<String, Health>? = coroutineScope {
        val answers = Channel<Pair<String, Health>?>(addresses.size.coerceAtLeast(1))
        val asking = addresses.map { address -> launch { answers.send(health(address)?.let { address to it }) } }
        var winner: Pair<String, Health>? = null
        for (attempt in addresses) {
            winner = answers.receive()
            if (winner != null) break
        }
        asking.forEach { it.cancel() }
        winner
    }

    private suspend fun health(address: String): Health? = try {
        val (status, body) = call(Request.Builder().url("$address/api/health").build())
        val json = JSONObject(String(body))
        if (status == 200 && json.optString("app") == "MacDeck") {
            Health(
                hostname = json.optString("hostname", "Mac"),
                port = json.optInt("port", 9455),
                tailscaleIP = json.text("tailscaleIP"),
                tailscaleDNS = json.text("tailscaleDNS"),
                tailscaleUrl = json.text("tailscaleUrl"),
            )
        } else {
            null
        }
    } catch (error: java.io.IOException) {
        null
    } catch (error: org.json.JSONException) {
        null
    }

    private fun JSONObject.text(key: String) = if (isNull(key)) null else optString(key).ifEmpty { null }

    suspend fun pair(address: String, pin: String, deviceName: String): SavedMac {
        val unreachable = "Your Mac didn't answer. Check that MacDeck is running on it, and that Tailscale is on here and on the Mac."
        val (_, health) = firstToAnswer(listOf(address)) ?: throw PairingException(unreachable)
        val body = JSONObject().put("pin", pin).put("deviceName", deviceName).toString()
            .toRequestBody("application/json".toMediaType())
        val (status, answer) = try {
            call(Request.Builder().url("$address/api/pair").post(body).build())
        } catch (error: java.io.IOException) {
            throw PairingException(unreachable)
        }
        when (status) {
            200 -> Unit
            429 -> throw PairingException("Too many tries. Wait five minutes, then scan the code again.")
            else -> throw PairingException("That code didn't match. Codes work once, so use the one your Mac shows now.")
        }
        return SavedMac(health.hostname, JSONObject(String(answer)).getString("token"), addresses(health, address))
    }

    /**
     * Tailscale's own address first: it skips name lookup and the extra HTTPS proxy, and Tailscale
     * already encrypts it. A local address is kept only if the person paired with one, because
     * outside Tailscale nothing encrypts the connection.
     */
    fun addresses(health: Health, pairedAt: String): List<String> = listOfNotNull(
        health.tailscaleIP?.let { "http://$it:${health.port}" },
        health.tailscaleDNS?.let { "http://$it:${health.port}" },
        health.tailscaleUrl?.trimEnd('/'),
        pairedAt,
    ).distinct()

    suspend fun isTokenRejected(mac: SavedMac, address: String): Boolean = try {
        call(authorized("$address/api/state", mac)).first == 401
    } catch (error: java.io.IOException) {
        false
    }

    /** An app's icon, found by its `bundle` or its `path`. */
    suspend fun icon(name: String, value: String, mac: SavedMac, address: String): ByteArray? = try {
        val url = "$address/api/icon".toHttpUrlOrNull()!!.newBuilder().addQueryParameter(name, value).build()
        call(authorized(url.toString(), mac)).takeIf { it.first == 200 }?.second
    } catch (error: java.io.IOException) {
        null
    }

    private fun authorized(url: String, mac: SavedMac) =
        Request.Builder().url(url).header("Authorization", "Bearer ${mac.token}").build()

    private suspend fun call(request: Request): Pair<Int, ByteArray> = runInterruptible(Dispatchers.IO) {
        client.newCall(request).execute().use { it.code to it.body.bytes() }
    }
}
