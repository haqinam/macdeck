package com.roamresilient.macdeck.link

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/**
 * Quick replies and saved commands. The Mac keeps them for every paired device, and this device keeps a copy
 * through [read] and [write]. Everything is called on the main thread.
 */
class SavedLists(read: () -> String?, private val write: (String) -> Unit) {
    data class Command(val name: String, val command: String)

    data class Content(val replies: List<String>, val commands: List<Command>) {
        /** Everything in this one, then what only the other has. */
        fun adding(other: Content) = Content(
            (replies + other.replies).distinct(),
            (commands + other.commands).distinctBy { it.command },
        )

        /** Keeps an edited command in its place, and never lists the same command twice. */
        fun saving(command: Command, replacing: Command?): Content {
            val place = commands.indexOfFirst { it.command == replacing?.command }.takeIf { it >= 0 }
                ?: commands.indexOfFirst { it.command == command.command }.takeIf { it >= 0 }
            val changed = if (place == null) commands + command else commands.toMutableList().also { it[place] = command }
            return copy(commands = changed.distinctBy { it.command })
        }

        fun json(): JSONObject = JSONObject()
            .put("replies", JSONArray(replies))
            .put("commands", JSONArray(commands.map { JSONObject().put("name", it.name).put("command", it.command) }))

        companion object {
            /** Throws [JSONException]. */
            fun read(json: JSONObject): Content {
                val replies = json.getJSONArray("replies")
                val commands = json.getJSONArray("commands")
                return Content(
                    List(replies.length()) { replies.getString(it) }.distinct(),
                    List(commands.length()) { commands.getJSONObject(it) }
                        .map { Command(it.getString("name"), it.getString("command")) }.distinctBy { it.command },
                )
            }

            val starting = Content(
                listOf("continue", "yes", "no", "run the tests and fix what fails"),
                listOf(
                    Command("Coding agents", "ps -axo pid,etime,%cpu,comm | awk 'NR==1 || /[ \\/](claude|codex|gemini|opencode)$/'"),
                    Command("Busiest processes", "ps -Acro pid,%cpu,%mem,comm | head -12"),
                    Command("Free disk space", "df -h /"),
                    Command("Uptime and load", "uptime"),
                ),
            )
        }
    }

    var content by mutableStateOf(Content.starting)
        private set
    /** Changed here, and not on the Mac yet. */
    var isUnsent = false
        private set
    /** Whether these lists have ever matched the Mac's. Until then neither side may erase the other. */
    private var hasMet = false
    private var isSyncing = false

    init {
        try {
            read()?.let(::JSONObject)?.let {
                content = Content.read(it.getJSONObject("content"))
                isUnsent = it.getBoolean("isUnsent")
                hasMet = it.getBoolean("hasMet")
            }
        } catch (error: JSONException) {
            // The Mac has them too.
        }
    }

    fun change(edit: (Content) -> Content) {
        val next = edit(content)
        if (next == content) return
        content = next
        isUnsent = true
        keep()
    }

    /** For when another Mac is paired: this device's lists join that Mac's. */
    fun meetNewMac() {
        hasMet = false
        keep()
    }

    /** Trades changes with the Mac. One with an older MacDeck can't keep lists, so they stay here until it's updated. */
    suspend fun sync(remote: MacRemote) {
        if (isSyncing) return
        isSyncing = true
        try {
            if (!isUnsent || !hasMet) receive(remote.savedLists())
            // Something may change again while it is being sent.
            while (isUnsent) {
                val sent = content
                remote.save(sent)
                hasMet = true
                if (content == sent) isUnsent = false
                keep()
            }
        } catch (error: MacRemote.Failure) {
            // The next connection tries again.
        } finally {
            isSyncing = false
        }
    }

    fun receive(theirs: Content?) {
        if (theirs != null) {
            when {
                !isUnsent -> content = theirs
                !hasMet -> content = theirs.adding(content)
                // Changed here while asking. This change is newer, and goes out next.
                else -> return
            }
        }
        hasMet = theirs != null
        keep()
    }

    private fun keep() =
        write(JSONObject().put("content", content.json()).put("isUnsent", isUnsent).put("hasMet", hasMet).toString())

    companion object {
        private val typographic = mapOf("“" to "\"", "”" to "\"", "‘" to "'", "’" to "'", "—" to "--", "–" to "-", "…" to "...")

        /** Some keyboards type typographic quotes and dashes, which a shell doesn't understand. */
        fun plain(command: String): String =
            typographic.entries.fold(command) { text, (curly, straight) -> text.replace(curly, straight) }.trim()
    }
}
