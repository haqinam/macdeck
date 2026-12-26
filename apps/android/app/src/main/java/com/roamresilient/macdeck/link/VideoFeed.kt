package com.roamresilient.macdeck.link

import android.graphics.BitmapFactory
import android.graphics.Rect
import android.media.MediaCodec
import android.media.MediaFormat
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Process
import android.util.Log
import android.view.Surface
import java.nio.ByteBuffer

/** Decodes the Mac's picture straight onto a surface, showing each frame the moment it is ready. */
class VideoFeed {
    /** Called on the decoder's thread. */
    var onNeedsKeyframe: (() -> Unit)? = null
    var onSizeChange: ((width: Int, height: Int) -> Unit)? = null

    private val thread = HandlerThread("macdeck.video", Process.THREAD_PRIORITY_URGENT_DISPLAY).apply { start() }
    private val handler = Handler(thread.looper)

    private var surface: Surface? = null
    private var codec: MediaCodec? = null
    private var parameterSets: Pair<ByteArray, ByteArray>? = null
    private val waiting = ArrayDeque<MediaPacket>()
    private val freeInputs = ArrayDeque<Int>()
    private var needsKeyframe = true
    private var width = 0
    private var height = 0

    /** Blocks until the decoder has let go of the old surface, which Android requires before it is destroyed. */
    fun setSurface(next: Surface?) {
        val done = Object()
        var finished = false
        handler.post {
            stop()
            surface = next
            if (next != null) onNeedsKeyframe?.invoke()
            synchronized(done) {
                finished = true
                done.notifyAll()
            }
        }
        if (next == null) {
            synchronized(done) { while (!finished) done.wait(1000) }
        }
    }

    fun receive(packet: MediaPacket) {
        handler.post {
            if (packet.width != width || packet.height != height) {
                width = packet.width
                height = packet.height
                onSizeChange?.invoke(width, height)
            }
            when (packet.kind) {
                MediaPacket.Kind.H264 -> decode(packet)
                MediaPacket.Kind.JPEG -> draw(packet)
                MediaPacket.Kind.AUDIO -> Unit
            }
        }
    }

    private fun decode(packet: MediaPacket) {
        val surface = surface ?: return
        if (needsKeyframe && !packet.isKeyframe) return
        try {
            if (packet.isKeyframe) {
                val sets = H264.parameterSets(packet.bytes, packet.offset)
                val current = parameterSets
                val changed = sets != null &&
                    (current == null || !sets.first.contentEquals(current.first) || !sets.second.contentEquals(current.second))
                if (sets != null && (changed || codec == null)) start(sets, packet, surface)
                waiting.clear()
                needsKeyframe = false
            }
            if (codec == null) return
            waiting.addLast(packet)
            if (waiting.size > 8) {
                // The decoder is stuck behind. Starting over from a full picture is quicker than catching up.
                restart()
                return
            }
            feed()
        } catch (error: IllegalStateException) {
            Log.w(TAG, "Decoder failed", error)
            restart()
        }
    }

    private fun start(sets: Pair<ByteArray, ByteArray>, packet: MediaPacket, surface: Surface) {
        stop()
        val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, packet.width, packet.height).apply {
            setByteBuffer("csd-0", ByteBuffer.wrap(sets.first))
            setByteBuffer("csd-1", ByteBuffer.wrap(sets.second))
            setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, maxOf(packet.width * packet.height / 2, 2 shl 20))
            setInteger(MediaFormat.KEY_PRIORITY, 0)
            setInteger(MediaFormat.KEY_OPERATING_RATE, 120)
            if (Build.VERSION.SDK_INT >= 30) setInteger(MediaFormat.KEY_LOW_LATENCY, 1)
        }
        val made = MediaCodec.createDecoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
        made.setCallback(object : MediaCodec.Callback() {
            override fun onInputBufferAvailable(codec: MediaCodec, index: Int) {
                if (codec !== this@VideoFeed.codec) return
                freeInputs.addLast(index)
                guarded { feed() }
            }

            override fun onOutputBufferAvailable(codec: MediaCodec, index: Int, info: MediaCodec.BufferInfo) {
                if (codec === this@VideoFeed.codec) guarded { codec.releaseOutputBuffer(index, true) }
            }

            override fun onError(codec: MediaCodec, error: MediaCodec.CodecException) {
                Log.w(TAG, "Decoder failed", error)
                if (codec === this@VideoFeed.codec) restart()
            }

            override fun onOutputFormatChanged(codec: MediaCodec, format: MediaFormat) = Unit
        }, handler)
        codec = made
        made.configure(format, surface, null, 0)
        made.start()
        parameterSets = sets
    }

    private inline fun guarded(body: () -> Unit) {
        try {
            body()
        } catch (error: IllegalStateException) {
            Log.w(TAG, "Decoder failed", error)
            restart()
        }
    }

    private fun feed() {
        val codec = codec ?: return
        while (waiting.isNotEmpty() && freeInputs.isNotEmpty()) {
            val packet = waiting.removeFirst()
            val index = freeInputs.removeFirst()
            val buffer = codec.getInputBuffer(index) ?: continue
            if (buffer.capacity() < packet.size) {
                restart()
                return
            }
            buffer.clear()
            buffer.put(packet.bytes, packet.offset, packet.size)
            codec.queueInputBuffer(index, 0, packet.size, System.nanoTime() / 1000, 0)
        }
    }

    private fun restart() {
        stop()
        onNeedsKeyframe?.invoke()
    }

    private fun stop() {
        codec?.let { runCatching { it.release() } }
        codec = null
        parameterSets = null
        needsKeyframe = true
        waiting.clear()
        freeInputs.clear()
    }

    /** Still pictures arrive when the Mac can't encode video. */
    private fun draw(packet: MediaPacket) {
        val surface = surface ?: return
        if (codec != null) stop()
        val picture = BitmapFactory.decodeByteArray(packet.bytes, packet.offset, packet.size) ?: return
        runCatching {
            val canvas = surface.lockHardwareCanvas()
            canvas.drawBitmap(picture, null, Rect(0, 0, canvas.width, canvas.height), null)
            surface.unlockCanvasAndPost(canvas)
        }
    }

    private companion object {
        const val TAG = "MacDeckVideo"
    }
}
