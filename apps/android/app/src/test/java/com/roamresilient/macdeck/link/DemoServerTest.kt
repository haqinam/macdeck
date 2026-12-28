package com.roamresilient.macdeck.link

import kotlinx.coroutines.runBlocking
import okhttp3.HttpUrl.Companion.toHttpUrl
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.assertThrows
import org.junit.Assume.assumeNotNull
import org.junit.Before
import org.junit.Test
import java.io.File
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit

/**
 * Pairs and talks with a running demo server. Skipped unless one is named:
 * `PORT=9555 node demo-server/server.mjs`, then `MACDECK_DEMO=http://127.0.0.1:9555 ./gradlew test`.
 */
class DemoServerTest {
    private val address: String? = System.getenv("MACDECK_DEMO")

    @Before fun needsAServer() = assumeNotNull(address)

    private class Recorder : MacSocket.Listener {
        val messages = LinkedBlockingQueue<IncomingMessage>()
        val packets = LinkedBlockingQueue<MediaPacket>()
        val events = LinkedBlockingQueue<String>()
        override fun onOpen(socket: MacSocket) { events += "open" }
        override fun onText(socket: MacSocket, text: String) { IncomingMessage.read(text)?.let(messages::add) }
        override fun onBinary(socket: MacSocket, bytes: ByteArray) { MediaPacket.read(bytes)?.let(packets::add) }
        override fun onClose(socket: MacSocket) { events += "close" }

        inline fun <reified T : IncomingMessage> next(): T {
            while (true) (messages.poll(5, TimeUnit.SECONDS) ?: error("No ${T::class.simpleName}")).let { if (it is T) return it }
        }
    }

    @Test fun pairsAndStreams() = runBlocking {
        val address = address!!
        val wrong = assertThrows(MacFinder.PairingException::class.java) { runBlocking { MacFinder.pair(address, "000000", "Test") } }
        assertEquals(MacFinder.WRONG_CODE, wrong.message)

        val mac = MacFinder.pair(address, "246810", "Test Phone")
        assertTrue(address in mac.addresses)
        assertFalse(MacFinder.isTokenRejected(mac, address))
        assertTrue(MacFinder.isTokenRejected(mac.copy(token = "nope"), address))
        assertNull(MacFinder.icon("bundle", "com.apple.Notes", mac, address))

        val url = "$address/ws?device=Test%20Phone&cursor=client&codec=hevc&fps=60&quality=90&scale=2".toHttpUrl()
        val seen = Recorder()
        val socket = MacSocket(url, mac.token, seen)
        socket.open(5_000)
        assertEquals("open", seen.events.poll(5, TimeUnit.SECONDS))
        assertTrue(seen.next<IncomingMessage.PointerImage>().png.isNotEmpty())
        assertEquals(mac.name, seen.next<IncomingMessage.State>().state.hostname)
        socket.send("ping", "ts" to 12.25)
        assertEquals(12.25, seen.next<IncomingMessage.Pong>().sentAt, 0.0)
        socket.send("mouse.abs", "x" to 0.5, "y" to 0.25, "n" to 41)
        val pointer = seen.next<IncomingMessage.Pointer>()
        assertEquals(41, pointer.number)
        assertEquals(0.25, pointer.at.y, 0.01)

        val picture = seen.packets.poll(10, TimeUnit.SECONDS)
        // Without Pillow the server has no pictures to send.
        if (picture != null) {
            assertEquals(MediaPacket.Kind.JPEG, picture.kind)
            val start = picture.bytes.copyOfRange(picture.offset, picture.offset + 2)
            assertTrue(picture.width >= 320 && picture.isKeyframe)
            assertArrayEquals(byteArrayOf(0xFF.toByte(), 0xD8.toByte()), start)
        }
        socket.close()
        assertNull(seen.events.poll(500, TimeUnit.MILLISECONDS))

        val refused = Recorder()
        MacSocket(url, "nope", refused).open(5_000)
        assertEquals("close", refused.events.poll(5, TimeUnit.SECONDS))
    }

    @Test fun sendsFilesAndRunsCommands() = runBlocking {
        val address = address!!
        val remote = MacRemote(address, MacFinder.pair(address, "246810", "Test Phone").token)
        val folder = remote.folder("~/Downloads").path
        val name = "away + tools ${System.nanoTime()}.txt"
        val file = File.createTempFile("away", null).apply { writeText("hello") }
        val first = remote.upload(file, name, folder) {}
        val second = remote.upload(file, name, folder) {}
        assertEquals("$folder/$name", first)
        assertEquals("$folder/${name.removeSuffix(".txt")} 2.txt", second)

        val entry = remote.folder(folder).entries.first { it.path == second }
        val copy = File.createTempFile("copy", null)
        remote.download(entry, copy) {}
        assertEquals("hello", copy.readText())

        assertEquals(MacRemote.Output(0, "hi\n", ""), remote.run("echo hi"))
        listOf(first, second).forEach { File(it).delete() }

        val lists = SavedLists.Content(listOf("continue"), listOf(SavedLists.Command("Disk", "df -h /")))
        remote.save(lists)
        assertEquals(lists, remote.savedLists())

        val stranger = assertThrows(MacRemote.Failure::class.java) { runBlocking { MacRemote(address, "nope").folder(null) } }
        assertFalse(stranger.isUnreachable)
    }
}
