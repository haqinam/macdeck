package com.roamresilient.macdeck.alerts

import android.Manifest
import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.Network
import android.net.Uri
import android.os.Build
import android.os.IBinder
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import com.roamresilient.macdeck.MainActivity
import com.roamresilient.macdeck.R
import com.roamresilient.macdeck.link.DialogNews
import com.roamresilient.macdeck.link.DialogOutcome
import com.roamresilient.macdeck.link.MacDialog
import com.roamresilient.macdeck.link.MacFinder
import com.roamresilient.macdeck.link.MacStore
import com.roamresilient.macdeck.link.SavedMac
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.time.Duration.Companion.seconds

/**
 * Waits for questions on the Mac's screen while MacDeck is closed, and answers them from the notification.
 *
 * It holds one quiet request open to the Mac over Tailscale, so nothing passes through anyone else's servers.
 * Android asks for a small standing notification in return.
 */
class AlertService : Service() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val news = MutableStateFlow<List<MacDialog>>(emptyList())
    private val networkCame = Channel<Unit>(Channel.CONFLATED)
    private val store by lazy { MacStore(applicationContext) }
    private val manager by lazy { getSystemService(NotificationManager::class.java) }
    private var waiting: Job? = null
    private val shown = mutableSetOf<String>()

    private val watcher = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(network: Network) {
            networkCame.trySend(Unit)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        makeChannels(manager)
        getSystemService(ConnectivityManager::class.java).registerDefaultNetworkCallback(watcher)
        // While MacDeck is open, the question is already on the screen in front of them.
        scope.launch { combine(news, isAppVisible) { dialogs, visible -> if (visible) emptyList() else dialogs }.collect(::show) }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            val type = if (Build.VERSION.SDK_INT >= 29) ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE else 0
            ServiceCompat.startForeground(this, STANDING, standingNotification(), type)
        } catch (error: RuntimeException) {
            // Android decides when an app may start one of these. MacDeck tries again when it's next open.
            Log.w(TAG, "Not allowed to wait in the background", error)
            stopSelf()
            return START_NOT_STICKY
        }
        if (waiting?.isActive != true) waiting = scope.launch { keepWaiting() }
        if (intent?.action == ANSWER) answer(intent)
        return START_STICKY
    }

    override fun onDestroy() {
        getSystemService(ConnectivityManager::class.java).unregisterNetworkCallback(watcher)
        scope.cancel()
        shown.forEach { manager.cancel(it, QUESTION) }
        super.onDestroy()
    }

    // MARK: - Waiting

    private suspend fun keepWaiting() {
        var address: String? = null
        var alerts = emptyList<String>()
        var failures = 0
        while (true) {
            // Read each time, because the app may have paired with another Mac.
            val mac = store.load()
            if (mac == null && !store.isPaired) return stopSelf()
            val target = address ?: mac?.let { MacFinder.firstToAnswer(it.candidates)?.first }
            val answer = if (mac != null && target != null) MacFinder.waitForDialogs(mac, target, alerts) else null
            when (answer?.first) {
                200 -> {
                    address = target
                    failures = 0
                    val latest = DialogNews.read(answer.second)
                    alerts = latest?.alerts.orEmpty()
                    news.value = latest?.toShow.orEmpty()
                    if (latest == null) rest(30)
                }
                // Not paired anymore, or a MacDeck from before there were alerts.
                401, 404 -> return stopSelf()
                423 -> {
                    alerts = emptyList()
                    news.value = emptyList()
                    rest(30)
                }
                else -> {
                    address = null
                    failures += 1
                    rest(minOf(300, 3 shl minOf(failures, 7)))
                }
            }
        }
    }

    /** Coming back online is worth another try right away. */
    private suspend fun rest(seconds: Int) {
        while (networkCame.tryReceive().isSuccess) Unit
        withTimeoutOrNull(seconds.seconds) { networkCame.receive() }
    }

    // MARK: - Showing

    private fun show(dialogs: List<MacDialog>) {
        val ids = dialogs.map { it.id }.toSet()
        (shown - ids).forEach { manager.cancel(it, QUESTION) }
        shown.retainAll(ids)
        dialogs.filter { shown.add(it.id) }.forEach { manager.notify(it.id, QUESTION, question(it)) }
    }

    private fun question(dialog: MacDialog): Notification {
        val builder = NotificationCompat.Builder(this, QUESTIONS)
            .setSmallIcon(R.drawable.ic_alert)
            .setContentTitle(dialog.title)
            .setContentText(dialog.detail.ifEmpty { "Your Mac is waiting for an answer" })
            .setStyle(NotificationCompat.BigTextStyle().bigText(dialog.detail.ifEmpty { "Your Mac is waiting for an answer" }))
            .setContentIntent(opensApp())
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setOnlyAlertOnce(true)
        if (dialog.isYesOrNo) {
            builder.addAction(action(dialog, allow = true)).addAction(action(dialog, allow = false))
        }
        return builder.build()
    }

    /** Yes gives an app access, so it takes the owner's fingerprint, face or screen lock. No is always safe. */
    private fun action(dialog: MacDialog, allow: Boolean): NotificationCompat.Action {
        val intent = Intent(this, AlertService::class.java)
            .setAction(ANSWER)
            // Makes each button's intent its own. Extras alone don't.
            .setData(Uri.parse("macdeck:${dialog.id}/$allow"))
            .putExtra(ID, dialog.id)
            .putExtra(ALLOW, allow)
            .putExtra(QUESTION_TEXT, dialog.title)
        val pending = PendingIntent.getForegroundService(this, 0, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        return NotificationCompat.Action.Builder(0, if (allow) "Allow" else "Don't allow", pending).setAuthenticationRequired(allow).build()
    }

    private fun standingNotification() = NotificationCompat.Builder(this, STANDBY)
        .setSmallIcon(R.drawable.ic_alert)
        .setContentTitle("Ready for questions from your Mac")
        .setContentIntent(opensApp())
        .setPriority(NotificationCompat.PRIORITY_MIN)
        .setOngoing(true)
        .build()

    private fun opensApp() =
        PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_IMMUTABLE)

    // MARK: - Answering

    private fun answer(intent: Intent) {
        val id = intent.getStringExtra(ID) ?: return
        val allow = intent.getBooleanExtra(ALLOW, false)
        val question = intent.getStringExtra(QUESTION_TEXT).orEmpty()
        // Before Android 12 the system doesn't check this itself.
        if (allow && Build.VERSION.SDK_INT < 31 && getSystemService(KeyguardManager::class.java).isDeviceLocked) {
            report(id, "Unlock your phone first, then tap Allow.", question)
            return
        }
        manager.cancel(id, QUESTION)
        scope.launch {
            val outcome = store.load()?.let { send(it, id, allow) } ?: DialogOutcome.NOT_PAIRED
            // The notification is gone once a button is pressed, so silence would look like success.
            outcome.problem?.let { report(id, it, question) }
        }
    }

    private suspend fun send(mac: SavedMac, id: String, allow: Boolean): DialogOutcome {
        val address = withTimeoutOrNull(14.seconds) {
            var found = MacFinder.firstToAnswer(mac.candidates)?.first
            while (found == null) {
                kotlinx.coroutines.delay(1.seconds)
                found = MacFinder.firstToAnswer(mac.candidates)?.first
            }
            found
        } ?: return DialogOutcome.UNREACHABLE
        return DialogOutcome.of(MacFinder.answerDialog(mac, address, id, allow))
    }

    private fun report(id: String, problem: String, question: String) = manager.notify(
        "problem.$id", QUESTION,
        NotificationCompat.Builder(this, QUESTIONS)
            .setSmallIcon(R.drawable.ic_alert)
            .setContentTitle(problem)
            .setContentText(question)
            .setContentIntent(opensApp())
            .setAutoCancel(true)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .build(),
    )

    companion object {
        private const val TAG = "MacDeckAlerts"
        private const val ANSWER = "com.roamresilient.macdeck.ANSWER"
        private const val ID = "id"
        private const val ALLOW = "allow"
        private const val QUESTION_TEXT = "question"
        private const val QUESTIONS = "questions"
        private const val STANDBY = "standby"
        private const val STANDING = 1
        private const val QUESTION = 2

        val isAppVisible = MutableStateFlow(false)

        fun mayNotify(context: Context) =
            Build.VERSION.SDK_INT < 33 ||
                ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED

        /** Remembered, so the phone can go on waiting after a restart without MacDeck being opened. */
        fun set(context: Context, isOn: Boolean) {
            context.getSharedPreferences("alerts", Context.MODE_PRIVATE).edit().putBoolean("on", isOn).apply()
            val intent = Intent(context, AlertService::class.java)
            if (isOn && mayNotify(context)) start(context, intent) else context.stopService(intent)
        }

        internal fun resume(context: Context) {
            val isOn = context.getSharedPreferences("alerts", Context.MODE_PRIVATE).getBoolean("on", false)
            if (isOn && mayNotify(context)) start(context, Intent(context, AlertService::class.java))
        }

        private fun start(context: Context, intent: Intent) {
            try {
                ContextCompat.startForegroundService(context, intent)
            } catch (error: IllegalStateException) {
                Log.w(TAG, "Not allowed to start now", error)
            }
        }

        private fun makeChannels(manager: NotificationManager) {
            manager.createNotificationChannel(
                NotificationChannel(QUESTIONS, "Questions from your Mac", NotificationManager.IMPORTANCE_HIGH)
                    .apply { description = "When an app on your Mac is stuck waiting for permission" },
            )
            manager.createNotificationChannel(
                NotificationChannel(STANDBY, "Waiting for questions", NotificationManager.IMPORTANCE_MIN)
                    .apply { setShowBadge(false) },
            )
        }
    }
}

/** Goes on waiting after the phone restarts or MacDeck is updated. */
class RestartReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED || intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) AlertService.resume(context)
    }
}
