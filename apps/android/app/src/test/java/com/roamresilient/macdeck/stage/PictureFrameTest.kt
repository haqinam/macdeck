package com.roamresilient.macdeck.stage

import com.roamresilient.macdeck.link.Vec
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PictureFrameTest {
    private val frame = PictureFrame()

    private fun place(width: Float, height: Float, zoom: Float = 1f, fill: Float = 0f, pointer: Vec = Vec(0.5, 0.5)) =
        frame.place(width, height, 1600f, 1000f, zoom, fill, pointer)

    @Test fun theWholePictureSitsInTheMiddle() {
        place(1000f, 500f)
        assertEquals(800f, frame.width)
        assertEquals(100f, frame.left)
        assertEquals(0f, frame.top)
        assertEquals(Vec(0.5, 0.5), frame.pointAt(500f, 250f))
        assertNull(frame.pointAt(50f, 250f))
    }

    @Test fun zoomedItHoldsStillUntilThePointerNearsAnEdge() {
        place(800f, 500f, zoom = 4f)
        val start = frame.left
        place(800f, 500f, zoom = 4f, pointer = Vec(0.55, 0.5))
        assertEquals(start, frame.left)
        place(800f, 500f, zoom = 4f, pointer = Vec(0.7, 0.5))
        assertTrue(frame.left < start)
        val x = frame.left + 0.7f * frame.width
        assertTrue(x in 0f..800f)
    }

    @Test fun zoomedItNeverShowsPastItsEdges() {
        for (corner in listOf(Vec(0.0, 0.0), Vec(1.0, 1.0))) {
            place(800f, 500f, zoom = 6f, pointer = corner)
            assertTrue(frame.left <= 0.01f && frame.top <= 0.01f)
            assertTrue(frame.left + frame.width >= 799.9f && frame.top + frame.height >= 499.9f)
        }
    }

    @Test fun aShortSpaceIsFilledAcross() {
        place(1000f, 200f, fill = 1f, pointer = Vec(0.5, 0.0))
        assertEquals(1000f, frame.width, 0.01f)
        assertEquals(0f, frame.top, 0.01f)
        place(1000f, 200f, fill = 1f, pointer = Vec(0.5, 1.0))
        assertEquals(200f, frame.top + frame.height, 0.01f)
    }
}

class HingeLightTest {
    @Test fun rises() {
        val light = HingeLight()
        light.follow(20f, isPartlyOpen = true)
        assertEquals(0f, light.lift)
        light.follow(55f, isPartlyOpen = true)
        assertEquals(0.5f, light.lift, 0.001f)
        light.follow(90f, isPartlyOpen = true)
        assertEquals(1f, light.lift)
        light.follow(30f, isPartlyOpen = false)
        assertEquals(1f, light.lift)
    }
}
