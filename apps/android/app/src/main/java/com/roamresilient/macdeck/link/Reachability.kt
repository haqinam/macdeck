package com.roamresilient.macdeck.link

import org.json.JSONObject

/** What could cut the Mac off while nobody is there. The Mac checks and words it. */
data class Reachability(val items: List<Item>) {
    enum class Level { GOOD, NOTE, WARNING }

    data class Item(val level: Level, val title: String, val detail: String)

    sealed interface Answer {
        data class Report(val reachability: Reachability) : Answer
        data object Unreachable : Answer
        data object OlderMac : Answer
    }

    companion object {
        fun read(json: JSONObject) = Reachability(
            json.getJSONArray("items").objects {
                // A level from a newer Mac counts as a note.
                val level = when (it.text("level")) {
                    "good" -> Level.GOOD
                    "warning" -> Level.WARNING
                    else -> Level.NOTE
                }
                Item(level, it.text("title"), it.text("detail"))
            }
        )
    }
}
