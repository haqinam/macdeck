package com.roamresilient.macdeck.deck

import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.roamresilient.macdeck.link.MacRemote
import com.roamresilient.macdeck.link.MacSession
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.IOException
import java.util.UUID

/**
 * Where the person is among the Mac's files, and what is on its way. It outlives the screen, because picking a photo
 * leaves the app, and may even lock it.
 */
class FileBrowser(context: Context, private val scope: CoroutineScope, private val session: MacSession) {
    /** No [path] means the home folder. */
    data class Place(val name: String, val path: String?)

    class Transfer(title: String) {
        var title by mutableStateOf(title)
        var progress by mutableFloatStateOf(0f)
        internal var job: Job? = null
        fun cancel() = job?.cancel()
    }

    /** A copy of one of the Mac's files, ready for another app. */
    class Copy(val file: File, val isShared: Boolean)

    private val context = context.applicationContext
    private val copies = File(this.context.cacheDir, COPIES)
    private var loading: Job? = null

    var places by mutableStateOf(listOf(HOME))
        private set
    val place get() = places.last()
    /** Null until it has loaded. */
    var folder by mutableStateOf<MacRemote.Folder?>(null)
        private set
    var problem by mutableStateOf<String?>(null)
        private set
    /** Something that went wrong, shown until it's dismissed. */
    var warning by mutableStateOf<String?>(null)
    var transfer by mutableStateOf<Transfer?>(null)
        private set
    /** Paths on the Mac of what just arrived there. */
    var sent by mutableStateOf(emptyList<String>())
    var ready by mutableStateOf<Copy?>(null)

    /** Called when the sheet opens. Starts at home, unless something is on its way. */
    fun open() {
        if (transfer != null || sent.isNotEmpty()) return
        scope.launch(Dispatchers.IO) { copies.deleteRecursively() }
        warning = null
        places = listOf(HOME)
        load(isNew = true)
    }

    fun enter(place: Place) {
        places = places + place
        load(isNew = true)
    }

    fun goBack() {
        if (places.size < 2) return
        places = places.dropLast(1)
        load(isNew = true)
    }

    fun reload() = load(isNew = false)

    private fun load(isNew: Boolean) {
        loading?.cancel()
        if (isNew) {
            folder = null
            sent = emptyList()
        }
        problem = null
        val path = place.path
        loading = scope.launch {
            try {
                folder = remote().folder(path)
            } catch (error: MacRemote.Failure) {
                // Keep showing what was there, rather than nothing.
                if (folder == null) problem = error.message else warning = error.message
            }
        }
    }

    private fun remote() = session.remote ?: throw MacRemote.Failure(MacRemote.UNREACHABLE, isUnreachable = true)

    fun fetch(entry: MacRemote.Entry, isShared: Boolean) = start("Opening ${entry.name}") { transfer ->
        val file = withContext(Dispatchers.IO) { File(File(copies, UUID.randomUUID().toString()).apply { mkdirs() }, entry.name) }
        remote().download(entry, file) { transfer.progress = it }
        ready = Copy(file, isShared)
    }

    /** Sends what was picked to the folder that is open. */
    fun send(uris: List<Uri>) {
        val target = folder?.path ?: return
        if (uris.isEmpty()) return
        start("Sending to your Mac") { transfer ->
            val arrived = mutableListOf<String>()
            try {
                for ((index, uri) in uris.withIndex()) {
                    val name = withContext(Dispatchers.IO) { nameOf(uri) }
                    transfer.title = if (uris.size == 1) "Sending $name" else "Sending ${index + 1} of ${uris.size}"
                    transfer.progress = 0f
                    val file = File(context.cacheDir, "to-mac-${UUID.randomUUID()}")
                    try {
                        withContext(Dispatchers.IO) { copy(uri, file) }
                        arrived += remote().upload(file, name, target) { transfer.progress = it }
                    } finally {
                        file.delete()
                    }
                }
            } finally {
                if (arrived.isNotEmpty()) {
                    sent = arrived
                    reload()
                }
            }
        }
    }

    fun showInFinder(entry: MacRemote.Entry, onDone: () -> Unit) {
        scope.launch {
            try {
                remote().showInFinder(entry.path)
                onDone()
            } catch (error: MacRemote.Failure) {
                warning = error.message
            }
        }
    }

    private fun start(title: String, work: suspend (Transfer) -> Unit) {
        if (transfer != null) return
        sent = emptyList()
        warning = null
        val new = Transfer(title)
        transfer = new
        new.job = scope.launch {
            try {
                work(new)
            } catch (error: MacRemote.Failure) {
                warning = error.message
            } catch (error: IOException) {
                warning = "That file couldn't be read."
            } finally {
                transfer = null
            }
        }
    }

    /** The Mac needs to know a file's size before it arrives, and only a copy is sure to have one. */
    private suspend fun copy(uri: Uri, file: File) = withContext(Dispatchers.IO) {
        val source = try {
            context.contentResolver.openInputStream(uri)
        } catch (error: SecurityException) {
            null
        } ?: throw IOException("Nothing to read")
        source.use { input ->
            file.outputStream().use { output ->
                val piece = ByteArray(1 shl 16)
                var total = 0L
                while (true) {
                    ensureActive()
                    val count = input.read(piece)
                    if (count < 0) break
                    total += count
                    if (total > MacRemote.LARGEST_UPLOAD) throw MacRemote.Failure(MacRemote.TOO_LARGE)
                    output.write(piece, 0, count)
                }
            }
        }
    }

    private fun nameOf(uri: Uri): String {
        val name = runCatching {
            context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { if (it.moveToFirst()) it.getString(0) else null }
        }.getOrNull()
        return (name ?: uri.lastPathSegment.orEmpty()).substringAfterLast('/').filterNot { it.isISOControl() }.ifBlank { "From my phone" }
    }

    companion object {
        /** Also in `res/xml/copies.xml`. */
        private const val COPIES = "from-mac"
        val HOME = Place("Home", null)
        val DRIVES = Place("Drives", "/Volumes")
    }
}
