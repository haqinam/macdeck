package com.roamresilient.macdeck.store

import androidx.activity.compose.LocalActivity
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.ContentPaste
import androidx.compose.material.icons.rounded.GridView
import androidx.compose.material.icons.rounded.LaptopMac
import androidx.compose.material.icons.rounded.VolumeUp
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.roamresilient.macdeck.app.LocalStore
import com.roamresilient.macdeck.app.SheetBody
import com.roamresilient.macdeck.design.FoldMark
import com.roamresilient.macdeck.design.GlassButton
import com.roamresilient.macdeck.design.GlassSheet
import com.roamresilient.macdeck.design.Pressable

/** What the unlock adds, what it costs, and how to try it first. */
@Composable
fun UnlockView(modifier: Modifier = Modifier) {
    val store = LocalStore.current
    LaunchedEffect(Unit) { store.load() }
    BoxWithConstraints(modifier.windowInsetsPadding(WindowInsets.safeDrawing), contentAlignment = Alignment.Center) {
        // The price and buttons don't scroll, so they always show.
        if (maxWidth > maxHeight * 1.15f) {
            Row(Modifier.widthIn(max = 880.dp).fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
                Pitch(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(24.dp))
                Offers(Modifier.weight(1f).padding(24.dp))
            }
        } else {
            Column(Modifier.widthIn(max = 428.dp).fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally) {
                Column(Modifier.weight(1f), Arrangement.Center) { Pitch(Modifier.verticalScroll(rememberScrollState()).padding(24.dp)) }
                Offers(Modifier.padding(start = 24.dp, end = 24.dp, top = 12.dp, bottom = 12.dp))
            }
        }
    }
}

/** The same offer from Settings, during the trial. It closes itself once there's nothing left to ask. */
@Composable
fun UnlockSheet(onDismiss: () -> Unit) {
    val store = LocalStore.current
    LaunchedEffect(Unit) { store.load() }
    LaunchedEffect(store.isUnlocked) { if (store.isUnlocked) onDismiss() }
    GlassSheet("", onDismiss) {
        SheetBody(28.dp) {
            Pitch(Modifier.fillMaxWidth())
            Offers(Modifier.fillMaxWidth())
        }
    }
}

@Composable
private fun Pitch(modifier: Modifier) {
    val store = LocalStore.current
    Column(modifier, Arrangement.spacedBy(24.dp), Alignment.CenterHorizontally) {
        FoldMark(1f, Modifier.size(104.dp, 76.dp))
        Column(verticalArrangement = Arrangement.spacedBy(8.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Text(
                if (store.canStartTrial) "Your Mac is ready" else "Unlock MacDeck",
                Modifier.semantics { heading() },
                style = MaterialTheme.typography.headlineMedium,
                textAlign = TextAlign.Center,
            )
            Text(summary(store), color = Color.White.copy(alpha = 0.85f), textAlign = TextAlign.Center)
        }
        Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Extra("Your Mac's screen, trackpad and keyboard", Icons.Rounded.LaptopMac)
            Extra("Apps, windows, volume and playback", Icons.Rounded.GridView)
            Extra("Ask Your Mac", Icons.Rounded.AutoAwesome)
            Extra("Your Mac's sound, played here", Icons.Rounded.VolumeUp)
            Extra("Copy and paste between devices", Icons.Rounded.ContentPaste)
        }
    }
}

private fun summary(store: Store): String {
    val left = store.daysLeft
    return when {
        left == 1 -> "This is the last day of your trial."
        left != null -> "Your trial has $left days left."
        store.canStartTrial -> "Use everything free for ${Access.TRIAL_DAYS} days."
        store.isOpen -> "Pay once and keep it."
        else -> "Your trial is over. Pay once and keep MacDeck."
    }
}

@Composable
private fun Extra(title: String, icon: ImageVector) {
    Row(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        Icon(icon, null, Modifier.size(24.dp))
        Text(title)
    }
}

@Composable
private fun Offers(modifier: Modifier) {
    val store = LocalStore.current
    val activity = LocalActivity.current
    val quiet = Color.White.copy(alpha = 0.62f)
    val small = MaterialTheme.typography.bodySmall
    val buy = { activity?.let(store::buy) ?: Unit }
    val price = store.price

    Column(modifier, Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) {
        store.message?.let {
            Text(
                it, Modifier.semantics { liveRegion = LiveRegionMode.Polite },
                color = Color(0xFFFFB454), style = MaterialTheme.typography.bodyMedium, textAlign = TextAlign.Center,
            )
        }
        if (price == null) {
            if (!store.isLoading && store.message == null) Text("Google Play isn't answering right now.", color = quiet, textAlign = TextAlign.Center)
            GlassButton("Try Again", store::load, Modifier.fillMaxWidth(), isBusy = store.isLoading)
        } else {
            if (store.canStartTrial) GlassButton("Start ${Access.TRIAL_DAYS}-Day Trial", store::startTrial, Modifier.fillMaxWidth())
            GlassButton("Unlock for $price", buy, Modifier.fillMaxWidth(), isMain = !store.canStartTrial)
        }
        val once = "One payment, no subscription. It covers your Android devices."
        Text(
            if (store.canStartTrial) "The trial never charges you. When it ends, MacDeck locks until you unlock it. $once" else once,
            Modifier.padding(top = 4.dp), color = quiet, style = small, textAlign = TextAlign.Center,
        )
        Pressable(store::restore, "Restore Purchases", Modifier.heightIn(min = 44.dp)) {
            Text("Restore Purchases", Modifier.padding(horizontal = 16.dp), style = small)
        }
    }
}
