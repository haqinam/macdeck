package com.roamresilient.macdeck.sample

import com.roamresilient.macdeck.link.IncomingMessage
import com.roamresilient.macdeck.link.MacRemote
import com.roamresilient.macdeck.link.MacSocket
import com.roamresilient.macdeck.link.MediaPacket
import kotlinx.coroutines.runBlocking
import okhttp3.HttpUrl.Companion.toHttpUrl
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit

/** Talks with the sample Mac the way the app does. */
class SampleMacTest {
    private object Painter : SamplePainter {
        override val scale = 1f
        override fun screen(desktop: SampleDesktop) = byteArrayOf(0xFF.toByte(), 0xD8.toByte())
        override fun wallpaper(isDark: Boolean) = ByteArray(200_000)
        override fun icon(app: SampleDesktop.App) = app.id.toByteArray()
        override fun arrow() = byteArrayOf(1, 2, 3)
    }

    private class Recorder : MacSocket.Listener {
        val messages = LinkedBlockingQueue<IncomingMessage>()
        val packets = LinkedBlockingQueue<MediaPacket>()
        val events = LinkedBlockingQueue<String>()
        override fun onOpen(socket: MacSocket) { events += "open" }
        override fun onText(socket: MacSocket, text: String) { IncomingMessage.read(text)?.let(messages::add) }
        override fun onBinary(socket: MacSocket, bytes: ByteArray) { MediaPacket.read(bytes)?.let(packets::add) }
        override fun onClose(socket: MacSocket) { events += "close" }

        inline fun <reified T : IncomingMessage> next(matches: (T) -> Boolean = { true }): T {
            while (true) (messages.poll(5, TimeUnit.SECONDS) ?: error("No ${T::class.simpleName}")).let { if (it is T && matches(it)) return it }
        }
    }

    private val folder = File.createTempFile("sample", null).apply { delete() }
    private val sample = SampleMac(folder, Painter)
    private val address = sample.server.start()!!
    private val remote = MacRemote(address, sample.server.token)

    @After fun stop() {
        sample.server.stop()
        folder.deleteRecursively()
    }

    private fun connect(token: String = sample.server.token): Pair<MacSocket, Recorder> {
        val seen = Recorder()
        val socket = MacSocket("$address/ws?device=Test%20Phone&cursor=client".toHttpUrl(), token, seen)
        socket.open(5_000)
        return socket to seen
    }

    /** Dragging down sends a positive number, and brings back the earlier lines. */
    @Test fun scrollsTheNote() {
        val desktop = SampleDesktop()
        val page = desktop.windows.first { it.app == SampleDesktop.App.NOTES }.frame.center
        desktop.scroll(30f, page)
        assertEquals(30f, desktop.noteScroll, 0f)
        desktop.scroll(-50f, page)
        assertEquals(0f, desktop.noteScroll, 0f)
    }

    @Test fun foldersHaveAges() {
        val ages = remoteFolders().map { it.modifiedAt }
        assertEquals(4, ages.distinct().size)
        assertTrue(ages.all { java.time.Instant.parse(it).isBefore(java.time.Instant.now().minusSeconds(3600)) })
    }

    private fun remoteFolders() = runBlocking { remote.folder(null) }.entries.filter { it.isDirectory }

    @Test fun showsItsScreenAndFollowsThePointer() {
        val (socket, seen) = connect()
        assertEquals("open", seen.events.poll(5, TimeUnit.SECONDS))
        assertEquals(18f, seen.next<IncomingMessage.PointerImage>().width)
        val state = seen.next<IncomingMessage.State>().state
        assertEquals("Sample Mac", state.hostname)
        assertEquals(listOf("Files", "Notes", "Music"), state.runningApps.map { it.name })
        val picture = seen.packets.poll(5, TimeUnit.SECONDS)!!
        assertEquals(MediaPacket.Kind.JPEG, picture.kind)
        assertTrue(picture.isKeyframe)
        assertEquals(1512 to 982, picture.width to picture.height)

        socket.send("mouse.abs", "x" to 0.5, "y" to 0.25, "n" to 41)
        assertEquals(0.25, seen.next<IncomingMessage.Pointer> { it.number == 41 }.at.y, 0.001)
        socket.send("ping", "ts" to 12.25)
        assertEquals(12.25, seen.next<IncomingMessage.Pong>().sentAt, 0.0)

        // The page of the note, where text can be typed.
        socket.send("mouse.abs", "x" to 0.5, "y" to 0.5, "n" to 42)
        socket.send("mouse.click", "button" to "left", "count" to 1, "n" to 43)
        assertTrue(seen.next<IncomingMessage.TextFocus>().isText)
        socket.send("key.tap", "code" to "Digit1", "modifiers" to listOf("shift"))
        socket.send("key.text", "text" to "é🙂")
        socket.send("key.tap", "code" to "Backspace")
        socket.send("clipboard.get")
        assertTrue(seen.next<IncomingMessage.Clipboard>().text.endsWith("go ahead.!é"))

        socket.send("app.quit", "bundleId" to "music")
        assertEquals(listOf("Files", "Notes"), seen.next<IncomingMessage.State> { it.state.runningApps.size == 2 }.state.runningApps.map { it.name })
        socket.close()
    }

    @Test fun actsOutATaskAndAsksFirst() {
        val (socket, seen) = connect()
        socket.send("assistant.start", "text" to "Tidy up")
        val asking = seen.next<IncomingMessage.Assistant> { it.status.task?.ask != null }.status.task!!
        assertEquals("Tidy up", asking.request)
        socket.send("assistant.decide", "allow" to false)
        val refused = seen.next<IncomingMessage.Assistant> { it.status.task?.ask == null && it.status.task?.isOver == true }.status.task!!
        assertEquals("Nothing was moved.", refused.answer)
        socket.close()
    }

    @Test fun keepsFilesAndActsOutCommands() = runBlocking {
        val home = remote.folder(null)
        assertEquals("/Users/sample", home.path)
        assertEquals(listOf("Desktop", "Documents", "Downloads", "Pictures"), home.entries.map { it.name })
        val file = File.createTempFile("away", null).apply { writeText("hello") }
        assertEquals("/Users/sample/Downloads/a + b.txt", remote.upload(file, "a + b.txt", "/Users/sample/Downloads") {})
        val entry = remote.folder("/Users/sample/Downloads").entries.first { it.name == "a + b.txt" }
        val copy = File.createTempFile("copy", null)
        remote.download(entry, copy) {}
        assertEquals("hello", copy.readText())

        assertEquals("/Users/sample", remote.run("pwd").stdout.trim())
        assertEquals(127, remote.run("rm -rf /").exitCode)
        assertThrows(MacRemote.Failure::class.java) { runBlocking { remote.folder("/Users/sample/../..") } }
        assertThrows(MacRemote.Failure::class.java) { runBlocking { remote.folder("/etc") } }
        Unit
    }

    @Test fun letsNoOtherAppIn() {
        val stranger = assertThrows(MacRemote.Failure::class.java) { runBlocking { MacRemote(address, "nope").folder(null) } }
        assertFalse(stranger.isUnreachable)
        assertEquals("close", connect(token = "nope").second.events.poll(5, TimeUnit.SECONDS))
    }

    @Test fun comesBackAfterAPause() {
        val (first, seen) = connect()
        seen.next<IncomingMessage.State>()
        first.close()
        val (second, again) = connect()
        assertEquals("Sample Mac", again.next<IncomingMessage.State>().state.hostname)
        second.close()
    }
}
