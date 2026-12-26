package com.roamresilient.macdeck.link

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Paint
import android.graphics.Rect
import android.media.MediaCodec
import android.media.MediaFormat
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Parcel
import android.os.Process
import android.os.SystemClock
import android.util.Log
import android.view.Surface
import java.nio.ByteBuffer
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/** Carries video from the socket's thread straight to the surface, without crossing the main thread. */
class VideoFeed {
    /** Both are called on the decoder's thread. */
    var onSizeChange: ((width: Int, height: Int) -> Unit)? = null
    /** This device can't play what the Mac sends. */
    var onTooMuch: (() -> Unit)? = null

    private val thread = HandlerThread("macdeck.video", Process.THREAD_PRIORITY_URGENT_DISPLAY).apply { start() }
    private val handler = Handler(thread.looper)
    @Volatile private var newestStill: MediaPacket? = null

    // Everything from here on is used on the decoder's thread only.
    private class Stream(val mime: String, val width: Int, val height: Int, val sets: List<ByteArray>) {
        fun matches(other: Stream) = mime == other.mime && width == other.width && height == other.height &&
            sets.size == other.sets.size && sets.indices.all { sets[it].contentEquals(other.sets[it]) }
    }

    private val wait = KeyframeWait { delay, action -> handler.postDelayed(action, delay) }
    private var surface: Surface? = null
    /** The same surface for drawing still pictures. A surface has one producer at a time, and letting go of this makes way for the decoder. */
    private var paper: Surface? = null
    private var codec: MediaCodec? = null
    private var stream: Stream? = null
    private var hasShown = false
    private val pending = ArrayDeque<MediaPacket>()
    private val freeInputs = ArrayDeque<Int>()
    private val troubles = ArrayDeque<Long>()
    private var lastComplaint = 0L
    private var frameRate = 60
    private var triesAnyway = false
    private var width = 0
    private var height = 0
    private var still: Bitmap? = null
    private val smooth = Paint(Paint.FILTER_BITMAP_FLAG)

    /** Call when a connection opens, before its first frame. */
    fun begin(requestKeyframe: () -> Unit) {
        handler.post {
            wait.begin(requestKeyframe)
            if (surface == null) wait.pause()
        }
    }

    fun end() {
        handler.post(wait::end)
    }

    /** What the Mac was asked for. With [triesAnyway] there is nothing easier to ask for, so it plays as well as it can. */
    fun expect(frameRate: Int, triesAnyway: Boolean) {
        handler.post {
            this.triesAnyway = triesAnyway
            if (frameRate == this.frameRate) return@post
            this.frameRate = frameRate
            hintFrameRate()
        }
    }

    /** Null blocks until the decoder has let go of the old surface, which Android requires before it is destroyed. */
    fun setSurface(next: Surface?) {
        val done = CountDownLatch(1)
        handler.post {
            if (next !== surface) {
                stop()
                surface = next
                if (next == null) {
                    wait.pause()
                } else {
                    hintFrameRate()
                    wait.ask()
                }
            }
            done.countDown()
        }
        // A decoder that hangs mustn't take the whole app with it.
        if (next == null) done.await(1, TimeUnit.SECONDS)
    }

    fun receive(packet: MediaPacket) {
        if (packet.kind == MediaPacket.Kind.JPEG) newestStill = packet
        handler.post {
            if (packet.width != width || packet.height != height) {
                width = packet.width
                height = packet.height
                onSizeChange?.invoke(width, height)
            }
            if (surface == null) return@post
            when (packet.kind) {
                MediaPacket.Kind.H264, MediaPacket.Kind.HEVC -> decode(packet)
                // Each still is a whole picture, so older ones can be passed over.
                MediaPacket.Kind.JPEG -> if (packet === newestStill) draw(packet)
                MediaPacket.Kind.AUDIO -> Unit
            }
        }
    }

    fun close() {
        handler.post {
            wait.end()
            stop()
            surface = null
            thread.quitSafely()
        }
    }

