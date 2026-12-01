package com.melodica.app

import android.content.Context
import android.content.Intent
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * MethodChannel handler coordinating [DownloadForegroundService] and ongoing
 * Android notifications while direct-URL audio downloads are active.
 *
 * @param context Android context used to resolve the application context for
 * starting and stopping [DownloadForegroundService].
 */
class DownloadNotificationHandler(
    context: Context,
) : MethodChannel.MethodCallHandler {
    private val appContext = context.applicationContext
    private var channel: MethodChannel? = null

    /** Attaches [methodChannel] so [dispose] can clear its handler cleanly. */
    fun attach(methodChannel: MethodChannel) {
        channel = methodChannel
        methodChannel.setMethodCallHandler(this)
    }

    /** Dispatches incoming `com.melodica.app/download_notifications` calls. */
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "showProgress" -> {
                handleShowProgress(call)
                result.success(null)
            }
            "cancel" -> {
                stopServiceAndCancelNotification()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /**
     * Detaches the MethodChannel handler on engine teardown without stopping
     * [DownloadForegroundService].
     *
     * Foreground-service lifetime is driven from Dart download state via
     * `cancel` once no downloads remain active, bounded by the service idle
     * watchdog if the engine is torn down unexpectedly.
     */
    fun dispose() {
        channel?.setMethodCallHandler(null)
        channel = null
    }

    /**
     * Starts or updates [DownloadForegroundService], falling back to a standard
     * notification if foreground start is disallowed.
     */
    private fun handleShowProgress(call: MethodCall) {
        val activeCount = call.argument<Number>("activeCount")?.toInt() ?: 0
        if (activeCount <= 0) {
            stopServiceAndCancelNotification()
            return
        }

        val title = call.argument<String>("title")?.trim()?.takeIf { it.isNotEmpty() }
            ?: DownloadForegroundService.defaultTitleForCount(activeCount)
        val detail = call.argument<String>("detail")?.trim()?.takeIf { it.isNotEmpty() }
        val progressPercent = call.argument<Number>("progressPercent")?.toInt()?.coerceIn(0, 100)

        val serviceIntent = Intent(appContext, DownloadForegroundService::class.java).apply {
            action = DownloadForegroundService.ACTION_UPDATE
            putExtra(DownloadForegroundService.EXTRA_ACTIVE_COUNT, activeCount)
            putExtra(DownloadForegroundService.EXTRA_TITLE, title)
            putExtra(DownloadForegroundService.EXTRA_DETAIL, detail)
            putExtra(DownloadForegroundService.EXTRA_HAS_PROGRESS, progressPercent != null)
            if (progressPercent != null) {
                putExtra(DownloadForegroundService.EXTRA_PROGRESS_PERCENT, progressPercent)
            }
        }

        try {
            ContextCompat.startForegroundService(appContext, serviceIntent)
            return
        } catch (error: RuntimeException) {
            if (error !is IllegalStateException && error !is SecurityException) {
                throw error
            }
        }

        postFallbackNotification(
            title = title,
            detail = detail,
            progressPercent = progressPercent,
        )
    }

    /**
     * Posts a dismissible fallback notification with a bounded timeout when
     * starting a foreground service is not allowed.
     */
    private fun postFallbackNotification(
        title: String,
        detail: String?,
        progressPercent: Int?,
    ) {
        DownloadForegroundService.postFallbackNotification(
            context = appContext,
            title = title,
            detail = detail,
            progressPercent = progressPercent,
        )
    }

    /** Stops [DownloadForegroundService] and cancels all download notifications. */
    private fun stopServiceAndCancelNotification() {
        try {
            appContext.stopService(Intent(appContext, DownloadForegroundService::class.java))
        } catch (_: IllegalStateException) {
            // Ignore if the service is not running or cannot be stopped in current state.
        }

        DownloadForegroundService.cancelNotifications(appContext)
    }

    companion object {
        const val CHANNEL_NAME = "com.melodica.app/download_notifications"
    }
}
