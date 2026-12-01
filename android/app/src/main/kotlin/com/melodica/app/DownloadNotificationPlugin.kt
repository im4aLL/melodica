package com.melodica.app

import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodChannel

/**
 * Engine-scoped [FlutterPlugin] registering the
 * `com.melodica.app/download_notifications` [MethodChannel] on the shared
 * [io.flutter.embedding.engine.FlutterEngine].
 *
 * Binding the channel to the engine lifecycle instead of [MainActivity] ensures
 * background download progress updates and completion cancellations continue to
 * reach Android after the activity is destroyed while the shared engine remains
 * alive.
 */
class DownloadNotificationPlugin : FlutterPlugin {
    private var handler: DownloadNotificationHandler? = null

    /** Registers [DownloadNotificationHandler] on the attached engine. */
    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val methodChannel = MethodChannel(
            binding.binaryMessenger,
            DownloadNotificationHandler.CHANNEL_NAME,
        )
        val notificationHandler = DownloadNotificationHandler(binding.applicationContext)
        notificationHandler.attach(methodChannel)
        handler = notificationHandler
    }

    /** Detaches the channel handler when the shared engine is torn down. */
    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        handler?.dispose()
        handler = null
    }
}
