package com.melodica.app

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Main Flutter activity for Melodica, registering platform channels for
 * Scoped Storage `MediaStore` access and runtime media permissions.
 */
class MainActivity : FlutterActivity() {
    private var mediaStorageChannel: MethodChannel? = null
    private var mediaStorageHandler: MediaStorageHandler? = null
    private var metadataChannel: MethodChannel? = null
    private var metadataHandler: MetadataHandler? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val handler = MediaStorageHandler(this)
        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            MediaStorageHandler.CHANNEL_NAME,
        )
        channel.setMethodCallHandler(handler)
        mediaStorageHandler = handler
        mediaStorageChannel = channel

        val metaHandler = MetadataHandler(this)
        val metaChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            MetadataHandler.CHANNEL_NAME,
        )
        metaChannel.setMethodCallHandler(metaHandler)
        metadataHandler = metaHandler
        metadataChannel = metaChannel
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        mediaStorageChannel?.setMethodCallHandler(null)
        mediaStorageChannel = null
        mediaStorageHandler?.dispose()
        mediaStorageHandler = null
        metadataChannel?.setMethodCallHandler(null)
        metadataChannel = null
        metadataHandler?.dispose()
        metadataHandler = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (mediaStorageHandler?.onRequestPermissionsResult(requestCode, permissions, grantResults) == true) {
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (mediaStorageHandler?.onActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }
}
