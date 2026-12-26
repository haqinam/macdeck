package com.roamresilient.macdeck.link

/** What NOCA is doing on the Mac, as the Mac reports it. See `AssistantStatus` in `mac-agent/`. */
data class AssistantStatus(val places: List<Place>, val task: Task?) {
    data class Place(val id: String, val name: String, val isThisMac: Boolean)

    data class Step(val id: String, val title: String, val state: State) {
        enum class State { WAITING, WORKING, DONE, FAILED }
    }

    /** [kind] is set when it may be allowed for the rest of the task. */
    data class Action(val title: String, val detail: String, val kind: String?)

    data class Ask(val id: String, val question: String, val actions: List<Action>) {
        val isPermission get() = actions.isNotEmpty()

        /** What "for this task" would cover, or null when some of it has to be asked each time. */
        val lastingPermission: String?
            get() = when (actions.map { it.kind }.toSet()) {
                setOf("pointer") -> "clicks and typing"
                setOf("browser") -> "the web browser"
                setOf("pointer", "browser") -> "clicks, typing and the web browser"
                else -> null
            }
    }

    data class Task(
        val id: String,
        val request: String,
        val place: Place,
        val state: State,
        val steps: List<Step>,
        val doing: String,
        val ask: Ask?,
        val answer: String,
        val unmet: List<String>,
        val problem: String,
        val isLost: Boolean,
    ) {
        enum class State { STARTING, WORKING, ASKING, PAUSING, PAUSED, DONE, FAILED, STOPPED }

        val isOver get() = state == State.DONE || state == State.FAILED || state == State.STOPPED
        val isWorking get() = state == State.STARTING || state == State.WORKING
    }
}
