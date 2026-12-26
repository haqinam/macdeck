package com.roamresilient.macdeck.link

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class MacFinderTest {
    @Test fun readsTheMacsCode() {
        assertEquals("https://studio.tail1234.ts.net" to "123456", MacFinder.parse("https://studio.tail1234.ts.net/?pin=123456"))
        assertEquals("http://100.101.102.103:9455" to "123456", MacFinder.parse("http://100.101.102.103:9455/?pin=123456"))
    }

    @Test fun addsThePortToABareName() {
        assertEquals("http://100.101.102.103:9455" to null, MacFinder.parse(" 100.101.102.103 "))
        assertEquals("http://studio:9000" to null, MacFinder.parse("studio:9000"))
        assertEquals("http://studio:80" to null, MacFinder.parse("studio:80"))
    }

    @Test fun readsIPv6Addresses() {
        assertEquals("http://[fd7a:115c:a1e0::1]:9455" to null, MacFinder.parse("fd7a:115c:a1e0::1"))
        assertEquals("http://[fd7a:115c:a1e0::1]:9455" to null, MacFinder.parse("[fd7a:115c:a1e0::1]"))
        assertEquals("http://[fd7a:115c:a1e0::1]:80" to null, MacFinder.parse("[fd7a:115c:a1e0::1]:80"))
    }

    @Test fun refusesWhatIsNoAddress() {
        for (text in listOf("", "  ", "mailto://someone", "http://", "two words")) assertNull(text, MacFinder.parse(text))
    }

    private fun health(tailscaleIP: String?) = MacFinder.Health("Studio", 9455, tailscaleIP, null, null)

    @Test fun keepsTailscaleAddressesWhileTheMacIsStillStarting() {
        val tailscale = "http://100.1.2.3:9455"
        val local = "http://192.168.1.5:9455"
        assertEquals(listOf(tailscale, local), MacFinder.addresses(health(null), listOf(tailscale, local), winner = local))
        assertEquals(listOf("http://100.9.9.9:9455", local), MacFinder.addresses(health("100.9.9.9"), listOf(tailscale, local), winner = local))
        assertEquals(listOf(local), MacFinder.addresses(health(null), emptyList(), winner = local))
    }

    @Test fun putsIPv6InBrackets() {
        assertEquals("http://[fd7a::1]:9455", MacFinder.addresses(health("fd7a::1"), "http://studio:9455").first())
    }

    @Test fun triesTheAddressThatWorkedFirst() {
        val mac = SavedMac("Studio", "t", listOf("a", "b", "c"), lastWorking = "b")
        assertEquals(listOf("b", "a", "c"), mac.candidates)
        assertEquals(mac, SavedMac.read(mac.json()))
        val fresh = mac.copy(lastWorking = null)
        assertEquals(fresh, SavedMac.read(fresh.json()))
    }
}
