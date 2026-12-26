package com.roamresilient.macdeck.input

/** The keys that are down on an attached keyboard, so that none is ever left down on the Mac. */
class HeldKeys(private val send: (code: String, isDown: Boolean, modifiers: Set<Modifier>) -> Unit) {
    private val held = LinkedHashSet<String>()

    /** Android repeats the newest key by itself. Modifiers don't repeat. */
    fun down(code: String, modifiers: Set<Modifier>, isRepeat: Boolean) {
        if (isRepeat && (code !in held || KeyMap.isModifier(code))) return
        held.add(code)
        send(code, true, modifiers)
    }

    fun up(code: String, modifiers: Set<Modifier>) {
        if (held.remove(code)) send(code, false, modifiers)
        // A letter's release can go missing while ⌘ is down, so ⌘ coming up ends its shortcut's keys too.
        if (code.startsWith("Meta")) release { !KeyMap.isModifier(it) }
    }

    fun releaseAll() = release { true }

    private fun release(which: (String) -> Boolean) {
        for (code in held.filter(which)) {
            held.remove(code)
            send(code, false, emptySet())
        }
    }
}
