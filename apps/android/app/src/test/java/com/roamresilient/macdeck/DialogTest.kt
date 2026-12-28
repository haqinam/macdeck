package com.roamresilient.macdeck

import com.roamresilient.macdeck.link.DialogNews
import com.roamresilient.macdeck.link.DialogOutcome
import com.roamresilient.macdeck.link.IncomingMessage
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class DialogTest {
    private val question = """{"id":"a","title":"“Terminal” would like to access files","detail":"","buttons":[{"id":0,"title":"Don’t Allow"},{"id":1,"title":"Allow"}],"canAnswer":true,"allow":1,"deny":0,"askedAt":1.5}"""
    private val password = """{"id":"b","title":"Password","detail":"","buttons":[],"canAnswer":false,"askedAt":1}"""

    @Test fun readsWhatTheMacAsks() {
        val dialogs = (IncomingMessage.read("""{"t":"dialogs","data":[$question,$password]}""") as IncomingMessage.Dialogs).dialogs
        assertEquals(listOf(0, 1), dialogs[0].buttons.map { it.id })
        assertTrue(dialogs[0].isYesOrNo)
        assertFalse(dialogs[1].isYesOrNo)
        assertFalse(dialogs[1].canAnswer)
    }

    @Test fun notifiesOnlyWhenTheMacSaysSo() {
        assertEquals(listOf("b"), DialogNews.read("""{"dialogs":[$question,$password],"alerts":["b"]}""")!!.toShow.map { it.id })
        assertNull(DialogNews.read("<html>"))
    }

    @Test fun neverHidesAnAnswerThatWasNotTaken() {
        assertNull(DialogOutcome.of(200).problem)
        for (status in listOf(null, 401, 404, 409, 410, 423, 500)) assertNotNull(DialogOutcome.of(status).problem)
    }
}
