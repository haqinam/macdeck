package com.roamresilient.macdeck.link

/** The kind of video to ask the Mac for. It starts at the best, and gives way when this device can't play that. */
data class StreamWish(val codec: String, val mostFrames: Int = 120, val scale: Int = 2, private val first: String = codec) {
    /** What it began as. */
    val best get() = StreamWish(first)

    fun frameRate(wanted: Int) = minOf(wanted, mostFrames)

    /** The next one down, or null when there is nothing easier. Smoothness goes before sharpness. */
    fun easier(wanted: Int): StreamWish? = when {
        frameRate(wanted) > 60 -> copy(mostFrames = 60)
        scale > 1 -> copy(scale = 1)
        codec == HEVC -> copy(codec = H264)
        else -> null
    }

    companion object {
        const val HEVC = "hevc"
        const val H264 = "h264"
    }
}

/** Stays short: this only runs while someone is looking at the screen, waiting for the Mac to wake. */
fun retryDelay(failures: Int): Double = minOf(2.0, 0.25 * (1 shl (failures - 1).coerceIn(0, 10)))

/** What the Mac calls this device: "samsung" and "SM-F966U" become "Samsung SM-F966U". */
fun deviceName(maker: String, model: String): String {
    fun String.capitalized() = replaceFirstChar { it.uppercase() }
    val make = maker.trim()
    val name = model.trim()
    return when {
        name.isEmpty() -> make.ifEmpty { "Android" }.capitalized()
        name.startsWith(make, ignoreCase = true) -> name.capitalized()
        else -> "${make.capitalized()} $name"
    }
}

/** Typed text split into what can be sent as text and what has to be a real key press to work everywhere. */
sealed interface Stroke {
    data class Key(val code: String) : Stroke
    data class Text(val text: String) : Stroke

    companion object {
        private val pieces = Regex("\r\n|[\n\r\t\u2028\u2029]|[^\n\r\t\u2028\u2029]+")

        fun read(text: String): List<Stroke> = pieces.findAll(text).map {
            when (it.value) {
                "\t" -> Key("Tab")
                "\n", "\r", "\r\n", "\u2028", "\u2029" -> Key("Enter")
                else -> Text(it.value)
            }
        }.toList()
    }
}
