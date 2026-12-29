package com.roamresilient.macdeck.app

import android.Manifest
import android.os.Build
import android.view.HapticFeedbackConstants
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.ExperimentalAnimationApi
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.clearAndSetSemantics
import com.roamresilient.macdeck.alerts.AlertService
import com.roamresilient.macdeck.design.dawn
import com.roamresilient.macdeck.design.reducesMotion
import com.roamresilient.macdeck.link.MacSession
import com.roamresilient.macdeck.pairing.WelcomeView
import com.roamresilient.macdeck.stage.LocalUnfolding
import com.roamresilient.macdeck.stage.StageView
import com.roamresilient.macdeck.stage.UnfoldReveal
import com.roamresilient.macdeck.stage.crease
import com.roamresilient.macdeck.stage.rememberUnfolding
import com.roamresilient.macdeck.store.UnlockView

@Composable
fun RootView(isLocked: Boolean, onUnlock: () -> Unit) {
    val session = LocalSession.current
    val store = LocalStore.current
    // Trying the sample is free, however long it takes.
    val isShut = !store.isOpen && !session.isSample

    LaunchedEffect(session.phase == MacSession.Phase.Live) {
        if (session.phase != MacSession.Phase.Live) return@LaunchedEffect
        // In time to decide, and not in the middle of something.
        if (store.daysLeft == 1 && !session.isSample) session.show("Last day of your trial. Unlock in Settings.", seconds = 6.0)
    }

    KeepAlerts(isShut)

    val view = LocalView.current
    val unfolding = rememberUnfolding(onOpen = {
        // The click of the phone opening all the way.
        if (session.preferences.haptics) view.performHapticFeedback(HapticFeedbackConstants.CONTEXT_CLICK)
    })
    CompositionLocalProvider(LocalUnfolding provides unfolding) {
        Box(Modifier.fillMaxSize().background(Color.Black)) {
            Screens(isLocked, isShut, onUnlock)
            val glow = session.glow.takeUnless { colors -> colors.all { it == Color.Black } } ?: dawn
            UnfoldReveal(unfolding, crease(evenFlat = true), glow)
        }
    }
}

/** Starts and stops waiting for the Mac's questions in the background, and asks Android for permission the first time. */
@Composable
private fun KeepAlerts(isShut: Boolean) {
    val session = LocalSession.current
    val context = LocalContext.current
    val wants = session.preferences.wantsAlerts && session.isPaired && !session.isSample && !isShut
    val isLive = session.phase == MacSession.Phase.Live
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { AlertService.set(context, it) }
    LaunchedEffect(wants, isLive) {
        when {
            !wants -> AlertService.set(context, false)
            // Once the Mac is there, so the question makes sense. Android itself stops asking after two refusals.
            !isLive -> Unit
            AlertService.mayNotify(context) -> AlertService.set(context, true)
            Build.VERSION.SDK_INT >= 33 -> ask.launch(Manifest.permission.POST_NOTIFICATIONS)
        }
    }
}

@OptIn(ExperimentalAnimationApi::class)
@Composable
private fun Screens(isLocked: Boolean, isShut: Boolean, onUnlock: () -> Unit) {
    val session = LocalSession.current
    val still = reducesMotion()
    if (isLocked) {
        LockedView(onUnlock)
    } else {
        AnimatedContent(
            targetState = session.isPaired,
            transitionSpec = {
                val away = if (still) 1f else 1.04f
                (fadeIn(tween(600)) + scaleIn(tween(600), initialScale = if (targetState) 1f else away)) togetherWith
                    (fadeOut(tween(600)) + scaleOut(tween(600), targetScale = if (targetState) away else 1f))
            },
            label = "stage",
        ) { isPaired ->
            if (isPaired) Stage(isShut) else WelcomeView()
        }
    }
}

@Composable
private fun Stage(isShut: Boolean) = Box(Modifier.fillMaxSize()) {
    val focus = LocalFocusManager.current
    LaunchedEffect(isShut) { if (isShut) focus.clearFocus(force = true) }
    Box(
        // TalkBack can press a button without touching it, and so can a keyboard.
        if (isShut) Modifier.onPreviewKeyEvent { it.key !in systemKeys }.clearAndSetSemantics {} else Modifier
    ) { StageView(isShut) }
    AnimatedVisibility(isShut, enter = fadeIn(tween(300)), exit = fadeOut(tween(300))) {
        // The Mac stays visible behind it, so it's clear that it is connected. Listening for touches keeps them from it.
        UnlockView(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.72f)).pointerInput(Unit) {})
    }
}

private val systemKeys = setOf(Key.Back, Key.VolumeUp, Key.VolumeDown, Key.VolumeMute)
