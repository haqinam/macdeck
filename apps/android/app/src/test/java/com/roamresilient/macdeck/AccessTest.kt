package com.roamresilient.macdeck

import android.content.SharedPreferences
import com.roamresilient.macdeck.store.Access
import com.roamresilient.macdeck.store.Trial
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Proxy

private fun days(count: Double) = (count * Access.DAY).toLong()

class AccessTest {
    @Test fun theUnlockLastsForever() {
        val access = Access(isUnlocked = true, trialUsed = days(4000.0), canBuy = true)
        assertTrue(access.isOpen)
        assertNull(access.copy(trialUsed = days(1.0)).daysLeft)
    }

    @Test fun aTestBuildNeverLocks() {
        assertTrue(Access(isTestBuild = true, trialUsed = days(4000.0), canBuy = true).isOpen)
    }

    @Test fun locksWhenTheTrialEnds() {
        assertTrue(Access(trialUsed = days(6.99), canBuy = true).isOpen)
        assertFalse(Access(trialUsed = days(7.0), canBuy = true).isOpen)
    }

    @Test fun waitsForTheTrialToBeStarted() {
        assertFalse(Access(canBuy = true).isOpen)
        assertTrue(Access(canBuy = true).canStartTrial)
        assertFalse(Access(trialUsed = days(8.0), canBuy = true).canStartTrial)
    }

    @Test fun daysLeftCountsToday() {
        assertEquals(7, Access(trialUsed = 0).daysLeft)
        assertEquals(1, Access(trialUsed = days(6.5)).daysLeft)
        assertNull(Access(trialUsed = days(7.0)).daysLeft)
    }

    @Test fun nobodyIsShutOutWithoutAWayToPay() {
        assertTrue(Access(trialUsed = days(30.0)).isOpen)
        assertTrue(Access().isOpen)
    }
}

class TrialTest {
    private val record = memory()
    private val trial = Trial(record, memory())
    private val start = days(20_000.0)

    @Test fun startsOnce() {
        assertNull(trial.used)
        trial.check(start, 0)
        assertNull(trial.used)
        trial.start(start, 0)
        trial.check(start + days(3.0), days(3.0))
        trial.start(start + days(3.0), days(3.0))
        assertEquals(days(3.0), trial.used)
    }

    @Test fun aWoundBackClockDoesNotStopIt() {
        trial.start(start, days(1.0))
        trial.check(start + days(2.0), days(3.0))
        trial.check(start - days(5.0), days(4.0))
        assertEquals(days(3.0), trial.used)
        // The device started again, and has been on for half a day.
        trial.check(start - days(5.0), days(0.5))
        assertEquals(days(3.5), trial.used)
    }

    @Test fun startingInTheFutureDoesNotLast() {
        trial.start(start + days(9000.0), 0)
        trial.check(start, days(7.0))
        assertEquals(days(7.0), trial.used)
    }

    @Test fun aClockThatWasWrongForAMomentCostsNothing() {
        trial.start(start, 0)
        trial.check(0, 1000)
        trial.check(start + days(1.0), 2000)
        assertEquals(days(1.0), trial.used)
    }

    @Test fun followsAReinstallToAnotherDevice() {
        trial.start(start, days(1.0))
        val restored = Trial(record, memory())
        restored.check(start + days(2.0), days(90.0))
        assertEquals(days(2.0), restored.used)
    }
}

/** Preferences that only live as long as the test. */
private fun memory(): SharedPreferences {
    val values = mutableMapOf<String, Any?>()
    lateinit var editor: SharedPreferences.Editor
    fun <T> fake(type: Class<T>, answer: (String, List<Any?>) -> Any?): T =
        type.cast(Proxy.newProxyInstance(type.classLoader, arrayOf(type)) { _, method, arguments -> answer(method.name, arguments?.toList().orEmpty()) })!!
    editor = fake(SharedPreferences.Editor::class.java) { name, arguments ->
        if (name.startsWith("put")) values[arguments[0] as String] = arguments[1]
        if (name == "apply") null else editor
    }
    return fake(SharedPreferences::class.java) { name, arguments ->
        when (name) {
            "contains" -> arguments[0] in values
            "edit" -> editor
            else -> values[arguments[0]] ?: arguments[1]
        }
    }
}
