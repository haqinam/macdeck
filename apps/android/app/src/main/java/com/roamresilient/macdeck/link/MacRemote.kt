package com.roamresilient.macdeck.link

import kotlinx.coroutines.suspendCancellableCoroutine
import okhttp3.Call
import okhttp3.Callback
import okhttp3.ConnectionPool
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import okio.BufferedSink
import okio.buffer
import okio.sink
import okio.source
import org.json.JSONException
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.net.Proxy
import java.text.Normalizer
import java.util.Locale
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/** The Mac's files, commands and saved lists. They go over HTTP, so a big file never holds up the picture. */
class MacRemote(private val address: String, private val token: String) {
    /** [modifiedAt] is ISO 8601 in UTC, so it sorts as text. */
    data class Entry(val name: String, val path: String, val isDirectory: Boolean, val size: Long, val modifiedAt: String)

    /** [problem] is why the Mac couldn't open it. Macs with an older MacDeck only say that it's empty. */
    class Folder(val path: String, val entries: List<Entry>, val problem: String?)

    data class Output(val exitCode: Int, val stdout: String, val stderr: String)

    /** Its message is for the person. */
    class Failure(message: String, val isUnreachable: Boolean = false) : Exception(message)

    // MARK: - Files

    /** No path means the home folder. */
    suspend fun folder(path: String?): Folder {
        val json = ask(request("api/files", "path" to path))
        return read {
            val entries = json.getJSONArray("entries")
            Folder(
                json.getString("path"),
                List(entries.length()) { index ->
                    val entry = entries.getJSONObject(index)
                    Entry(entry.getString("name"), entry.getString("path"), entry.getBoolean("isDirectory"), entry.optLong("size"), entry.optString("modifiedAt"))
                },
                json.text("problem").ifEmpty { null },
            )
        }
    }

    /** Copies a file to [copy]. [onProgress] gets 0 to 1, on another thread. */
    suspend fun download(entry: Entry, copy: File, onProgress: (Float) -> Unit) = call(request("api/files/download", "path" to entry.path)) { response ->
        val length = response.body.contentLength()
        response.body.source().use { source ->
            copy.sink().buffer().use { sink ->
                var done = 0L
                while (true) {
                    val count = source.read(sink.buffer, PIECE)
                    if (count < 0) break
                    sink.emitCompleteSegments()
                    done += count
                    if (length > 0) onProgress(done.toFloat() / length)
                }
            }
        }
    }

    /** Sends a file into a folder on the Mac without replacing one that is there, and returns its path. */
    suspend fun upload(file: File, name: String, folder: String, onProgress: (Float) -> Unit): String {
        if (file.length() > LARGEST_UPLOAD) throw Failure(TOO_LARGE)
        // The Mac doesn't list hidden files, so it can't be known whether this would replace one.
        if (name.startsWith(".")) throw Failure("Files whose names start with a dot can't be sent.")
        // Ask again, because the Mac replaces a file that has the same name.
        val target = this.folder(folder)
        // A folder that can't be read looks empty, and then nothing would keep a file from being replaced.
        if (target.problem != null) throw Failure(target.problem)
        val taken = target.entries.map { it.name }
        val request = request("api/files/upload", "dir" to folder, "name" to freeName(name, taken))
            .newBuilder().post(Outgoing(file, onProgress)).build()
        val json = ask(request)
        return read { json.getString("path") }
    }

    suspend fun showInFinder(path: String) {
        ask(request("api/files/reveal").posting(JSONObject().put("path", path)))
    }

    private class Outgoing(private val file: File, private val onProgress: (Float) -> Unit) : RequestBody() {
        override fun contentType(): MediaType? = null
        /** The Mac needs to know it up front. */
        override fun contentLength() = file.length()

        override fun writeTo(sink: BufferedSink) {
            val length = contentLength()
            var done = 0L
            file.source().use { source ->
                while (true) {
                    val count = source.read(sink.buffer, PIECE)
                    if (count < 0) break
                    sink.flush()
                    done += count
                    if (length > 0) onProgress(done.toFloat() / length)
                }
            }
        }
    }

    // MARK: - Commands

    /** Runs in the home folder. The Mac stops it after 20 seconds. */
    suspend fun run(command: String): Output {
        val json = ask(request("api/terminal/exec").posting(JSONObject().put("command", command)))
        return read { Output(json.getInt("exitCode"), json.text("stdout"), json.text("stderr")) }
    }

    // MARK: - Saved lists

    /** Null if the Mac has none yet. */
    suspend fun savedLists(): SavedLists.Content? {
        val lists = ask(request("api/lists")).optJSONObject("lists") ?: return null
        return read { SavedLists.Content.read(lists) }
    }

