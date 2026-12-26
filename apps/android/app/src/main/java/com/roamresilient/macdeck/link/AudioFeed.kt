package com.roamresilient.macdeck.link

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Process
import android.os.SystemClock

/** Keeps sound from falling behind the picture. When a hiccup leaves too much waiting, some is skipped until little is. */
class SoundPacer(private val most: Int, private val little: Int) {
    private var isCatchingUp = false

    fun admits(waiting: Int): Boolean {
        if (waiting > most) isCatchingUp = true
        if (waiting <= little) isCatchingUp = false
        return !isCatchingUp
    }
}

/** Plays the Mac's sound: 48 kHz stereo, 16-bit little-endian samples. */
class AudioFeed {
    private val thread = HandlerThread("macdeck.audio", Process.THREAD_PRIORITY_AUDIO).apply { start() }
    private val handler = Handler(thread.looper)

    // Used on the audio thread only.
    private var isWanted = false
    private var track: AudioTrack? = null
    private var pacer = SoundPacer(MOST, LITTLE)
    private var written = 0
    private var lastStart = 0L

    fun setEnabled(enabled: Boolean) {
        handler.post {
            if (enabled == isWanted) return@post
            isWanted = enabled
            if (enabled) start() else stop()
        }
    }

    fun receive(packet: MediaPacket) {
        handler.post { play(packet) }
    }

    fun close() {
        handler.post {
            isWanted = false
            stop()
            thread.quitSafely()
        }
    }

    private fun play(packet: MediaPacket) {
        if (!isWanted) return
        // The system can take the output away, such as when headphones go. Sound still arriving is the cue to try again.
        if (track == null && SystemClock.elapsedRealtime() - lastStart > 1_000) start()
        val track = track ?: return
        // Both numbers wrap around after some hours, and their difference stays right.
        if (!pacer.admits(written - track.playbackHeadPosition)) return
        val bytes = track.write(packet.bytes, packet.offset, packet.size / FRAME * FRAME, AudioTrack.WRITE_NON_BLOCKING)
        if (bytes < 0) stop() else written += bytes / FRAME
    }

    private fun start() {
        stop()
        lastStart = SystemClock.elapsedRealtime()
        pacer = SoundPacer(MOST, LITTLE)
        written = 0
        val smallest = AudioTrack.getMinBufferSize(RATE, AudioFormat.CHANNEL_OUT_STEREO, AudioFormat.ENCODING_PCM_16BIT)
        track = try {
            AudioTrack.Builder()
                .setAudioAttributes(
                    AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MOVIE).build()
                )
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setSampleRate(RATE)
                        .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO)
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .build()
                )
                .setBufferSizeInBytes(maxOf(smallest, ROOM * FRAME))
                .setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY)
                .build()
                .apply {
                    // Playing starts once this much has come in, which would otherwise be a full buffer.
                    if (Build.VERSION.SDK_INT >= 31) setStartThresholdInFrames(LITTLE) else setBufferSizeInFrames(LITTLE * 2)
                    play()
                }
        } catch (error: RuntimeException) {
            // Building and playing fail in several ways when the output is busy.
            null
        }
    }

    private fun stop() {
        track?.release()
        track = null
    }

    private companion object {
        const val RATE = 48_000
        /** Two channels of two bytes. */
        const val FRAME = 4
        const val ROOM = RATE / 4
        const val MOST = RATE / 8
        const val LITTLE = RATE / 25
    }
}
