package com.roamresilient.macdeck.stage

import androidx.compose.ui.geometry.Rect
import com.roamresilient.macdeck.stage.StagePlan.Insets
import com.roamresilient.macdeck.stage.StagePlan.Keyboard
import com.roamresilient.macdeck.stage.StagePlan.Style
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class StagePlanTest {
    private fun plan(
        width: Float, height: Float, fold: Rect? = null, top: Float = 0f, bottom: Float = 0f, keyboard: Keyboard = Keyboard.NONE,
    ) = StagePlan.make(width, height, Insets(top = top, bottom = bottom), fold, 1.54f, keyboard)

    // The hinge crosses the long side, so a laptop is the inner display in portrait and a book is landscape.
    private val tableFold = Rect(0f, 455.5f, 669f, 495.5f)
    private val bookFold = Rect(455.5f, 0f, 495.5f, 669f)

    @Test fun halfFoldedOnATableIsALaptop() {
        val plan = plan(669f, 951f, tableFold)
        assertEquals(Style.LAPTOP, plan.style)
        assertEquals(tableFold.top, plan.screen.bottom)
        assertEquals(tableFold.bottom, plan.deck.top)
        assertEquals(951f, plan.deck.bottom)
        assertEquals(tableFold.center.y, plan.light.center.y)
    }

    // Most folding glass has no hinge to see, so its fold is a line.
    @Test fun aFoldWithNoThicknessStillDivides() {
        val laptop = plan(748f, 841f, Rect(0f, 420f, 748f, 420f))
        assertEquals(Style.LAPTOP, laptop.style)
        assertEquals(420f, laptop.screen.bottom)
        assertEquals(420f, laptop.deck.top)
        assertEquals(420f, laptop.light.center.y)
        val book = plan(841f, 748f, Rect(420f, 0f, 420f, 748f))
        assertEquals(Style.BOOK, book.style)
        assertEquals(420f, book.screen.right)
        assertEquals(420f, book.deck.left)
    }

    @Test fun aLaptopHasRoomForAKeyboardAndATrackpad() {
        assertTrue(StagePlan.fitsMacKeyboard(669f, 951f, tableFold))
        val space = plan(669f, 951f, tableFold, bottom = 34f, keyboard = Keyboard.MAC).deck.height - StagePlan.CREASE - 34
        assertTrue(space - StagePlan.keyboardHeight(space) - StagePlan.GAP >= StagePlan.SHORTEST_PAD)
    }

    @Test fun aBookKeepsItsPagesAboveTheKeyboard() {
        val plan = plan(951f, 669f, bookFold, bottom = 300f, keyboard = Keyboard.SYSTEM)
        assertEquals(Style.BOOK, plan.style)
        assertEquals(bookFold.left, plan.screen.right)
        assertEquals(369f, plan.deck.bottom)
    }

    @Test fun aSmallLaptopKeepsTheStripAboveTheKeyboard() {
        val plan = plan(412f, 900f, Rect(0f, 450f, 412f, 450f), bottom = 420f, keyboard = Keyboard.SYSTEM)
        assertEquals(Style.LAPTOP, plan.style)
        assertEquals(480f, plan.deck.bottom)
        assertEquals(StagePlan.CREASE, plan.deck.height)
        assertEquals(plan.deck.top, plan.screen.bottom)
    }

    @Test fun shortWindowsUseTheSystemKeyboard() {
        for ((width, height) in listOf(678f to 466f, 874f to 402f, 900f to 500f, 402f to 874f)) {
            assertFalse(StagePlan.fitsMacKeyboard(width, height, null))
        }
        for ((width, height) in listOf(951f to 669f, 669f to 951f, 1133f to 744f, 1366f to 1024f)) {
            assertTrue(StagePlan.fitsMacKeyboard(width, height, null))
        }
        assertFalse(StagePlan.fitsMacKeyboard(951f, 669f, bookFold))
    }

    @Test fun halfFoldedInTheHandIsABook() {
        val plan = plan(951f, 669f, bookFold)
        assertEquals(Style.BOOK, plan.style)
        assertEquals(bookFold.left, plan.screen.right)
        assertEquals(bookFold.right, plan.deck.left)
        assertEquals(bookFold.center.x, plan.light.center.x)
    }

    @Test fun openAndFlatIsAllScreen() {
        assertEquals(Style.IMMERSIVE, plan(951f, 669f).style)
        assertEquals(Style.IMMERSIVE, plan(1366f, 1024f).style)
        assertEquals(Style.IMMERSIVE, plan(915f, 412f).style)
    }

    @Test fun tallWindowsKeepTheControlsBelow() {
        for ((width, height) in listOf(466f to 678f, 402f to 874f, 360f to 780f, 1024f to 1366f, 669f to 951f)) {
            val plan = plan(width, height, top = 40f, bottom = 30f)
            assertEquals(Style.STACKED, plan.style)
            assertTrue(plan.deck.height >= StagePlan.MINIMUM_DECK)
            assertTrue(plan.screen.bottom <= plan.deck.top)
        }
    }

    @Test fun macKeyboardTakesTheLowerPartOfAFlatScreen() {
        val plan = plan(951f, 669f, bottom = 20f, keyboard = Keyboard.MAC)
        assertEquals(Style.STACKED, plan.style)
        assertEquals(669f, plan.deck.bottom)
        assertEquals(plan.deck.top, plan.screen.bottom)
    }

    @Test fun keyboardNeverCoversTheCrease() {
        val plan = plan(402f, 874f, top = 59f, bottom = 336f, keyboard = Keyboard.SYSTEM)
        assertEquals(874f - 336f, plan.deck.bottom)
        assertTrue(plan.screen.bottom <= plan.deck.top)
    }

    @Test fun aTallPhoneKeepsATrackpadAboveTheKeyboard() {
        val plan = plan(402f, 874f, top = 59f, bottom = 336f, keyboard = Keyboard.SYSTEM)
        assertTrue(plan.deck.height >= StagePlan.CREASE + StagePlan.GAP + StagePlan.SHORTEST_PAD)
    }

    @Test fun aShortPhoneGivesThePictureWhatTheKeyboardLeaves() {
        val plan = plan(874f, 402f, bottom = 209f, keyboard = Keyboard.SYSTEM)
        assertEquals(StagePlan.CREASE, plan.deck.height)
        assertEquals(plan.deck.top, plan.screen.height)
    }

    // A small foldable with its camera in the top right corner, and the whole column below it kept clear.
    private fun closed(camera: Rect, aspect: Float = 1.54f) =
        StagePlan.filling(466f, 678f, Insets(top = 84f, right = 84f, bottom = 20f), listOf(camera), null, aspect, Keyboard.NONE)

    @Test fun thePictureFillsTheWidthBelowACornerCamera() {
        val camera = Rect(382f, 0f, 466f, 84f)
        val plan = closed(camera)
        assertEquals(Style.STACKED, plan.style)
        assertEquals(466f, plan.screen.width)
        assertEquals(84f, plan.screen.top)
        assertTrue(plan.deck.height >= StagePlan.MINIMUM_DECK)
        assertEquals(Insets(top = 84f, bottom = 20f), plan.deckInsets(Insets(top = 84f, right = 84f, bottom = 20f), listOf(camera)))
    }

    @Test fun thePictureStaysClearOfACameraBesideIt() {
        assertEquals(382f, closed(Rect(382f, 200f, 466f, 284f)).screen.width)
    }

    @Test fun aTallPictureStaysNarrowerToKeepTheTrackpad() {
        val plan = closed(Rect(382f, 0f, 466f, 84f), aspect = 1.25f)
        assertEquals(Style.STACKED, plan.style)
        assertEquals(382f, plan.screen.width)
    }

    @Test fun onlyAnUncountedCameraPushesThePictureDown() {
        val corner = listOf(Rect(780f, 0f, 820f, 60f))
        assertEquals(60f, Insets().clearing(corner, width = 841f).top)
        // The side is already clear, so there's nothing to move away from.
        assertEquals(0f, Insets(right = 70f).clearing(corner, width = 841f).top)
        assertEquals(0f, Insets().clearing(listOf(Rect(0f, 180f, 40f, 220f)), width = 915f).top)
    }
}
