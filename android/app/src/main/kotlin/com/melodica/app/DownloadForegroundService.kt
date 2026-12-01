package com.melodica.app

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat

/**
 * Android `dataSync` foreground service keeping the app process prioritized
 * with an ongoing progress notification while direct-URL audio downloads are
 * active in the background.
 */
class DownloadForegroundService : Service() {
    private val watchdogHandler = Handler(Looper.getMainLooper())
    private val idleWatchdogRunnable = Runnable { stopForegroundAndSelf() }

    override fun onBind(intent: Intent?): IBinder? = null

    /** Promotes or updates the foreground notification, or stops when idle. */
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null) {
            stopForegroundAndSelf()
            return START_NOT_STICKY
        }

        val activeCount = intent.getIntExtra(EXTRA_ACTIVE_COUNT, 0)
        if (activeCount <= 0) {
            stopForegroundAndSelf()
            return START_NOT_STICKY
        }

        val title = intent.getStringExtra(EXTRA_TITLE)?.trim()?.takeIf { it.isNotEmpty() }
            ?: defaultTitleForCount(activeCount)
        val detail = intent.getStringExtra(EXTRA_DETAIL)?.trim()?.takeIf { it.isNotEmpty() }
        val progressPercent = if (intent.getBooleanExtra(EXTRA_HAS_PROGRESS, false)) {
            intent.getIntExtra(EXTRA_PROGRESS_PERCENT, 0).coerceIn(0, 100)
        } else {
            null
        }

        ensureNotificationChannel(applicationContext)
        val notification = buildNotification(
            context = applicationContext,
            title = title,
            detail = detail,
            progressPercent = progressPercent,
        )

        try {
            ServiceCompat.startForeground(
                this,
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
            )
            NotificationManagerCompat.from(applicationContext).cancel(FALLBACK_NOTIFICATION_ID)
            resetIdleWatchdog()
        } catch (_: SecurityException) {
            cancelIdleWatchdog()
            postFallbackNotification(
                context = applicationContext,
                title = title,
                detail = detail,
                progressPercent = progressPercent,
            )
            stopSelf(startId)
        } catch (_: IllegalStateException) {
            cancelIdleWatchdog()
            postFallbackNotification(
                context = applicationContext,
                title = title,
                detail = detail,
                progressPercent = progressPercent,
            )
            stopSelf(startId)
        }

        return START_NOT_STICKY
    }

    /** Stops foreground execution cleanly when API 35 `dataSync` time limits expire. */
    override fun onTimeout(startId: Int, fgsType: Int) {
        stopForegroundAndSelf()
    }

    /** Cleans up watchdog callbacks and foreground state when destroyed. */
    override fun onDestroy() {
        cancelIdleWatchdog()
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }

    /**
     * Schedules an idle stop if no progress update arrives within
     * [IDLE_WATCHDOG_TIMEOUT_MS].
     */
    private fun resetIdleWatchdog() {
        watchdogHandler.removeCallbacks(idleWatchdogRunnable)
        watchdogHandler.postDelayed(idleWatchdogRunnable, IDLE_WATCHDOG_TIMEOUT_MS)
    }

    /** Cancels any pending idle watchdog callback. */
    private fun cancelIdleWatchdog() {
        watchdogHandler.removeCallbacks(idleWatchdogRunnable)
    }

    /** Detaches foreground notification state, clears notifications, and stops. */
    private fun stopForegroundAndSelf() {
        cancelIdleWatchdog()
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        cancelNotifications(applicationContext)
        stopSelf()
    }

    companion object {
        const val ACTION_UPDATE = "com.melodica.app.action.UPDATE_DOWNLOAD_NOTIFICATION"
        const val EXTRA_ACTIVE_COUNT = "activeCount"
        const val EXTRA_TITLE = "title"
        const val EXTRA_DETAIL = "detail"
        const val EXTRA_HAS_PROGRESS = "hasProgress"
        const val EXTRA_PROGRESS_PERCENT = "progressPercent"

        const val NOTIFICATION_CHANNEL_ID = "melodica_downloads"
        const val NOTIFICATION_ID = 20415
        const val FALLBACK_NOTIFICATION_ID = 20417

        private const val TAG = "DownloadForegroundSvc"
        private const val NOTIFICATION_CHANNEL_NAME = "Downloads"
        private const val LAUNCH_REQUEST_CODE = 20416

        /**
         * Idle timeout before [DownloadForegroundService] stops itself if no
         * progress update arrives (60 seconds).
         *
         * Cross-language timing invariant: this 60 s watchdog must stay
         * strictly greater than Dart's `HttpAudioDownloader.stallTimeout`
         * (30 s), which in turn is strictly greater than Dart's
         * `DirectAudioDownloadManager.notificationThrottleInterval` /
         * `DownloadNotificationCoordinator.throttleInterval` (1 s).
         * Preserving `60 s watchdog > 30 s stall > 1 s sync` ensures healthy
         * transfers refresh the watchdog well before expiry while orphaned
         * services or fallback notifications are reaped promptly.
         */
        private const val IDLE_WATCHDOG_TIMEOUT_MS = 60_000L

        /** Returns the fallback notification title for [activeCount] transfers. */
        fun defaultTitleForCount(activeCount: Int): String {
            return if (activeCount == 1) {
                "Downloading audio"
            } else {
                "Downloading $activeCount tracks"
            }
        }

        /** Registers the low-importance Android Downloads notification channel. */
        fun ensureNotificationChannel(context: Context) {
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                ?: return
            if (manager.getNotificationChannel(NOTIFICATION_CHANNEL_ID) != null) {
                return
            }

            val channel = NotificationChannel(
                NOTIFICATION_CHANNEL_ID,
                NOTIFICATION_CHANNEL_NAME,
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "Shows progress while Melodica downloads audio files."
                setShowBadge(false)
            }

            manager.createNotificationChannel(channel)
        }

        /** Builds a silent download progress notification. */
        fun buildNotification(
            context: Context,
            title: String,
            detail: String?,
            progressPercent: Int?,
            ongoing: Boolean = true,
            timeoutAfterMs: Long? = null,
        ): Notification {
            val builder = NotificationCompat.Builder(context, NOTIFICATION_CHANNEL_ID)
                .setSmallIcon(android.R.drawable.stat_sys_download)
                .setContentTitle(title)
                .setOngoing(ongoing)
                .setOnlyAlertOnce(true)
                .setSilent(true)
                .setCategory(NotificationCompat.CATEGORY_PROGRESS)
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .setContentIntent(createLaunchPendingIntent(context))

            if (timeoutAfterMs != null && timeoutAfterMs > 0L) {
                builder.setTimeoutAfter(timeoutAfterMs)
            }

            if (detail != null) {
                builder.setContentText(detail)
            }

            if (progressPercent != null) {
                builder.setProgress(100, progressPercent.coerceIn(0, 100), false)
            } else {
                builder.setProgress(0, 0, true)
            }

            return builder.build()
        }

        /** Returns `true` when Melodica is allowed to post notifications. */
        fun canPostNotifications(context: Context): Boolean {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                val granted = ContextCompat.checkSelfPermission(
                    context,
                    Manifest.permission.POST_NOTIFICATIONS,
                ) == PackageManager.PERMISSION_GRANTED
                if (!granted) {
                    return false
                }
            }

            return NotificationManagerCompat.from(context).areNotificationsEnabled()
        }

        /**
         * Posts a dismissible fallback progress notification directly via
         * [NotificationManagerCompat] under [FALLBACK_NOTIFICATION_ID] with a
         * bounded [IDLE_WATCHDOG_TIMEOUT_MS] lifetime when foreground promotion
         * fails or is disallowed and notifications are permitted. Returns
         * `true` when posted.
         */
        fun postFallbackNotification(
            context: Context,
            title: String,
            detail: String?,
            progressPercent: Int?,
        ): Boolean {
            if (!canPostNotifications(context)) {
                Log.w(TAG, "Skipped fallback download notification because notifications are not permitted.")
                return false
            }

            ensureNotificationChannel(context)
            val notification = buildNotification(
                context = context,
                title = title,
                detail = detail,
                progressPercent = progressPercent,
                ongoing = false,
                timeoutAfterMs = IDLE_WATCHDOG_TIMEOUT_MS,
            )

            return try {
                NotificationManagerCompat.from(context).notify(
                    FALLBACK_NOTIFICATION_ID,
                    notification,
                )
                true
            } catch (error: SecurityException) {
                Log.w(TAG, "Failed to post fallback download notification.", error)
                false
            }
        }

        /** Cancels both the foreground and fallback download notifications. */
        fun cancelNotifications(context: Context) {
            val manager = NotificationManagerCompat.from(context)
            manager.cancel(NOTIFICATION_ID)
            manager.cancel(FALLBACK_NOTIFICATION_ID)
        }

        /** Builds an immutable launch intent that returns the user to Melodica. */
        private fun createLaunchPendingIntent(context: Context): PendingIntent? {
            val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
                ?.apply {
                    flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                }
                ?: return null

            return PendingIntent.getActivity(
                context,
                LAUNCH_REQUEST_CODE,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
    }
}
