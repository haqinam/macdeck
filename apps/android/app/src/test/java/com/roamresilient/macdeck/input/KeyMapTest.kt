package com.roamresilient.macdeck.input

import android.view.KeyEvent
import com.roamresilient.macdeck.input.KeyMap.Stroke
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class KeyMapTest {
    @Test fun pressesReturnAndTab() {
        assertEquals(listOf(Stroke.Text("a👩‍👧é")), KeyMap.strokes("a👩‍👧é"))
        assertEquals(listOf(Stroke.Key("Enter")), KeyMap.strokes("\n"))
        assertEquals(
            listOf(Stroke.Text("one"), Stroke.Key("Enter"), Stroke.Key("Tab"), Stroke.Text("two")),
            KeyMap.strokes("one\r\n\ttwo"),
        )
        assertEquals(listOf(Stroke.Key("Enter"), Stroke.Key("Enter")), KeyMap.strokes("\n\n"))
        assertEquals(emptyList<Stroke>(), KeyMap.strokes(""))
    }

    @Test fun capsLockShiftsLettersOnly() {
        assertEquals(setOf(Modifier.SHIFT), KeyMap.modifiers("KeyA", emptySet(), capsLock = true))
        assertEquals(emptySet<Modifier>(), KeyMap.modifiers("Digit1", emptySet(), capsLock = true))
        assertEquals(setOf(Modifier.CMD), KeyMap.modifiers("KeyC", setOf(Modifier.CMD), capsLock = true))
    }

    @Test fun namesKeysByWhereTheyAre() {
        assertEquals("KeyA", KeyMap.forKey(KeyEvent.KEYCODE_A, 0))
        // The key marked A on a French keyboard is where Q is on a US one.
        assertEquals("KeyQ", KeyMap.forKey(KeyEvent.KEYCODE_A, 16))
        assertEquals("Semicolon", KeyMap.forKey(KeyEvent.KEYCODE_M, 39))
        assertEquals("ArrowUp", KeyMap.forKey(KeyEvent.KEYCODE_DPAD_UP, 103))
        assertEquals("Backslash", KeyMap.forKey(KeyEvent.KEYCODE_BACKSLASH, 43))
    }

    @Test fun leavesThisDevicesKeysAlone() {
        for (key in listOf(KeyEvent.KEYCODE_BACK, KeyEvent.KEYCODE_HOME, KeyEvent.KEYCODE_VOLUME_UP, KeyEvent.KEYCODE_POWER)) {
            assertNull(KeyMap.forKey(key, 0))
        }
        assertEquals("Escape", KeyMap.forKey(KeyEvent.KEYCODE_ESCAPE, 1))
    }
}
