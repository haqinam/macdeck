package com.roamresilient.macdeck.stage

import androidx.compose.ui.geometry.Rect

/**
 * Divides the window between the Mac's screen and the controls. All sizes are in dp.
 *
 * One rule covers every device: if the controls fit beside the picture they get their own
 * surface, and otherwise they float over it. A half-folded screen always divides at the fold.
 */
data class StagePlan(val style: Style, val screen: Rect, val deck: Rect) {
    enum class Style { LAPTOP, BOOK, STACKED, IMMERSIVE }

    /** Which keyboard is showing: Android's own, or the full Mac keyboard drawn on the deck. */
    enum class Keyboard { NONE, SYSTEM, MAC }

    /** Parts of the window covered by the system: status bar, camera, gesture bar, keyboard. */
    data class Insets(val left: Float = 0f, val top: Float = 0f, val right: Float = 0f, val bottom: Float = 0f)

    companion object {
        const val MINIMUM_DECK = 230f
        const val CREASE = 52f

        fun make(width: Float, height: Float, insets: Insets, fold: Rect?, pictureAspect: Float, keyboard: Keyboard): StagePlan {
            if (fold != null && keyboard != Keyboard.SYSTEM) {
                return if (fold.width > fold.height) {
                    StagePlan(Style.LAPTOP, Rect(0f, 0f, width, maxOf(fold.top, 0f)), Rect(0f, fold.bottom, width, maxOf(height, fold.bottom)))
                } else {
                    StagePlan(Style.BOOK, Rect(0f, 0f, maxOf(fold.left, 0f), height), Rect(fold.right, 0f, maxOf(width, fold.right), height))
                }
            }

            val left = insets.left
            val right = maxOf(width - insets.right, left)
            val pictureHeight = (right - left) / maxOf(pictureAspect, 0.2f)

            if (keyboard == Keyboard.SYSTEM) {
                // The system keyboard is the deck. Only the crease stays, riding on top of it.
                val bottom = height - insets.bottom
                val screenHeight = maxOf(minOf(pictureHeight, bottom - insets.top - CREASE), 0f)
                return StagePlan(Style.STACKED, Rect(left, insets.top, right, insets.top + screenHeight), Rect(0f, bottom - CREASE, width, bottom))
            }
            if (keyboard == Keyboard.MAC) {
                val top = height - minOf(330f, height * 0.46f) - insets.bottom
                return StagePlan(Style.STACKED, Rect(left, insets.top, right, maxOf(top, insets.top)), Rect(0f, top, width, height))
            }
            if (height - insets.top - pictureHeight >= MINIMUM_DECK + insets.bottom) {
                val split = insets.top + pictureHeight
                return StagePlan(Style.STACKED, Rect(left, insets.top, right, split), Rect(0f, split, width, height))
            }
            return StagePlan(Style.IMMERSIVE, Rect(0f, 0f, width, height), Rect.Zero)
        }
    }
}
