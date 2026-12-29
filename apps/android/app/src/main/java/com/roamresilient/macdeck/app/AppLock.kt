package com.roamresilient.macdeck.app

import android.annotation.TargetApi
import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.hardware.biometrics.BiometricManager.Authenticators
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.LockOpen
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.roamresilient.macdeck.design.FoldMark
import com.roamresilient.macdeck.design.GlassButton

/** Asks for a fingerprint, face or the screen lock before showing the Mac, when the person wants that. */
class AppLock(isLocked: Boolean, private val onUnlocked: () -> Unit) {
    var isLocked by mutableStateOf(isLocked)
        private set
    private var isAsking = false
    /** Asked once each time the app is opened. After that it's up to the person. */
    private var shouldAsk = true

    fun lock() {
        isLocked = true
    }

    fun leave() {
        // Before Android 11, asking for the PIN is a screen of its own, and coming back from it isn't opening the app.
        shouldAsk = !isAsking || Build.VERSION.SDK_INT >= Build.VERSION_CODES.R
    }

    fun arrive(activity: Activity, isRequired: Boolean, askPin: (Intent) -> Unit) {
        if (!isRequired) {
            if (isLocked) finish(true)
        } else if (shouldAsk) {
            unlock(activity, askPin)
        }
        shouldAsk = false
    }

    /** [askPin] opens a screen whose result goes to [finish]. */
    fun unlock(activity: Activity, askPin: (Intent) -> Unit) {
        if (!isLocked || isAsking) return
        val keyguard = activity.getSystemService(KeyguardManager::class.java)
        // With no screen lock there's nothing to ask for, and taking it off already took the PIN.
        if (!keyguard.isDeviceSecure) return finish(true)
        isAsking = true
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            // Android 9 can't offer the PIN beside a fingerprint. Its own screen takes both.
            @Suppress("DEPRECATION")
            askPin(keyguard.createConfirmDeviceCredentialIntent(TITLE, REASON))
        } else {
            ask(activity)
        }
    }

    fun finish(isAllowed: Boolean) {
        isAsking = false
        if (!isAllowed) return
        isLocked = false
        onUnlocked()
    }

    @TargetApi(Build.VERSION_CODES.Q)
    private fun ask(activity: Activity) {
        val prompt = BiometricPrompt.Builder(activity).setTitle(TITLE).setSubtitle(REASON)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            prompt.setAllowedAuthenticators(Authenticators.BIOMETRIC_WEAK or Authenticators.DEVICE_CREDENTIAL)
        } else {
            @Suppress("DEPRECATION")
            prompt.setDeviceCredentialAllowed(true)
        }
        // A finger that isn't recognized ends nothing. The prompt says so and waits for another.
        prompt.build().authenticate(CancellationSignal(), activity.mainExecutor, object : BiometricPrompt.AuthenticationCallback() {
            override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult?) = finish(true)
            override fun onAuthenticationError(code: Int, message: CharSequence?) = finish(false)
        })
    }

    private companion object {
        const val TITLE = "Unlock MacDeck"
        const val REASON = "Unlock control of your Mac"
    }
}

@Composable
fun LockedView(onUnlock: () -> Unit, modifier: Modifier = Modifier) {
    Column(modifier.fillMaxSize(), Arrangement.spacedBy(28.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) {
        FoldMark(0.35f, Modifier.size(96.dp, 72.dp))
        GlassButton("Unlock", onUnlock, Modifier.width(180.dp), isMain = false, icon = Icons.Rounded.LockOpen)
    }
}
