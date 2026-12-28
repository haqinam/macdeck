package com.roamresilient.macdeck.stage

import android.view.View
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.roamresilient.macdeck.link.Vec

/** What is being written to the assistant. */
sealed interface AskPurpose {
    data object Request : AskPurpose
    data object Guidance : AskPurpose
    data class Answer(val ask: com.roamresilient.macdeck.link.AssistantStatus.Ask) : AskPurpose
}

/** What a touch surface controls besides the pointer. */
interface TouchPadTarget {
    /** The point on the Mac's display under a point in the pad, in pixels. Null when the pad isn't over the picture. */
    fun displayPoint(x: Float, y: Float, source: View): Vec?
    fun zoomBy(factor: Float)
}

/** What's open on the stage. */
class StageControls {
    enum class Tool { FILES, COMMANDS, REPLIES }

    private enum class Open { NOTHING, KEYBOARD, DECK, ASSISTANT }

    /** The keyboard, the controls and the assistant take turns in the same place. */
    private var open by mutableStateOf(Open.NOTHING)
    var typing: Boolean
        get() = open == Open.KEYBOARD
        set(value) = set(Open.KEYBOARD, value)
    var showsDeck: Boolean
        get() = open == Open.DECK
        set(value) = set(Open.DECK, value)
    var showsAssistant: Boolean
        get() = open == Open.ASSISTANT
        set(value) = set(Open.ASSISTANT, value)
    val showsPanel get() = showsDeck || showsAssistant
    var composing by mutableStateOf<AskPurpose?>(null)
    var showsSettings by mutableStateOf(false)
    /** The sheet that is open over the stage, if it's one of these. */
    var tool by mutableStateOf<Tool?>(null)
    val screen = ScreenController()

    private fun set(what: Open, isOpen: Boolean) {
        if (isOpen) open = what else if (open == what) open = Open.NOTHING
    }

    fun closeAll() {
        open = Open.NOTHING
        composing = null
        showsSettings = false
        tool = null
    }

    /** Shows the task there is, or asks for one. */
    fun toggleAssistant(hasTask: Boolean) {
        if (hasTask) showsAssistant = !showsAssistant else composing = AskPurpose.Request
    }
}
