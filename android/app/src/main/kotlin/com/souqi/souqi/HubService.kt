package com.souqi.souqi

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.ServiceCompat

/**
 * Keeps the Hub reachable with the screen off (app 1.4, docs/sync-design.md
 * §3.6): a foreground service with a permanent notification
 * ("Souqi Hub · 3 devices" — every text comes from Dart, in the app's
 * language), a Wi-Fi lock and a partial wake lock.
 *
 * It serves nothing itself. The sockets belong to the Dart engine, which
 * lives in the activity's process; this service only keeps Android from
 * putting that process to sleep. So it must never outlive the engine: a
 * notification promising a Hub that is not there would be a lie. It stops
 * when the Dart side says so, when the engine goes ([SyncChannel.dispose]),
 * when the app is swiped away from the recent apps ([onTaskRemoved]) — and
 * it is START_NOT_STICKY, so Android never brings it back on its own.
 *
 * Type "connectedDevice": talking to other devices over a network
 * connection. It has no daily time limit ("dataSync" stops after 6 hours a
 * day since Android 15), and Android 14+ allows it because the manifest
 * declares CHANGE_WIFI_MULTICAST_STATE.
 *
 * Started with startService, never startForegroundService: the Hub is
 * turned on from the app's own screen, and a foreground-service promise
 * Android then refuses (a start from the background, a vendor's rule) would
 * crash the app instead of coming back as an error.
 */
