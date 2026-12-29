package com.roamresilient.macdeck.stage

import androidx.compose.ui.geometry.Rect

/**
 * Divides the window between the Mac's screen and the controls. All sizes are in dp.
 *
 * One rule covers every device: if the controls fit beside the picture they get their own
 * surface, and otherwise they float over it. A half-folded screen always divides at the fold.
 */
data class StagePlan(
    val style: Style,
    val screen: Rect,
    /** Where the controls go. Empty when they float. */
    val deck: Rect,
    /** The line of light between the two. It lies in the fold when there is one. */
    val light: Rect,
) {
    enum class Style { LAPTOP, BOOK, STACKED, IMMERSIVE }

    /** Which keyboard is showing: Android's own, or the full Mac keyboard drawn on the deck. */
    enum class Keyboard { NONE, SYSTEM, MAC }

    /** Parts of the window covered by the system: status bar, camera, gesture bar, keyboard. */
    data class Insets(val left: Float = 0f, val top: Float = 0f, val right: Float = 0f, val bottom: Float = 0f) {
        /** Grown to clear a camera in a top corner that the system didn't count. */
        fun clearing(cameras: List<Rect>, width: Float): Insets {
            // Anything taller is at the side, where moving down wouldn't help.
            val corners = cameras.filter { it.bottom <= 100 && it.right > left && it.left < width - right }
            return copy(top = maxOf(top, corners.maxOfOrNull { it.bottom } ?: 0f))
        }
    }

    /** Some foldables keep a whole column clear beside a camera. Below the camera, the controls can use it. */
    fun deckInsets(insets: Insets, cameras: List<Rect>): Insets =
        if (style != Style.STACKED || cameras.isEmpty() || cameras.any { it.overlaps(deck) }) insets else insets.copy(left = 0f, right = 0f)

    companion object {
        const val MINIMUM_DECK = 230f
        /** The strip of modifiers, with the room around it. */
        const val CREASE = 58f
        /** The shortest trackpad that's still useful next to a keyboard. */
        const val SHORTEST_PAD = 72f
        const val GAP = 8f

        fun make(width: Float, height: Float, insets: Insets, fold: Rect?, pictureAspect: Float, keyboard: Keyboard): StagePlan {
            // Everything below here is behind Android's keyboard.
            val floor = maxOf(height - if (keyboard == Keyboard.SYSTEM) insets.bottom else 0f, 0f)

            if (fold != null && fold.width > fold.height) {
                // Usually the fold itself. In a narrow window Android's keyboard can reach it, and the strip rides on top.
                val top = maxOf(minOf(fold.bottom, floor - CREASE), 0f)
                return StagePlan(
                    Style.LAPTOP,
                    screen = Rect(0f, 0f, width, maxOf(minOf(fold.top, top), 0f)),
                    deck = Rect(0f, top, width, maxOf(floor, top)),
                    light = line(minOf(fold.center.y, top + 3), width),
                )
            }
            if (fold != null) {
                return StagePlan(
                    Style.BOOK,
                    screen = Rect(0f, 0f, maxOf(fold.left, 0f), floor),
                    deck = Rect(fold.right, 0f, maxOf(width, fold.right), floor),
                    light = Rect(fold.center.x - 1, 40f, fold.center.x + 1, maxOf(floor - 40, 40f)),
                )
            }

            val left = insets.left
            val right = maxOf(width - insets.right, left)
            val pictureHeight = (right - left) / maxOf(pictureAspect, 0.2f)
            // What's left under the picture once it's as wide as it can be.
            val room = floor - insets.top - pictureHeight
            val needed = when (keyboard) {
                Keyboard.NONE -> MINIMUM_DECK + insets.bottom
                Keyboard.MAC -> minOf(330f, height * 0.46f) + insets.bottom
                // A little trackpad stays above the keyboard when it fits. Otherwise the picture gets the room.
                Keyboard.SYSTEM -> if (room >= CREASE + GAP + SHORTEST_PAD) room else CREASE
            }

            if (keyboard == Keyboard.NONE && room < needed) {
                val y = height - insets.bottom - 37
                return StagePlan(Style.IMMERSIVE, Rect(0f, 0f, width, height), Rect.Zero, Rect(width / 2 - 32, y, width / 2 + 32, y + 2))
            }
            val top = maxOf(floor - if (keyboard == Keyboard.SYSTEM) needed else maxOf(room, needed), 0f)
            return StagePlan(
                Style.STACKED,
                screen = Rect(left, insets.top, right, maxOf(top, insets.top)),
                deck = Rect(0f, top, width, floor),
                light = line(top + 3, width),
            )
        }

        /**
         * Some foldables keep a whole column clear beside a camera. The picture starts below the camera, so it can use
         * that column too, as long as a trackpad still fits under the wider picture.
         */
        fun filling(
            width: Float, height: Float, insets: Insets, cameras: List<Rect>, fold: Rect?, pictureAspect: Float, keyboard: Keyboard,
        ): StagePlan {
            val clear = make(width, height, insets, fold, pictureAspect, keyboard)
            if (clear.style != Style.STACKED || cameras.isEmpty() || cameras.any { it.bottom > insets.top }) return clear
            val wide = make(width, height, insets.copy(left = 0f, right = 0f), fold, pictureAspect, keyboard)
            return if (wide.style == Style.STACKED) wide else clear
        }

        /** The Mac keyboard needs room for fourteen keys across and five rows a finger can hit. Smaller than that, Android's own is better. */
        fun fitsMacKeyboard(width: Float, height: Float, fold: Rect?): Boolean = when {
            fold == null -> width >= 600 && minOf(330f, height * 0.46f) >= 290
            fold.width > fold.height -> width >= 600 && height - fold.bottom >= 290
            else -> width - fold.right >= 600
        }

        /** How much of the deck the Mac keyboard takes. It leaves a trackpad below it when both fit, like a laptop. */
        fun keyboardHeight(space: Float): Float {
            val shared = (space * 0.56f).coerceIn(230f, 320f)
            return if (space - shared - GAP >= SHORTEST_PAD) shared else maxOf(space, 0f)
        }

        private fun line(y: Float, width: Float) = Rect(40f, y - 1, maxOf(width - 40, 40f), y + 1)
    }
}
