package com.roamresilient.macdeck.link

import android.media.MediaCodecInfo
import android.media.MediaCodecInfo.CodecCapabilities
import android.media.MediaCodecList
import android.media.MediaFormat
import android.os.Build

/** Which video this device can decode. The first use asks the system for its list, which is too slow for the main thread. */
object Decoders {
    private class Decoder(val info: MediaCodecInfo, mime: String) {
        val capabilities: CodecCapabilities = info.getCapabilitiesForType(mime)
        val isHardware = if (Build.VERSION.SDK_INT >= 29) info.isHardwareAccelerated else !info.name.isSoftwareName()
        val isPrompt = Build.VERSION.SDK_INT >= 30 && capabilities.isFeatureSupported(CodecCapabilities.FEATURE_LowLatency)

        fun plays(width: Int, height: Int, frameRate: Int) =
            capabilities.videoCapabilities?.areSizeAndRateSupported(width, height, frameRate.toDouble()) == true

        private fun String.isSoftwareName() = startsWith("OMX.google.", ignoreCase = true) || startsWith("c2.android.", ignoreCase = true)
    }

    /** Decoders that need one of these can't draw on an ordinary surface. */
    private val SPECIAL = listOf(CodecCapabilities.FEATURE_SecurePlayback, CodecCapabilities.FEATURE_TunneledPlayback)
    private val known by lazy { listOf(MediaFormat.MIMETYPE_VIDEO_HEVC, MediaFormat.MIMETYPE_VIDEO_AVC).associateWith(::list) }

    private fun list(mime: String): List<Decoder> = MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos
        .filter { info -> !info.isEncoder && info.supportedTypes.any { it.equals(mime, ignoreCase = true) } }
        .mapNotNull { info -> runCatching { Decoder(info, mime) }.getOrNull() }
        .filterNot { decoder -> SPECIAL.any(decoder.capabilities::isFeatureRequired) }
        .sortedWith(compareByDescending<Decoder> { it.isHardware }.thenByDescending { it.isPrompt })

    /** Decoding HEVC in software is too slow to be worth it. Emulators may, since they often have nothing else. */
    val prefersHEVC: Boolean
        get() {
            val decoders = known.getValue(MediaFormat.MIMETYPE_VIDEO_HEVC)
            val isEmulator = Build.HARDWARE == "ranchu" || Build.HARDWARE == "goldfish"
            return decoders.any { it.isHardware } || isEmulator && decoders.isNotEmpty()
        }

    /** The best decoder's name, or null if none can keep up. With [anyway], one that may not. */
    fun find(mime: String, width: Int, height: Int, frameRate: Int, anyway: Boolean): String? {
        val decoders = known.getValue(mime)
        val real = decoders.filter { it.isHardware }.ifEmpty { decoders }
        val found = real.firstOrNull { it.plays(width, height, frameRate) } ?: if (anyway) real.firstOrNull() else null
        return found?.info?.name
    }
}

/** The frame rate the Mac really sends: very large pictures come at 60 at most. See `PictureSize` in `mac-agent/`. */
fun sentFrameRate(asked: Int, width: Int, height: Int): Int =
    if (width.toLong() * height * 120 <= 1_000_000_000) asked else minOf(asked, 60)