    suspend fun save(lists: SavedLists.Content) {
        ask(request("api/lists").posting(lists.json()))
    }

    // MARK: - Requests

    private fun request(path: String, vararg query: Pair<String, String?>): Request {
        val url = address.toHttpUrlOrNull()?.newBuilder()?.addPathSegments(path) ?: throw Failure(UNREACHABLE, isUnreachable = true)
        for ((name, value) in query) if (value != null) url.addQueryParameter(name, value)
        return Request.Builder().url(url.build()).header("Authorization", "Bearer $token").build()
    }

    private fun Request.posting(json: JSONObject) =
        newBuilder().post(json.toString().toRequestBody("application/json".toMediaType())).build()

    private suspend fun ask(request: Request): JSONObject {
        val text = call(request) { it.body.string() }
        return read { JSONObject(text) }
    }

    private inline fun <T> read(parse: () -> T): T = try {
        parse()
    } catch (error: JSONException) {
        throw Failure(UNSUPPORTED)
    }

    /** [take] runs on another thread, and only for a good answer. Throws [Failure]. */
    private suspend fun <T> call(request: Request, take: (Response) -> T): T {
        val call = client.newCall(request)
        return suspendCancellableCoroutine { waiting ->
            waiting.invokeOnCancellation { call.cancel() }
            call.enqueue(object : Callback {
                override fun onFailure(call: Call, e: IOException) = waiting.resumeWithException(Failure(UNREACHABLE, isUnreachable = true))

                override fun onResponse(call: Call, response: Response) {
                    val result = try {
                        Result.success(response.use { if (it.code == 200) take(it) else throw failure(it.code, it.body.string()) })
                    } catch (error: IOException) {
                        Result.failure(Failure(UNREACHABLE, isUnreachable = true))
                    } catch (error: Failure) {
                        Result.failure(error)
                    }
                    result.fold({ waiting.resume(it) }, { waiting.resumeWithException(it) })
                }
            })
        }
    }

    companion object {
        const val UNREACHABLE = "Your Mac didn't answer. If it's asking for permission on its screen, answer that and try again."
        const val PAUSED = "MacDeck is paused on your Mac."
        const val TOO_LARGE = "Files sent to your Mac can be up to 100 MB."
        const val UNSUPPORTED = "Your Mac needs a newer MacDeck for this."

        /** What the Mac accepts in one upload. */
        const val LARGEST_UPLOAD = 100_000_000L
        private const val PIECE = 64L * 1024

        private val client = OkHttpClient.Builder()
            .connectTimeout(8, TimeUnit.SECONDS)
            // A command may take 20 seconds, and the first look into a folder waits for macOS to ask about it.
            .readTimeout(60, TimeUnit.SECONDS)
            .writeTimeout(60, TimeUnit.SECONDS)
            // A command must never be sent twice.
            .retryOnConnectionFailure(false)
            // So each request opens its own connection. A kept one may be closed on the other end by then, and that fails without a retry.
            .connectionPool(ConnectionPool(0, 1, TimeUnit.SECONDS))
            .proxy(Proxy.NO_PROXY)
            .build()

        internal fun failure(status: Int, body: String): Failure = when (status) {
            413 -> Failure(TOO_LARGE)
            423 -> Failure(PAUSED)
            else -> {
                val reason = try {
                    JSONObject(body).text("error")
                } catch (error: JSONException) {
                    ""
                }
                when (reason) {
                    "" -> Failure(UNREACHABLE, isUnreachable = true)
                    "Not found" -> Failure(UNSUPPORTED)
                    else -> Failure(reason)
                }
            }
        }

        /** The Mac's disk ignores case, so "Photo.jpg" would replace "photo.jpg". */
        fun freeName(name: String, taken: List<String>): String {
            fun plain(name: String) = Normalizer.normalize(name, Normalizer.Form.NFC).lowercase(Locale.ROOT)
            val used = taken.map(::plain).toSet()
            if (plain(name) !in used) return name
            val dot = name.lastIndexOf('.')
            val base = if (dot > 0) name.substring(0, dot) else name
            val ending = if (dot > 0) name.substring(dot) else ""
            return generateSequence(2) { it + 1 }.map { "$base $it$ending" }.first { plain(it) !in used }
        }

        /** A path the way Terminal writes one that is dropped on it. Null if typing it would press a key. */
        fun typedPath(path: String): String? {
            if (path.any { it.isISOControl() || it == '\u2028' || it == '\u2029' }) return null
            return buildString {
                for (character in path) {
                    if (character < '\u0080' && !character.isLetterOrDigit() && character !in "/._-+,:@%") append('\\')
                    append(character)
                }
            }
        }
    }
}
