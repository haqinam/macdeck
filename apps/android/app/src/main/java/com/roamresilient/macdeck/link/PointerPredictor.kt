package com.roamresilient.macdeck.link

/** A point or a movement, normalized to the Mac's display: 0 to 1 on both axes. */
data class Vec(val x: Double, val y: Double) {
    operator fun plus(other: Vec) = Vec(x + other.x, y + other.y)
}

/**
 * Moves the pointer the instant the finger moves, then agrees with the Mac once it answers.
 *
 * Every input is numbered. The Mac reports a position along with the last input it had applied,
 * so inputs still on their way are replayed on top of the reported position.
 */
class PointerPredictor {
    private class Input(val number: Int, val point: Vec, val isMove: Boolean)

    var position = Vec(0.5, 0.5)
        private set
    private val pending = ArrayDeque<Input>()
    private var lastNumber = 0

    fun moveBy(delta: Vec): Int = record(delta, isMove = true)

    fun placeAt(point: Vec): Int = record(point, isMove = false)

    fun confirm(reported: Vec, through: Int) {
        while (pending.isNotEmpty() && pending.first().number <= through) pending.removeFirst()
        position = pending.fold(reported) { at, input -> apply(input, at) }
    }

    /** Forgets inputs that were lost with the old connection. */
    fun reset() {
        pending.clear()
        lastNumber = 0
    }

    private fun record(point: Vec, isMove: Boolean): Int {
        val input = Input(++lastNumber, point, isMove)
        pending.addLast(input)
        if (pending.size > 600) repeat(300) { pending.removeFirst() }
        position = apply(input, position)
        return lastNumber
    }

    private fun apply(input: Input, at: Vec): Vec {
        val next = if (input.isMove) at + input.point else input.point
        return Vec(next.x.coerceIn(0.0, 1.0), next.y.coerceIn(0.0, 1.0))
    }
}
