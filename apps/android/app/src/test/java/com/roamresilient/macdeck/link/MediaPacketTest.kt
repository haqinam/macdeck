package com.roamresilient.macdeck.link

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class MediaPacketTest {
    private fun bytes(vararg values: Int) = ByteArray(values.size) { values[it].toByte() }

    @Test fun readsTheHeader() {
        val packet = MediaPacket.read(bytes(2, 3, 0, 0, 0x0A, 0x00, 0x06, 0x40, 0, 0, 1, 2, 0, 0, 0, 0, 0xAA))!!
        assertEquals(MediaPacket.Kind.H264, packet.kind)
        assertTrue(packet.isKeyframe)
        assertEquals(2560, packet.width)
        assertEquals(1600, packet.height)
        assertEquals(258L, packet.sequence)
        assertEquals(1, packet.size)
        assertEquals(0xAA.toByte(), packet.bytes[packet.offset])
    }

    @Test fun knowsEveryKind() {
        val kinds = (1..4).map { MediaPacket.read(ByteArray(20).also { bytes -> bytes[0] = it.toByte() })!!.kind }
        assertEquals(listOf(MediaPacket.Kind.JPEG, MediaPacket.Kind.H264, MediaPacket.Kind.AUDIO, MediaPacket.Kind.HEVC), kinds)
    }

    @Test fun rejectsShortOrUnknownPackets() {
        assertNull(MediaPacket.read(bytes(1, 2, 3)))
        assertNull(MediaPacket.read(ByteArray(20) { 9 }))
        assertNull(MediaPacket.read(ByteArray(20)))
        assertNull(MediaPacket.read(ByteArray(20) { -1 }))
    }

    @Test fun knowsParameterSetsFromPictures() {
        assertTrue(AnnexB.isParameterSet(0x67, isHEVC = false))
        assertFalse(AnnexB.isParameterSet(0x65, isHEVC = false))
        // VPS, SPS and PPS, then a keyframe.
        assertTrue(listOf(0x40, 0x42, 0x44).all { AnnexB.isParameterSet(it, isHEVC = true) })
        assertFalse(AnnexB.isParameterSet(0x26, isHEVC = true))
    }

    @Test fun findsParameterSets() {
        val stream = bytes(0, 0, 0, 1, 0x67, 1, 2, 0, 0, 0, 1, 0x68, 3, 0, 0, 0, 1, 0x65, 0, 0, 3, 1, 9)
        val sets = AnnexB.parameterSets(stream, 0, isHEVC = false)!!
        assertEquals(2, sets.size)
        assertArrayEquals(bytes(0, 0, 0, 1, 0x67, 1, 2), sets[0])
        assertArrayEquals(bytes(0, 0, 0, 1, 0x68, 3), sets[1])
        assertNull(AnnexB.parameterSets(stream.copyOfRange(7, stream.size), 0, isHEVC = false))
        assertNull(AnnexB.parameterSets(bytes(0, 0, 0, 1), 0, isHEVC = false))
    }

    @Test fun findsHEVCParameterSetsPastTheHeader() {
        val stream = bytes(0, 0, 0, 1, 0x40, 1, 0, 0, 0, 1, 0x42, 1, 0, 0, 0, 1, 0x44, 1, 0, 0, 0, 1, 0x26, 1, 7)
        val sets = AnnexB.parameterSets(ByteArray(MediaPacket.HEADER) + stream, MediaPacket.HEADER, isHEVC = true)!!
        assertEquals(listOf(0x40, 0x42, 0x44), sets.map { it[4].toInt() })
        assertTrue(sets.all { it.size == 6 })
    }
}
