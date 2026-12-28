package com.roamresilient.macdeck.link

/** What a command printed, for reading on a phone. */
object CommandText {
    /** More than anyone reads on a phone, and little enough to scroll smoothly. */
    private const val LIMIT = 40_000

    fun readable(output: MacRemote.Output): String {
        val parts = listOf(output.stdout, if (output.exitCode == 124) "" else output.stderr).map(::clean).filter { it.isNotEmpty() }
        val text = parts.joinToString("\n\n")
        return if (text.length > LIMIT) "…" + text.takeLast(LIMIT) else text
    }

    /** Null if it went well. */
    fun failure(output: MacRemote.Output): String? = when (output.exitCode) {
        0 -> null
        // The Mac ends a slow command with signal 15, or gives up on one that ignores that.
        15, 124, 143 -> "Stopped before it finished. Commands can take up to 20 seconds."
        else -> "Failed with code ${output.exitCode}"
    }

    private val terminalCodes = Regex("\u001B(\\[[0-?]*[ -/]*[@-~]|\\][^\u0007\u001B]*(\u0007|\u001B\\\\))")

    /** Takes out the codes that color text in a terminal. */
    private fun clean(text: String) = text.replace(terminalCodes, "").trim('\n', '\r')
}
