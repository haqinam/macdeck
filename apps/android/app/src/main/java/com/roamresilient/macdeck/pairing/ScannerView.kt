package com.roamresilient.macdeck.pairing

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.view.HapticFeedbackConstants
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.compose.LifecycleStartEffect
import com.roamresilient.macdeck.app.LocalSession
import com.roamresilient.macdeck.design.Glass
import com.roamresilient.macdeck.design.GlassButton
import com.roamresilient.macdeck.design.Pressable
import com.roamresilient.macdeck.design.glass

/** Finds the code on the Mac's screen with the camera. */
@Composable
internal fun ScannerView(onClose: () -> Unit, onType: () -> Unit, onFailed: () -> Unit, onFound: (String) -> Unit) {
    val context = LocalContext.current
    val view = LocalView.current
    val haptics = LocalSession.current.preferences.haptics
    fun isGranted() = context.checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED
    /** Null until the person has answered the camera question. */
    var isAllowed by remember { mutableStateOf(if (isGranted()) true else null) }
    var isShowing by remember { mutableStateOf(false) }

    val question = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { isAllowed = it }
    LaunchedEffect(Unit) { if (isAllowed == null) question.launch(Manifest.permission.CAMERA) }
    LifecycleStartEffect(Unit) {
        // They may be back from allowing it in Settings.
        if (isGranted()) isAllowed = true
        isShowing = true
        onStopOrDispose { isShowing = false }
    }
    BackHandler(onBack = onClose)

    ScannerScene(
        isAllowed = isAllowed,
        onClose = onClose,
        onType = onType,
        onOpenSettings = {
            val settings = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null))
            runCatching { context.startActivity(settings) }
        },
    ) {
        if (isShowing) {
            AndroidView(
                factory = {
                    CodeCameraView(it, onFailed = onFailed, onFound = { text ->
                        if (haptics) {
                            view.performHapticFeedback(if (Build.VERSION.SDK_INT >= 30) HapticFeedbackConstants.CONFIRM else HapticFeedbackConstants.CONTEXT_CLICK)
                        }
                        onFound(text)
                    })
                },
                modifier = Modifier.fillMaxSize(),
                onRelease = CodeCameraView::stop,
            )
        }
    }
}

@Composable
internal fun ScannerScene(isAllowed: Boolean?, onClose: () -> Unit, onType: () -> Unit, onOpenSettings: () -> Unit, camera: @Composable () -> Unit) {
    Box(
        Modifier
            .fillMaxSize()
            .background(Color.Black)
            .pointerInput(Unit) { detectTapGestures {} }
            .semantics { paneTitle = "Scan Code" },
        contentAlignment = Alignment.Center,
    ) {
        if (isAllowed == true) {
            camera()
            val frame = RoundedCornerShape(36.dp)
            Box(Modifier.size(236.dp).border(3.dp, Color.White.copy(alpha = 0.85f), frame))
        }
        BoxWithConstraints(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing).padding(16.dp)) {
            // On its side, a phone has no room below the frame.
            val corner = if (maxHeight < 440.dp) Alignment.BottomEnd else Alignment.BottomCenter
            if (isAllowed == true) {
                Pressable(onType, "Enter Address Instead", Modifier.align(corner).padding(bottom = 12.dp), haptic = true) {
                    Text(
                        "Enter Address Instead",
                        Modifier.glass(CircleShape, Glass.SMOKED).padding(horizontal = 24.dp, vertical = 15.dp),
                        style = MaterialTheme.typography.labelLarge,
                    )
                }
            } else if (isAllowed == false) {
                Column(Modifier.align(Alignment.Center).widthIn(max = 340.dp), Arrangement.spacedBy(14.dp), Alignment.CenterHorizontally) {
                    Text("Camera is off for MacDeck", style = MaterialTheme.typography.titleLarge, textAlign = TextAlign.Center)
                    Text(
                        "Turn it on in Settings, under Permissions, or enter the address instead.",
                        color = Color.White.copy(alpha = 0.78f),
                        textAlign = TextAlign.Center,
                    )
                    GlassButton("Open Settings", onOpenSettings, Modifier.padding(top = 10.dp))
                    GlassButton("Enter Address Instead", onType, isMain = false)
                }
            }
            Pressable(onClose, "Close", Modifier.align(Alignment.TopStart).size(48.dp), haptic = true) {
                Box(Modifier.size(48.dp).glass(CircleShape, Glass.SMOKED), contentAlignment = Alignment.Center) {
                    Icon(Icons.Rounded.Close, null, Modifier.size(23.dp), tint = Color.White)
                }
            }
        }
    }
}
