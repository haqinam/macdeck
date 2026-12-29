package com.roamresilient.macdeck.sample

import com.roamresilient.macdeck.sample.SampleServer.Response
import java.io.File
import java.io.IOException
import java.text.DateFormat
import java.time.Instant
import java.time.temporal.ChronoUnit
import java.util.Date

/** The sample's home folder: a real folder in this app's own temporary files. */
internal class SampleDisk(folder: File, pictures: Map<String, () -> ByteArray>) {
    data class Result(val code: Int, val output: String)

    private val root = folder.canonicalFile

    init {
        root.deleteRecursively()
        val contents = sortedMapOf<String, () -> ByteArray>(
            "Desktop/Ideas.txt" to text("Fold the phone, keep the Mac.\n"),
            "Documents/Packing list.txt" to text("Charger\nHeadphones\nPassport\n"),
            "Documents/Invoice 042.txt" to text("Invoice 042\nPaid in full.\n"),
            "Documents/Budget.csv" to text("Item,Cost\nCabin,320\nTrain,86\nFood,140\n"),
            "Documents/Book club.md" to text("# Book club\n\nNext: something short.\n"),
            "Documents/Letter to Maya.txt" to text("Dear Maya,\n\nThe photos are lovely. See you soon.\n"),
            "Documents/Recipe.md" to text("# Tomato soup\n\n- Tomatoes\n- Basil\n- Patience\n"),
            "Documents/Slides outline.md" to text("# Slides\n\n1. Why\n2. How\n3. What next\n"),
            "Downloads/Read me.txt" to text("Files you send to the sample Mac stay on this device.\n"),
        )
        pictures.forEach { (name, picture) -> contents["Pictures/$name"] = picture }
        // Fixed ages, so the newest files don't all say "just now".
        contents.entries.forEachIndexed { index, (path, bytes) ->
            try {
                val file = File(root, path)
                file.parentFile?.mkdirs()
                file.writeBytes(bytes())
                file.setLastModified(System.currentTimeMillis() - (3 + index * 19) * 3_600_000L)
            } catch (_: IOException) {
                // With no room left, the sample has fewer files.
            }
        }
        // Last, because adding a file makes its folder new again.
        root.listFiles { file -> file.isDirectory }?.sorted()?.forEachIndexed { index, folder ->
            folder.setLastModified(System.currentTimeMillis() - (5 + index * 28) * 3_600_000L)
        }
    }

    private fun text(text: String): () -> ByteArray = { text.toByteArray() }

    /** Null for anything outside the sample's home folder. */
    private fun place(path: String?): File? {
        if (path.isNullOrEmpty() || path == HOME) return root
        if (!path.startsWith("$HOME/")) return null
        return File(root, path.removePrefix("$HOME/")).canonicalFile.takeIf { it == root || it.path.startsWith(root.path + File.separator) }
    }

    fun list(path: String?): Response {
        val files = place(path)?.listFiles() ?: return Response.json("error" to "That folder isn't on the sample Mac.", status = 404)
        val shown = if (path.isNullOrEmpty()) HOME else path
        return Response.json(
            "path" to shown,
            "home" to HOME,
            "entries" to files.sortedBy { it.name }.map {
                mapOf(
                    "name" to it.name, "path" to "$shown/${it.name}", "isDirectory" to it.isDirectory, "size" to it.length(),
                    "modifiedAt" to Instant.ofEpochMilli(it.lastModified()).truncatedTo(ChronoUnit.SECONDS).toString(),
                )
            },
        )
    }

    fun read(path: String?): Response {
        val bytes = try { place(path)?.takeIf { it.isFile }?.readBytes() } catch (_: IOException) { null }
        return if (bytes != null) Response(200, "application/octet-stream", bytes) else Response.json("error" to "That file isn't on the sample Mac.", status = 404)
    }

    fun write(bytes: ByteArray, name: String?, folder: String?): Response {
        val path = "${if (folder.isNullOrEmpty()) "$HOME/Downloads" else folder}/$name"
        val isSaved = try {
            val file = if (name.isNullOrEmpty() || '/' in name) null else place(path)
            file?.writeBytes(bytes) != null
        } catch (_: IOException) {
            false
        }
        return if (isSaved) Response.json("ok" to true, "path" to path) else Response.json("error" to "The sample Mac couldn't save that.", status = 400)
    }

    /** Knows a few harmless commands, and only acts them out. */
    fun run(command: String): Result {
        val words = command.trim().split(Regex("\\s+"))
        return when (words[0]) {
            "" -> Result(0, "")
            "ls" -> Result(0, "Desktop\nDocuments\nDownloads\nPictures")
            "pwd" -> Result(0, HOME)
            "whoami" -> Result(0, "sample")
            "date" -> Result(0, DateFormat.getDateTimeInstance(DateFormat.FULL, DateFormat.MEDIUM).format(Date()))
            "echo" -> Result(0, words.drop(1).joinToString(" "))
            "uptime" -> Result(0, "up 12 days, 3:07, 1 user, load averages: 1.42 1.38 1.31")
            "df" -> Result(0, "Filesystem     Size   Used  Avail Capacity  Mounted on\n/dev/disk3s1  994Gi  412Gi  561Gi    43%    /")
            "ps" -> Result(
                0,
                if ("awk" in command) "  PID     ELAPSED  %CPU COMM\n 4127       18:42  12.4 claude"
                else "  PID  %CPU %MEM COMM\n  612  14.2  2.1 WindowServer\n 4127  12.4  1.8 claude\n  988   3.1  0.9 MacDeck",
            )
            else -> Result(127, "The sample Mac doesn't know ${words[0]}. Try ls, date or uptime. Your own Mac runs any command.")
        }
    }

    companion object {
        const val HOME = "/Users/sample"
    }
}
