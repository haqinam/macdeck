package com.roamresilient.macdeck.link

import androidx.compose.ui.graphics.Color
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import java.util.Base64

/** A message for the Mac, or null if a field is a number JSON can't carry. */
fun messageText(type: String, vararg fields: Pair<String, Any>): String? = try {
    val json = JSONObject().put("t", type)
    for ((name, value) in fields) json.put(name, if (value is Collection<*>) JSONArray(value) else value)
    json.toString()
} catch (error: JSONException) {
    null
}

/** A JSON message from the Mac. */
sealed interface IncomingMessage {
    data class State(val state: MacState) : IncomingMessage
    data class Pong(val sentAt: Double) : IncomingMessage
    data class Pointer(val at: Vec, val number: Int) : IncomingMessage
    class PointerImage(val png: ByteArray, val width: Float, val height: Float, val hotX: Float, val hotY: Float) : IncomingMessage
    data class Glow(val colors: List<Color>) : IncomingMessage
    data class Route(val route: MacSession.Route) : IncomingMessage
    data class TextFocus(val isText: Boolean) : IncomingMessage
    data class Clipboard(val text: String) : IncomingMessage
    data class Notice(val text: String) : IncomingMessage
    data class Assistant(val status: AssistantStatus) : IncomingMessage
    data class Dialogs(val dialogs: List<MacDialog>) : IncomingMessage
    /** The Mac is about to restart, shut down or log out. Someone can still cancel that. */
    data object Leaving : IncomingMessage

    companion object {
        /** Null for anything unknown or broken, which is ignored. */
        fun read(text: String): IncomingMessage? = try {
            read(JSONObject(text))
        } catch (error: JSONException) {
            null
        } catch (error: IllegalArgumentException) {
            null
        }

        private fun read(json: JSONObject): IncomingMessage? {
            fun float(key: String) = json.optDouble(key, 0.0).toFloat()
            return when (json.optString("t")) {
                "state" -> State(MacState.read(json.getJSONObject("data")))
                "assistant" -> Assistant(AssistantStatus.read(json.getJSONObject("data")))
                "dialogs" -> Dialogs(MacDialog.readAll(json.getJSONArray("data")))
                "pong" -> Pong(json.getDouble("ts"))
                "cursor" -> Pointer(Vec(json.getDouble("x"), json.getDouble("y")), json.optInt("n"))
                "cursor.image" -> PointerImage(Base64.getDecoder().decode(json.getString("png")), float("w"), float("h"), float("hx"), float("hy"))
                    .takeIf { it.width > 0 && it.height > 0 }
                "glow" -> json.getJSONArray("c").takeIf { it.length() == 8 }
                    ?.let { colors -> Glow(List(8) { Color(colors.getInt(it) or (0xFF shl 24)) }) }
                "route" -> Route(MacSession.Route(json.optBoolean("direct"), json.text("relay")))
                "focus" -> TextFocus(json.optBoolean("text"))
                "leaving" -> Leaving
                "clipboard" -> Clipboard(json.text("text"))
                "toast", "error" -> json.text("message").ifEmpty { null }?.let(::Notice)
                else -> null
            }
        }
    }
}

/** Android reads a JSON null as the word "null". */
internal fun JSONObject.text(key: String, fallback: String = ""): String = if (isNull(key)) fallback else optString(key, fallback)

internal fun <T> JSONArray?.objects(read: (JSONObject) -> T): List<T> =
    if (this == null) emptyList() else (0 until length()).mapNotNull { optJSONObject(it) }.map(read)
