package com.roamresilient.macdeck.link

import org.junit.Assert.assertEquals
import org.junit.Test

class PointerPredictorTest {
    private val pointer = PointerPredictor()

    @Test fun movesAtOnce() {
        pointer.moveBy(Vec(0.1, -0.1))
        assertEquals(0.6, pointer.position.x, 1e-9)
        assertEquals(0.4, pointer.position.y, 1e-9)
    }

    @Test fun confirmationReplaysWhatTheMacHasNotSeen() {
        val first = pointer.moveBy(Vec(0.1, 0.0))
        pointer.moveBy(Vec(0.1, 0.0))
        pointer.confirm(Vec(0.61, 0.5), first)
        assertEquals(0.71, pointer.position.x, 1e-9)
    }

    @Test fun agreesWithTheMacWhenNothingIsInFlight() {
        val last = pointer.moveBy(Vec(0.3, 0.0))
        pointer.confirm(Vec(0.42, 0.9), last)
        assertEquals(Vec(0.42, 0.9), pointer.position)
    }

    @Test fun staysOnTheDisplay() {
        pointer.moveBy(Vec(5.0, -5.0))
        assertEquals(Vec(1.0, 0.0), pointer.position)
        // Clamping happens at each step, as on the Mac, so coming back starts from the edge.
        pointer.moveBy(Vec(-0.25, 0.0))
        assertEquals(0.75, pointer.position.x, 1e-9)
    }
}
