package com.roamresilient.macdeck.store

/** The one-time unlock, and the free trial before it. All of it is Compose state. */
interface Store {
    val isOpen: Boolean
    /** Counts today, so the last day reads as 1. Null when no trial is running. */
    val daysLeft: Int?
    /** True in the person's own builds and once it has been bought. */
    val isUnlocked: Boolean
    val isTestBuild: Boolean
    val canStartTrial: Boolean
    /** What the unlock costs, as Google Play says it. Null while it can't be bought. */
    val price: String?
    val isLoading: Boolean
    val message: String?

    fun load()
    /** Called when the app is opened. A trial that ends while someone is using their Mac lasts until they next open MacDeck. */
    fun checkTime()
    fun startTrial()
    fun buy(activity: android.app.Activity)
    fun restore()
}
