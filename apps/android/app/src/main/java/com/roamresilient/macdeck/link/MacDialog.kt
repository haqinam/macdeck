package com.roamresilient.macdeck.link

import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/** A question macOS is asking on the Mac's screen. See `MacDialog` in `mac-agent/`. */
data class MacDialog(
    val id: String,
    val title: String,
    val detail: String,
    val buttons: List<Button>,
    /** False when only a person at the Mac's screen can, such as one that wants a password. */
    val canAnswer: Boolean,
    /** Whether it is a plain question that a yes or a no answers. */
    val isYesOrNo: Boolean,
) {
    data class Button(val id: Int, val title: String)

    companion object {
        fun read(json: JSONObject) = MacDialog(
            id = json.getString("id"),
            title = json.text("title"),
            detail = json.text("detail"),
            buttons = json.optJSONArray("buttons").objects { Button(it.getInt("id"), it.text("title")) },
            canAnswer = json.optBoolean("canAnswer"),
            isYesOrNo = json.optBoolean("canAnswer") && json.has("allow") && json.has("deny"),
        )

        fun readAll(array: JSONArray?): List<MacDialog> = array.objects(::read)
    }
}

/** What the Mac is asking, and which of it is worth a notification. */
class DialogNews(val dialogs: List<MacDialog>, val alerts: List<String>) {
    val toShow get() = dialogs.filter { it.id in alerts }

    companion object {
        /** Null if it isn't what a Mac would say. */
        fun read(text: String): DialogNews? = try {
            val json = JSONObject(text)
            val alerts = json.getJSONArray("alerts")
            DialogNews(MacDialog.readAll(json.getJSONArray("dialogs")), List(alerts.length(), alerts::getString))
        } catch (error: JSONException) {
            null
        }
    }
}

/** What became of an answer. [problem] is for the person, and null when all is well. */
enum class DialogOutcome(val problem: String?) {
    DONE(null),
    GONE("Your Mac isn't asking this anymore."),
    REFUSED("macOS didn't accept the answer. Open MacDeck to click the button yourself."),
    PAUSED("MacDeck is paused on your Mac, so your answer wasn't used."),
    NOT_PAIRED("This device isn't paired with your Mac anymore."),
    UNREACHABLE("Your answer didn't reach your Mac. Check that Tailscale is on, then open MacDeck to answer.");

    companion object {
        fun of(status: Int?) = when (status) {
            200 -> DONE
            410 -> GONE
            409 -> REFUSED
            423 -> PAUSED
            401 -> NOT_PAIRED
            else -> UNREACHABLE
        }
    }
}
