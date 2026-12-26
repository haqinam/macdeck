package com.roamresilient.macdeck.link

/**
 * Knows whether the decoder has a picture to build on, and asks the Mac for a whole one when it doesn't.
 * [later] runs something on the same thread after some milliseconds.
 */
class KeyframeWait(private val later: (Long, () -> Unit) -> Unit) {
    var isWaiting = true
        private set
    private var request: (() -> Unit)? = null
    private var turn = 0

    /** The Mac starts every connection with a keyframe, so this only asks if it doesn't come. */
    fun begin(request: () -> Unit) {
        this.request = request
        start()
    }

    fun need() {
        if (!isWaiting) ask()
    }

    /** Waits for one that should be on its way, and only asks if it doesn't come. */
    fun hold() {
        if (!isWaiting) start()
    }

    fun ask() {
        request?.invoke()
        start()
    }

    fun arrived() {
        isWaiting = false
    }

    /** Waits without asking, while there is nowhere to show a picture. */
    fun pause() {
        isWaiting = true
        turn++
    }

    fun end() {
        request = null
        pause()
    }

    private fun start() {
        isWaiting = true
        remind(3_000, ++turn)
    }

    /** Each wait is longer, because on a slow link a keyframe may still be arriving. */
    private fun remind(delay: Long, number: Int) = later(delay) { again(delay, number) }

    private fun again(delay: Long, number: Int) {
        if (!isWaiting || number != turn) return
        request?.invoke()
        remind(minOf(delay * 2, 30_000), number)
    }
}
