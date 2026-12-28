package com.roamresilient.macdeck.app

import android.app.Application
import android.content.Context
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.roamresilient.macdeck.alerts.AlertService
import com.roamresilient.macdeck.deck.FileBrowser
import com.roamresilient.macdeck.link.LiveSession
import com.roamresilient.macdeck.link.MacSession
import com.roamresilient.macdeck.link.Preferences
import com.roamresilient.macdeck.stage.StageControls
import com.roamresilient.macdeck.store.PlayStore

/** Everything that outlives a change of shape, and the rules for coming and going. */
class AppModel(app: Application) : AndroidViewModel(app) {
    val preferences = Preferences(app.getSharedPreferences("preferences", Context.MODE_PRIVATE))
    val session: MacSession = LiveSession(app, viewModelScope, preferences)
    val controls = StageControls()
    val files = FileBrowser(app, viewModelScope, session)
    val store = PlayStore(app)
    private var isVisible = false
    val lock = AppLock(isLocked = preferences.requiresUnlock) { if (isVisible) session.becomeActive() }

    /** The app can be seen. Beside another app it stays connected, even while that one has the keyboard. */
    fun show() {
        if (isVisible) return
        isVisible = true
        AlertService.isAppVisible.value = true
        store.checkTime()
        store.load()
        if (!lock.isLocked) session.becomeActive()
    }

    fun hide() {
        isVisible = false
        AlertService.isAppVisible.value = false
        session.resignActive()
        lock.leave()
        // Scanning the Mac's code leaves the app too, and there's nothing to protect yet.
        if (preferences.requiresUnlock && session.isPaired) lock.lock()
    }

    override fun onCleared() = store.close()
}

val MacSession.isPaired get() = phase != MacSession.Phase.Unpaired && phase != MacSession.Phase.Rejected
