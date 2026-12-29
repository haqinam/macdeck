package com.roamresilient.macdeck.link

import com.roamresilient.macdeck.link.SavedLists.Command
import com.roamresilient.macdeck.link.SavedLists.Content
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AwayToolsTest {
    @Test fun neverReplacesAFile() {
        assertEquals("a.png", MacRemote.freeName("a.png", emptyList()))
        assertEquals("a 2.png", MacRemote.freeName("a.png", listOf("A.PNG")))
        assertEquals("a 3.png", MacRemote.freeName("a.png", listOf("a.png", "a 2.png")))
        assertEquals("notes 2", MacRemote.freeName("notes", listOf("notes")))
        assertEquals("e\u0301 2.txt", MacRemote.freeName("e\u0301.txt", listOf("\u00E9.txt")))
    }

    @Test fun escapesPathsLikeTerminal() {
        assertEquals("/Users/me/My\\ Photo\\ \\(1\\).png", MacRemote.typedPath("/Users/me/My Photo (1).png"))
        assertEquals("/tmp/it\\'s\\ \\\$HOME\\;ls", MacRemote.typedPath("/tmp/it's \$HOME;ls"))
        assertEquals("/tmp/é.txt", MacRemote.typedPath("/tmp/é.txt"))
    }

    /** Typing it would press Return halfway, and run what comes after. */
    @Test fun refusesPathsWithLineBreaks() {
        assertNull(MacRemote.typedPath("/tmp/a\nrm"))
        assertNull(MacRemote.typedPath("/tmp/a\u2028b"))
    }

    @Test fun explainsRefusals() {
        assertEquals(MacRemote.PAUSED, MacRemote.failure(423, "{}").message)
        assertEquals(MacRemote.UNSUPPORTED, MacRemote.failure(404, """{"error":"Not found"}""").message)
        assertEquals("File not readable", MacRemote.failure(404, """{"error":"File not readable"}""").message)
        assertTrue(MacRemote.failure(502, "<html>").isUnreachable)
    }

    @Test fun undoesTypographicCharacters() {
        assertEquals("git log --oneline \"x\" 'y'", SavedLists.plain(" git log —oneline “x” ‘y’ "))
    }

    @Test fun dropsColorCodes() {
        val output = MacRemote.Output(1, "\u001B[1;32mok\u001B[0m\n", "bad\n")
        assertEquals("ok\n\nbad", CommandText.readable(output))
        assertEquals("Failed with code 1", CommandText.failure(output))
    }

    @Test fun editingKeepsTheOrder() {
        val lists = Content(emptyList(), listOf(Command("A", "a"), Command("B", "b"), Command("C", "c")))
            .saving(Command("B2", "b2"), Command("B", "b"))
        assertEquals(listOf("A", "B2", "C"), lists.commands.map { it.name })
        assertEquals(listOf("a", "b2"), lists.saving(Command("A again", "a"), lists.commands[2]).commands.map { it.command })
    }

    private var stored: String? = null
    private fun lists() = SavedLists({ stored }, { stored = it })
    private val theirs = Content(listOf("ship it"), emptyList())

    @Test fun takesTheMacsLists() {
        val lists = lists()
        lists.receive(theirs)
        assertEquals(theirs, lists.content)
        assertFalse(lists.isUnsent)
    }

    @Test fun joinsListsMadeBeforeTheyMet() {
        val lists = lists()
        lists.change { it.copy(replies = listOf("mine", "ship it")) }
        lists.receive(theirs)
        assertEquals(listOf("ship it", "mine"), lists.content.replies)
        assertTrue(lists.isUnsent)
    }

    @Test fun aChangeMadeHereSurvivesARestart() {
        val lists = lists()
        lists.receive(theirs)
        lists.change { it.copy(replies = emptyList()) }
        val again = lists()
        assertTrue(again.content.replies.isEmpty())
        assertTrue(again.isUnsent)
        // Already met, so what was deleted here stays deleted.
        again.receive(theirs)
        assertTrue(again.content.replies.isEmpty())
    }

    @Test fun keepsListsAMacCannotStore() {
        val lists = lists()
        lists.change { it.copy(replies = listOf("mine")) }
        lists.receive(null)
        assertEquals(listOf("mine"), lists.content.replies)
        assertTrue(lists.isUnsent)
    }
}
