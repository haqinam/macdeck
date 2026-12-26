package com.roamresilient.macdeck.link

import okhttp3.HttpUrl.Companion.toHttpUrl
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.ServerSocket
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

class ConnectionTest {
    @Test fun retriesQuicklyAndKeepsTrying() {
        assertEquals(listOf(0.25, 0.25, 0.5, 1.0, 2.0, 2.0), listOf(0, 1, 2, 3, 4, 500).map(::retryDelay))
    }

    /** Time that only moves when the test says so. */
    private class Clock {
        private val actions = mutableListOf<Pair<Long, () -> Unit>>()
        private var now = 0L

        fun later(delay: Long, action: () -> Unit) {
            actions += now + delay to action
        }

        fun advance(milliseconds: Long) {
            val end = now + milliseconds
            while (true) {
                val next = actions.filter { it.first <= end }.minByOrNull { it.first } ?: break
                actions -= next
                now = next.first
                next.second()
            }
            now = end
        }
    }

    @Test fun waitsQuietlyForTheFirstKeyframe() {
        val clock = Clock()
        val wait = KeyframeWait(clock::later)
        var requests = 0
        wait.begin { requests++ }
        // The Mac already owes one, and asking again per frame would fill a slow link with keyframes.
        repeat(5) { wait.need() }
        clock.advance(2_900)
        assertEquals(0, requests)
        clock.advance(200)
        assertEquals(1, requests)
        clock.advance(6_000)
        assertEquals(2, requests)
        wait.arrived()
        clock.advance(100_000)
        assertEquals(2, requests)
        wait.need()
        wait.need()
        assertEquals(3, requests)
        assertTrue(wait.isWaiting)
    }

    @Test fun remindersSlowDownAndEndWithTheConnection() {
        val clock = Clock()
        val wait = KeyframeWait(clock::later)
        var requests = 0
        wait.begin { requests++ }
        clock.advance(3_000L + 6_000 + 12_000 + 24_000 + 30_000 + 30_000)
        assertEquals(6, requests)
        wait.pause()
        clock.advance(100_000)
        assertEquals(6, requests)
        wait.ask()
        assertEquals(7, requests)
        wait.end()
        clock.advance(100_000)
        wait.ask()
        assertEquals(7, requests)
    }

    @Test fun asksForLessOneStepAtATime() {
        var wish: StreamWish? = StreamWish(StreamWish.HEVC)
        val steps = generateSequence { wish?.also { wish = it.easier(120) } }.toList()
        assertEquals(listOf(120, 60, 60, 60), steps.map { it.frameRate(120) })
        assertEquals(listOf(2, 2, 1, 1), steps.map { it.scale })
        assertEquals(listOf("hevc", "hevc", "hevc", "h264"), steps.map { it.codec })
        assertEquals(steps.first(), steps.last().best)
        // A 60 Hz screen never asked for more, so there is nothing to give up there.
        assertEquals(1, steps.first().easier(60)?.scale)
    }

    @Test fun knowsTheRateLargePicturesComeAt() {
        assertEquals(120, sentFrameRate(120, 3024, 1964))
        assertEquals(60, sentFrameRate(120, 5120, 2880))
        assertEquals(60, sentFrameRate(60, 1280, 800))
    }

    @Test fun namesTheDevice() {
        assertEquals("Samsung SM-F966U", deviceName("samsung", "SM-F966U"))
        assertEquals("Google Pixel 9", deviceName("Google", "Pixel 9"))
        assertEquals("OnePlus 13", deviceName("OnePlus", "OnePlus 13"))
        assertEquals("Android", deviceName("", " "))
    }

    @Test fun pressesReturnAndTab() {
        assertEquals(listOf(Stroke.Text("a👩‍👧é")), Stroke.read("a👩‍👧é"))
        assertEquals(listOf(Stroke.Key("Enter")), Stroke.read("\n"))
        assertEquals(listOf(Stroke.Text("one"), Stroke.Key("Enter"), Stroke.Key("Tab"), Stroke.Text("two")), Stroke.read("one\r\n\ttwo"))
    }

    @Test fun skipsSoundUntilItHasCaughtUp() {
        val pacer = SoundPacer(most = 100, little = 30)
        assertEquals(listOf(true, true, false, false, true, true), listOf(0, 100, 101, 60, 30, 60).map(pacer::admits))
    }

    private class Recorder : MacSocket.Listener {
        val closed = CountDownLatch(1)
        override fun onOpen(socket: MacSocket) = Unit
        override fun onBinary(socket: MacSocket, bytes: ByteArray) = Unit
        override fun onText(socket: MacSocket, text: String) = Unit
        override fun onClose(socket: MacSocket) = closed.countDown()
    }

    @Test fun givesUpOnAMacThatNeverAnswers() = ServerSocket(0).use { server ->
        val recorder = Recorder()
        val socket = MacSocket("http://127.0.0.1:${server.localPort}/ws".toHttpUrl(), "x", recorder)
        socket.send("mouse.move", "dx" to Double.NaN)
        socket.open(300)
        assertTrue(recorder.closed.await(3, TimeUnit.SECONDS))
    }

    @Test fun saysNothingOnceClosed() = ServerSocket(0).use { server ->
        val recorder = Recorder()
        val socket = MacSocket("http://127.0.0.1:${server.localPort}/ws".toHttpUrl(), "x", recorder)
        socket.open(300)
        socket.close()
        assertFalse(recorder.closed.await(800, TimeUnit.MILLISECONDS))
    }

    @Test fun findsNobodyAtADeadAddress() = kotlinx.coroutines.runBlocking {
        val port = ServerSocket(0).use { it.localPort }
        assertNull(MacFinder.firstToAnswer(listOf("http://127.0.0.1:$port", "not an address")))
        assertNull(MacFinder.firstToAnswer(emptyList()))
    }
}
