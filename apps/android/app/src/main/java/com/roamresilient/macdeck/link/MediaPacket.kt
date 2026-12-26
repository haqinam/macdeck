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
    enum class Kind { JPEG, H264, AUDIO, HEVC }

    val offset get() = HEADER
    val size get() = bytes.size - HEADER

    companion object {
        const val HEADER = 16

        fun read(bytes: ByteArray): MediaPacket? {
            if (bytes.size <= HEADER) return null
            val kind = Kind.entries.getOrNull(bytes[0] - 1) ?: return null
            fun number(at: Int, length: Int) =
                (at until at + length).fold(0L) { value, index -> value shl 8 or (bytes[index].toLong() and 0xFF) }
            return MediaPacket(kind, bytes[1].toInt() and 1 == 1, number(4, 2).toInt(), number(6, 2).toInt(), number(8, 4), bytes)
        }
    }
}

/** Finds the pieces of an Annex B stream. */
object AnnexB {
    /** The parameter sets before the first picture, each with its start code, or null if one is missing. */
    fun parameterSets(bytes: ByteArray, offset: Int, isHEVC: Boolean): List<ByteArray>? {
        val sets = mutableListOf<ByteArray>()
        var start = nextStart(bytes, offset)
        while (start + 4 < bytes.size) {
            val first = bytes[start + 4].toInt()
            // The picture is the long part, and nothing after its start matters.
            if (isPicture(first, isHEVC)) break
            val end = nextStart(bytes, start + 4)
            if (isParameterSet(first, isHEVC)) sets += bytes.copyOfRange(start, end)
            start = end
        }
        return sets.takeIf { it.size >= if (isHEVC) 3 else 2 }
    }

    /** SPS and PPS, and for HEVC the VPS before them. */
    fun isParameterSet(first: Int, isHEVC: Boolean) =
        if (isHEVC) (first shr 1 and 0x3F) in 32..34 else (first and 0x1F) in 7..8

    private fun isPicture(first: Int, isHEVC: Boolean) =
        if (isHEVC) (first shr 1 and 0x3F) < 32 else (first and 0x1F) in 1..5

    /** The next four-byte start code, which is the only kind the Mac sends, or the end. */
    fun nextStart(bytes: ByteArray, from: Int): Int {
        var index = from
        while (index + 3 < bytes.size) {
            val third = bytes[index + 2].toInt()
            if (third != 0 && third != 1) {
                index += 3
            } else if (third == 0 && bytes[index].toInt() == 0 && bytes[index + 1].toInt() == 0 && bytes[index + 3].toInt() == 1) {
                return index
            } else {
                index++
            }
        }
        return bytes.size
    }
}
