package com.roamresilient.macdeck.store

/** Whether MacDeck is open to use: free for a few days, then until it's unlocked. */
data class Access(
    /** The person's own builds come with everything, so a test build never costs anyone their way into their Mac. */
    val isTestBuild: Boolean = false,
    val isUnlocked: Boolean = false,
    /** Null until the trial is started. */
    val trialUsed: Long? = null,
    /** False until Google Play has answered, and while it can't offer the unlock. */
    val canBuy: Boolean = false,
) {
    private val trialLeft get() = trialUsed?.let { TRIAL_DAYS * DAY - it }?.takeIf { it > 0 }

    /** Never shuts someone out of their Mac with no way to pay. */
    val isOpen get() = isTestBuild || isUnlocked || trialLeft != null || !canBuy

    /** Counts today, so the last day reads as 1. Null when no trial is running. */
    val daysLeft: Int?
        get() = if (isTestBuild || isUnlocked) null else trialLeft?.let { ((it + DAY - 1) / DAY).toInt() }

    val canStartTrial get() = canBuy && !isTestBuild && !isUnlocked && trialUsed == null

    companion object {
        const val TRIAL_DAYS = 3
        const val DAY = 86_400_000L
    }
}
