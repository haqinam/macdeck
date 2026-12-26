package com.roamresilient.macdeck.link

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack

/** Plays the Mac's sound: 48 kHz stereo, 16-bit little-endian samples. */
class AudioFeed {
    private var track: AudioTrack? = null

    @Synchronized
    fun setEnabled(enabled: Boolean) {
        if (enabled == (track != null)) return
        if (!enabled) {
            track?.release()
            track = null
            return
        }
        val format = AudioFormat.Builder()
            .setSampleRate(RATE)
            .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO)
            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
            .build()
        val smallest = AudioTrack.getMinBufferSize(RATE, AudioFormat.CHANNEL_OUT_STEREO, AudioFormat.ENCODING_PCM_16BIT)
        track = AudioTrack.Builder()
            .setAudioAttributes(
                AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MOVIE).build()
            )
            .setAudioFormat(format)
            // An eighth of a second. Sound that doesn't fit is dropped, so it can never fall behind the picture.
            .setBufferSizeInBytes(maxOf(smallest, RATE * 4 / 8))
            .setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY)
            .build()
            .apply { play() }
    }

    @Synchronized
    fun receive(packet: MediaPacket) {
        track?.write(packet.bytes, packet.offset, packet.size, AudioTrack.WRITE_NON_BLOCKING)
    }

    private companion object {
        const val RATE = 48_000
    }
}