class HubService : Service() {
    private var wifiLock: WifiManager.WifiLock? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var channelName: String = ""

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val title = intent?.getStringExtra(EXTRA_TITLE)
        if (title == null) {
            // Brought back without its intent: there is no Hub to speak for.
            answerStarts("started without a title")
            stopSelf()
            return START_NOT_STICKY
        }
        val text = intent.getStringExtra(EXTRA_TEXT) ?: ""
        channelName = intent.getStringExtra(EXTRA_CHANNEL_NAME)?.takeIf { it.isNotBlank() } ?: title
        try {
            ServiceCompat.startForeground(
                this,
                NOTIFICATION_ID,
                notification(title, text),
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
                } else {
                    0
                },
            )
        } catch (e: RuntimeException) {
            // Android 12+: not allowed from the background. Android 14+: the
            // type's conditions are not met. A vendor's own refusal.
            answerStarts(e.toString())
            stopSelf()
            return START_NOT_STICKY
        }
        running = this
        acquireLocks()
        answerStarts(null)
        return START_NOT_STICKY
    }

    /**
     * Swiped away from the recent apps: the activity and its engine are
     * gone, and with them the Hub.
     */
    override fun onTaskRemoved(rootIntent: Intent?) {
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        if (running === this) running = null
        releaseLocks()
        try {
            ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        } catch (_: RuntimeException) {
        }
        super.onDestroy()
    }

    /** A new title and text on the notification that is already there. */
    @SuppressLint("MissingPermission")
    private fun show(title: String, text: String) {
        try {
            // Without the notification permission (Android 13+) nothing is
            // shown and nothing is thrown; the service runs all the same.
            NotificationManagerCompat.from(this).notify(NOTIFICATION_ID, notification(title, text))
        } catch (_: RuntimeException) {
        }
    }

    private fun notification(title: String, text: String): Notification {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            // Low importance: no sound, no heads-up — it is there all day.
            val channel = NotificationChannel(CHANNEL_ID, channelName, NotificationManager.IMPORTANCE_LOW)
            channel.setShowBadge(false)
            getSystemService(NotificationManager::class.java)?.createNotificationChannel(channel)
        }
        // Tapping it opens the app, as the report's notification does.
        val open = PendingIntent.getActivity(
            this,
            REQUEST_OPEN,
            Intent(this, MainActivity::class.java)
                .setAction("com.souqi.souqi.HUB")
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_launcher_monochrome)
            .setContentTitle(title)
            .setContentIntent(open)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            // Shown at once: Android 12+ otherwise waits ten seconds.
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
        if (text.isNotEmpty()) builder.setContentText(text)
        return builder.build()
    }

    /**
     * The partial wake lock keeps the processor answering the other
     * devices with the screen off; the Wi-Fi lock keeps the radio out of
     * power saving where Android still honours it. Both are let go in
     * [onDestroy].
     *
     * WIFI_MODE_FULL_HIGH_PERF on every version: it is the mode that holds
     * with the screen off. Android 14+ turns it into the low-latency mode,
     * which only acts while the screen is on — there the Wi-Fi may doze
     * between packets (slower answers, still connected), and asking for
     * low-latency ourselves would change nothing.
     */
    @SuppressLint("WakelockTimeout")
    private fun acquireLocks() {
        if (wakeLock == null) {
            try {
                val power = getSystemService(Context.POWER_SERVICE) as? PowerManager
                wakeLock = power?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "souqi:hub")?.apply {
                    setReferenceCounted(false)
                    acquire()
                }
            } catch (_: RuntimeException) {
            }
        }
        if (wifiLock == null) {
            try {
                val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                @Suppress("DEPRECATION")
                wifiLock = wifi?.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "souqi:hub")?.apply {
                    setReferenceCounted(false)
                    acquire()
                }
            } catch (_: RuntimeException) {
            }
        }
    }

    private fun releaseLocks() {
        try {
            wifiLock?.let { if (it.isHeld) it.release() }
        } catch (_: RuntimeException) {
        }
        wifiLock = null
        try {
            wakeLock?.let { if (it.isHeld) it.release() }
        } catch (_: RuntimeException) {
        }
        wakeLock = null
    }

    companion object {
        private const val CHANNEL_ID = "souqi_hub"
        private const val NOTIFICATION_ID = 4820
        private const val REQUEST_OPEN = 10
        private const val EXTRA_TITLE = "title"
        private const val EXTRA_TEXT = "text"
        private const val EXTRA_CHANNEL_NAME = "channelName"

        /** How long a start may take before it is answered as failed. */
        private const val START_PATIENCE_MS = 10_000L

        private val main = Handler(Looper.getMainLooper())

        /** The service while it is in the foreground. Main thread only. */
        private var running: HubService? = null

        /** The starts that wait for [onStartCommand]. Main thread only. */
        private val waiting = ArrayList<(String?) -> Unit>()

        private fun answerStarts(problem: String?) {
            val answers = ArrayList(waiting)
            waiting.clear()
            for (answer in answers) answer(problem)
        }

        /**
         * Starts the service, or — when it runs already — only changes its
         * notification. [done] gets null once the notification is up, or
         * what went wrong. Call it from the main thread, with the app on
         * screen.
         */
        fun start(
            context: Context,
            title: String,
            text: String,
            channelName: String?,
            done: (String?) -> Unit,
        ) {
            val service = running
            if (service != null) {
                if (!channelName.isNullOrBlank()) service.channelName = channelName
                service.show(title, text)
                done(null)
                return
            }
            val intent = Intent(context, HubService::class.java)
                .putExtra(EXTRA_TITLE, title)
                .putExtra(EXTRA_TEXT, text)
                .putExtra(EXTRA_CHANNEL_NAME, channelName)
            try {
                context.startService(intent)
            } catch (e: RuntimeException) {
                // IllegalStateException: the app is in the background.
                done(e.toString())
                return
            }
            waiting.add(done)
            main.postDelayed({
                if (waiting.remove(done)) done("the service did not start")
            }, START_PATIENCE_MS)
        }

        /** False when the service is not running (nothing is started). */
        fun update(title: String, text: String): Boolean {
            val service = running ?: return false
            service.show(title, text)
            return true
        }

        /** Safe when it is not running. */
        fun stop(context: Context) {
            answerStarts("stopped before it started")
            try {
                context.stopService(Intent(context, HubService::class.java))
            } catch (_: RuntimeException) {
            }
        }
    }
}
