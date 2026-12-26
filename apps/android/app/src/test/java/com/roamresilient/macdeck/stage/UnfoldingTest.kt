package com.roamresilient.macdeck.stage

import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class UnfoldingTest {
    private fun Unfolding.run(seconds: Float, angle: (Float) -> Float? = { null }) {
        var time = 0f
        while (time < seconds) {
            angle(time)?.let(::follow)
            advance(1 / 120f)
            time += 1 / 120f
        }
    }

    @Test fun finishesByItselfWithoutAHinge() {
        val unfolding = Unfolding()
        assertFalse(unfolding.isRunning)
        unfolding.begin()
        assertEquals(0f, unfolding.openness, 0f)
        unfolding.run(1.6f)
        assertFalse(unfolding.isRunning)
    }

    @Test fun waitsForTheHandOnTheHinge() {
        val unfolding = Unfolding()
        unfolding.begin()
        // Opening slowly: 70 to 110 degrees over two seconds.
        unfolding.run(2f) { 70 + it * 20 }
        assertTrue(unfolding.openness in 0.25f..0.45f)
        // Holding it half open is a way to use it, so it opens up there too.
        unfolding.run(1.5f) { 110f }
        assertFalse(unfolding.isRunning)
    }

    @Test fun neverClosesAgain() {
        val unfolding = Unfolding()
        unfolding.begin()
        unfolding.run(0.6f) { 80 + it * 120 }
        val reached = unfolding.openness
        unfolding.run(0.1f) { 100 - it * 100 }
        assertTrue(unfolding.openness >= reached)
    }

    @Test fun thePictureEndsExactlyInPlace() {
        val place = Rect(0f, 100f, 800f, 600f)
        assertEquals(place, place.rising(1f, Size(800f, 900f)))
        assertTrue(place.rising(0f, Size(800f, 900f)).width < 720f)
    }
}
