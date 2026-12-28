package com.roamresilient.macdeck.link

import androidx.compose.ui.graphics.Color
import org.json.JSONObject
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class MessagesTest {
    private inline fun <reified T : IncomingMessage> read(text: String) = IncomingMessage.read(text) as T

    @Test fun readsSmallMessages() {
        assertEquals(1.5, read<IncomingMessage.Pong>("""{"t":"pong","ts":1.5,"hostTs":1}""").sentAt, 0.0)
        assertEquals(IncomingMessage.Pointer(Vec(0.25, 1.0), 7), IncomingMessage.read("""{"t":"cursor","x":0.25,"y":1,"n":7}"""))
        assertEquals(MacSession.Route(false, "fra"), read<IncomingMessage.Route>("""{"t":"route","direct":false,"relay":"fra"}""").route)
        assertTrue(read<IncomingMessage.TextFocus>("""{"t":"focus","text":true}""").isText)
        assertEquals("a", read<IncomingMessage.Clipboard>("""{"t":"clipboard","text":"a","updatedAt":1}""").text)
        assertEquals("Hi", read<IncomingMessage.Notice>("""{"t":"toast","level":"info","message":"Hi"}""").text)
    }

    @Test fun readsColorsAndThePointersPicture() {
        val glow = read<IncomingMessage.Glow>("""{"t":"glow","c":[16711680,0,0,0,0,0,0,255]}""")
        assertEquals(Color.Red, glow.colors.first())
        assertEquals(Color.Blue, glow.colors.last())
        val image = read<IncomingMessage.PointerImage>("""{"t":"cursor.image","png":"AQID","w":17,"h":23,"hx":4,"hy":5}""")
        assertArrayEquals(byteArrayOf(1, 2, 3), image.png)
        assertEquals(listOf(17f, 23f, 4f, 5f), listOf(image.width, image.height, image.hotX, image.hotY))
    }

    @Test fun readsThatTheMacIsLeavingAndWhatCouldCutItOff() {
        assertEquals(IncomingMessage.Leaving, IncomingMessage.read("""{"t":"leaving"}"""))
        val items = Reachability.read(
            JSONObject("""{"items":[{"id":"a","level":"warning","title":"T","detail":"D"},{"id":"b","level":"new","title":"T","detail":"D"}]}""")
        ).items
        assertEquals(listOf(Reachability.Level.WARNING, Reachability.Level.NOTE), items.map { it.level })
    }

    @Test fun ignoresWhatItCannotRead() {
        for (text in listOf(
            "", "[]", "{}", """{"t":"new"}""", """{"t":"state"}""", """{"t":"cursor","x":"left"}""", """{"t":"glow","c":[1,2]}""",
            """{"t":"cursor.image","png":"%%","w":1,"h":1}""", """{"t":"cursor.image","png":"AQID","w":0,"h":1}""", """{"t":"toast"}""",
        )) assertNull(text, IncomingMessage.read(text))
    }

    @Test fun readsTheMacsState() {
        val state = read<IncomingMessage.State>(
            """{"t":"state","data":{"hostname":"Studio","paused":true,"activeDisplayIndex":1,"displays":[
            {"index":0,"name":"One","width":3024,"height":1964,"scale":2,"isPrimary":true},{"index":1,"name":"Two","width":1920,"height":1080,"scale":1}],
            "volume":12,"muted":true,"brightness":34,"darkMode":true,"caffeinate":true,"battery":{"present":true,"percent":91,"charging":false},
            "runningApps":[{"name":"Notes","bundleId":"com.apple.Notes","isActive":true,"isHidden":false}],"installedApps":[{"name":"A","path":"/A.app"}],
            "permissions":{"screenRecording":true,"accessibility":false}}}"""
        ).state
        assertEquals("Studio", state.hostname)
        assertEquals("Two", state.activeDisplay?.name)
        assertEquals(1512.0, state.displays[0].pointWidth, 0.0)
        assertTrue(state.paused && state.darkMode && state.caffeinate && state.muted)
        assertEquals(MacState.App("Notes", "com.apple.Notes", isActive = true, isHidden = false), state.runningApps.single())
        assertFalse(state.permissions.accessibility)
    }

    @Test fun survivesAStateWithPiecesMissing() {
        val state = MacState.read(JSONObject("""{"displays":[null,{"index":3}],"battery":null,"hostname":null,"runningApps":7}"""))
        assertEquals("", state.hostname)
        assertEquals(3, state.activeDisplay?.index)
        assertTrue(state.permissions.screenRecording)
        assertEquals(state, MacState.read(JSONObject("""{"displays":[null,{"index":3}]}""")))
    }

    @Test fun survivesNumbersJSONCannotCarry() {
        assertNull(messageText("mouse.move", "dx" to Double.NaN))
        assertNull(messageText("mouse.move", "dx" to Double.POSITIVE_INFINITY))
        val sent = JSONObject(messageText("key.tap", "code" to "KeyA", "modifiers" to listOf("cmd", "shift"))!!)
        assertEquals("key.tap", sent.getString("t"))
        assertEquals("shift", sent.getJSONArray("modifiers").getString(1))
    }

    private fun task(state: String, kind: String = "\"pointer\"") =
        """{"t":"assistant","data":{"places":[{"id":"s","name":"This Mac","isThisMac":true}],"task":{"id":"t","request":"Tidy up",
        "place":{"id":"s","name":"This Mac","isThisMac":true},"state":"$state","steps":[{"id":"1","title":"Look","state":"done"}],"doing":"",
        "ask":{"id":"r","question":"Approve?","actions":[{"title":"Click","detail":"","kind":$kind}]},"answer":"","unmet":["Nothing"],"problem":"","isLost":false}}}"""

    @Test fun readsATaskThatAsksForPermission() {
        val status = read<IncomingMessage.Assistant>(task("asking")).status
        assertEquals(AssistantStatus.Task.State.ASKING, status.task?.state)
        assertEquals(AssistantStatus.Step.State.DONE, status.task?.steps?.single()?.state)
        assertEquals("clicks and typing", status.task?.ask?.lastingPermission)
        assertEquals(listOf("Nothing"), status.task?.unmet)
        assertNull(read<IncomingMessage.Assistant>("""{"t":"assistant","data":{"places":[]}}""").status.task)
    }

    @Test fun neverOffersLastingPermissionForCommands() {
        assertNull(read<IncomingMessage.Assistant>(task("asking", kind = "null")).status.task?.ask?.lastingPermission)
        val click = AssistantStatus.Action("Click", "", "pointer")
        val command = AssistantStatus.Action("Run a command", "ls", null)
        assertNull(AssistantStatus.Ask("r", "", listOf(click, command)).lastingPermission)
    }

    @Test fun ignoresATaskItCannotJudge() = assertNull(IncomingMessage.read(task("levitating")))
}