    // MARK: - Video

    private fun decode(packet: MediaPacket) {
        // Frames before a keyframe build on a picture the decoder doesn't have.
        if (!packet.isKeyframe && (wait.isWaiting || codec == null)) {
            wait.need()
            return
        }
        attempt {
            if (packet.isKeyframe) {
                if (!prepare(packet)) return
                pending.clear()
                wait.arrived()
            }
            pending.addLast(packet)
            // While it starts, a decoder takes nothing. After that, this many waiting means it can't keep up.
            if (pending.size > if (hasShown) 10 else 90) {
                pending.clear()
                noteTrouble()
                wait.need()
            }
            feed()
        }
    }

    /** Gets a decoder ready for the pictures that start here. */
    private fun prepare(packet: MediaPacket): Boolean {
        val isHEVC = packet.kind == MediaPacket.Kind.HEVC
        val sets = AnnexB.parameterSets(packet.bytes, packet.offset, isHEVC)
        val current = stream
        if (sets == null) {
            if (codec == null) wait.need()
            return codec != null
        }
        val mime = if (isHEVC) MediaFormat.MIMETYPE_VIDEO_HEVC else MediaFormat.MIMETYPE_VIDEO_AVC
        val next = Stream(mime, packet.width, packet.height, sets)
        if (codec != null && current != null && current.matches(next)) return true

        stop()
        wait.hold()
        val rate = sentFrameRate(frameRate, next.width, next.height)
        val name = Decoders.find(mime, next.width, next.height, rate, triesAnyway)
        if (name == null) {
            complain()
            return false
        }
        try {
            start(name, next, rate, isTuned = true)
        } catch (error: Exception) {
            Log.w(TAG, "$name refused the fast settings", error)
            stop()
            start(name, next, rate, isTuned = false)
        }
        return true
    }

