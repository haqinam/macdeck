package com.roamresilient.macdeck.link

/** One binary message from the Mac: a 16-byte big-endian header, then the payload. */
class MediaPacket private constructor(
    val kind: Kind,
    val isKeyframe: Boolean,
    val width: Int,
    val height: Int,
    val sequence: Long,
    val bytes: ByteArray,
) {
    enum class Kind { JPEG, H264, AUDIO }

    val offset get() = HEADER
    val size get() = bytes.size - HEADER

    companion object {
        const val HEADER = 16

        fun read(bytes: ByteArray): MediaPacket? {
            if (bytes.size <= HEADER) return null
            val kind = when (bytes[0].toInt()) {
                1 -> Kind.JPEG
                2 -> Kind.H264
                3 -> Kind.AUDIO
                else -> return null
            }
            fun number(at: Int, length: Int) =
                (at until at + length).fold(0L) { value, index -> value shl 8 or (bytes[index].toLong() and 0xFF) }
            return MediaPacket(kind, bytes[1].toInt() and 1 == 1, number(4, 2).toInt(), number(6, 2).toInt(), number(8, 4), bytes)
        }
    }
}

/** Finds the pieces of an Annex B stream. */
object H264 {
    /** The sequence and picture parameter sets, each with its start code, or null if either is missing. */
    fun parameterSets(bytes: ByteArray, offset: Int): Pair<ByteArray, ByteArray>? {
        val starts = starts(bytes, offset)
        var sps: ByteArray? = null
        var pps: ByteArray? = null
        starts.forEachIndexed { index, start ->
            if (start + 4 >= bytes.size) return@forEachIndexed
            val end = starts.getOrElse(index + 1) { bytes.size }
            when (bytes[start + 4].toInt() and 0x1F) {
                7 -> sps = bytes.copyOfRange(start, end)
                8 -> pps = bytes.copyOfRange(start, end)
                // Parameter sets come before the picture, which is the long part.
                1, 5 -> return@forEachIndexed
            }
        }
        return sps?.let { first -> pps?.let { second -> first to second } }
    }

    /** Four-byte start codes only, which is the only kind the Mac sends. */
    fun starts(bytes: ByteArray, offset: Int): List<Int> {
        val found = mutableListOf<Int>()
        var index = offset
        while (index + 3 < bytes.size) {
            val third = bytes[index + 2].toInt()
            if (third != 0 && third != 1) {
                index += 3
            } else if (bytes[index].toInt() == 0 && bytes[index + 1].toInt() == 0 && third == 0 && bytes[index + 3].toInt() == 1) {
                found += index
                index += 4
            } else {
                index++
            }
        }
        return found
    }
}