    private fun start(name: String, next: Stream, rate: Int, isTuned: Boolean) {
        // The stream itself says its colors are Display P3. MediaFormat has no name for that, and any other would be wrong.
        val format = MediaFormat.createVideoFormat(next.mime, next.width, next.height)
        if (next.mime == MediaFormat.MIMETYPE_VIDEO_HEVC) {
            format.setByteBuffer("csd-0", ByteBuffer.wrap(next.sets.reduce(ByteArray::plus)))
        } else {
            format.setByteBuffer("csd-0", ByteBuffer.wrap(next.sets.first()))
            format.setByteBuffer("csd-1", ByteBuffer.wrap(next.sets.drop(1).reduce(ByteArray::plus)))
        }
        format.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, maxOf(next.width * next.height / 2, 2 shl 20))
        if (isTuned) {
            format.setInteger(MediaFormat.KEY_PRIORITY, 0)
            format.setInteger(MediaFormat.KEY_OPERATING_RATE, rate)
            if (Build.VERSION.SDK_INT >= 30) format.setInteger(MediaFormat.KEY_LOW_LATENCY, 1)
        }
        paper?.release()
        paper = null
        val made = MediaCodec.createByCodecName(name)
        codec = made
        made.setCallback(Events(), handler)
        made.configure(format, surface, null, 0)
        made.start()
        stream = next
    }

    private inner class Events : MediaCodec.Callback() {
        // A decoder that was let go of can still have calls on their way.
        override fun onInputBufferAvailable(codec: MediaCodec, index: Int) {
            if (codec !== this@VideoFeed.codec) return
            freeInputs.addLast(index)
            attempt { feed() }
        }

        override fun onOutputBufferAvailable(codec: MediaCodec, index: Int, info: MediaCodec.BufferInfo) {
            if (codec !== this@VideoFeed.codec) return
            hasShown = true
            // A time of now shows it at the next refresh. When two are due at once, only the newer is shown.
            attempt { codec.releaseOutputBuffer(index, System.nanoTime()) }
        }

        override fun onError(codec: MediaCodec, error: MediaCodec.CodecException) {
            if (codec === this@VideoFeed.codec) fail(error)
        }

        override fun onOutputFormatChanged(codec: MediaCodec, format: MediaFormat) = Unit
    }

    private fun feed() {
        val codec = codec ?: return
        while (pending.isNotEmpty() && freeInputs.isNotEmpty()) {
            val packet = pending.removeFirst()
            val index = freeInputs.removeFirst()
            val buffer = codec.getInputBuffer(index) ?: error("No input buffer")
            buffer.clear()
            buffer.put(packet.bytes, packet.offset, packet.size)
            codec.queueInputBuffer(index, 0, packet.size, System.nanoTime() / 1000, if (packet.isKeyframe) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0)
        }
    }

    private inline fun attempt(body: () -> Unit) {
        try {
            body()
        } catch (error: Exception) {
            // Decoders fail in many ways: broken state, a bad argument, a frame that doesn't fit, or being taken by another app.
            fail(error)
        }
    }

    private fun fail(error: Exception) {
        Log.w(TAG, "The decoder failed", error)
        stop()
        noteTrouble()
        wait.need()
    }

    /** One failure can be bad luck. Several in a row mean this is too much for the device. */
    private fun noteTrouble() {
        val now = SystemClock.elapsedRealtime()
        while (troubles.isNotEmpty() && now - troubles.first() > 10_000) troubles.removeFirst()
        troubles.addLast(now)
        if (troubles.size < 3) return
        troubles.clear()
        complain()
    }

    /** What was on its way when the Mac was asked for less says nothing about its answer. */
    private fun complain() {
        val now = SystemClock.elapsedRealtime()
        if (triesAnyway || now - lastComplaint < 1_500) return
        lastComplaint = now
        onTooMuch?.invoke()
    }

    private fun stop() {
        codec?.let { runCatching { it.release() } }
        codec = null
        stream = null
        hasShown = false
        pending.clear()
        freeInputs.clear()
        paper?.release()
        paper = null
    }

    /** Lets a screen that can refresh faster do so. */
    private fun hintFrameRate() {
        if (Build.VERSION.SDK_INT < 30) return
        // Throws if the surface is already gone.
        runCatching { surface?.setFrameRate(frameRate.toFloat(), Surface.FRAME_RATE_COMPATIBILITY_DEFAULT) }
    }

    // MARK: - Still pictures

    /** The Mac falls back to JPEG when it has no video encoder. */
    private fun draw(packet: MediaPacket) {
        val picture = readStill(packet) ?: return
        if (codec != null) stop()
        try {
            val paper = paper ?: surface?.let(::copy)?.also { paper = it } ?: return
            val canvas = paper.lockCanvas(null)
            canvas.drawBitmap(picture, null, Rect(0, 0, canvas.width, canvas.height), smooth)
            paper.unlockCanvasAndPost(canvas)
            wait.arrived()
        } catch (error: Exception) {
            Log.w(TAG, "The picture couldn't be drawn", error)
            stop()
        }
    }

    /** Reuses the last picture's memory, since these come many times a second. */
    private fun readStill(packet: MediaPacket): Bitmap? {
        val options = BitmapFactory.Options().apply {
            inMutable = true
            inBitmap = still
        }
        val picture = try {
            BitmapFactory.decodeByteArray(packet.bytes, packet.offset, packet.size, options)
        } catch (error: IllegalArgumentException) {
            // This one is larger than the last.
            options.inBitmap = null
            BitmapFactory.decodeByteArray(packet.bytes, packet.offset, packet.size, options)
        }
        if (picture != null) still = picture
        return picture
    }

    private fun copy(surface: Surface): Surface {
        val parcel = Parcel.obtain()
        try {
            surface.writeToParcel(parcel, 0)
            parcel.setDataPosition(0)
            return Surface.CREATOR.createFromParcel(parcel)
        } finally {
            parcel.recycle()
        }
    }

    private companion object {
        const val TAG = "MacDeckVideo"
    }
}
