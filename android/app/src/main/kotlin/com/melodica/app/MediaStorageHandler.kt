package com.melodica.app

import android.app.Activity
import android.content.Intent
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Thin MethodChannel router delegating Android runtime audio permission calls
 * to [AudioPermissionCoordinator] and Scoped Storage `MediaStore` operations
 * to [MediaStoreRepository].
 */
class MediaStorageHandler(activity: Activity) : MethodChannel.MethodCallHandler {
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val permissions = AudioPermissionCoordinator(activity)
    private val repository = MediaStoreRepository(activity, executor, mainHandler)

    /** Dispatches incoming Flutter `MethodChannel` calls. */
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "checkPermissionStatus" -> result.success(permissions.checkPermissionStatus())
            "requestPermission" -> permissions.requestPermission(result)
            "openAppPermissionSettings" -> result.success(permissions.openAppPermissionSettings())
            "scanWatchedFolder" -> handleScanWatchedFolder(result)
            "commitStagedFile" -> handleCommitStagedFile(call, result)
            "deleteFile" -> handleDeleteFile(call, result)
            else -> result.notImplemented()
        }
    }

    /**
     * Forwards permission grant results from [Activity.onRequestPermissionsResult]
     * to [AudioPermissionCoordinator].
     */
    fun onRequestPermissionsResult(
        requestCode: Int,
        permissionsList: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        return permissions.onRequestPermissionsResult(requestCode, permissionsList, grantResults)
    }

    /**
     * Forwards activity results (OS delete consent) from [Activity.onActivityResult]
     * to [MediaStoreRepository].
     */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        return repository.onActivityResult(requestCode, resultCode, data)
    }

    /**
     * Releases pending callbacks and shuts down the background executor to
     * prevent activity leaks when the Flutter engine detaches.
     */
    fun dispose() {
        permissions.dispose()
        repository.dispose()
        executor.shutdown()
    }

    /** Validates audio permission before scanning `Music/Melodica/`. */
    private fun handleScanWatchedFolder(result: MethodChannel.Result) {
        if (!permissions.hasAudioPermission()) {
            result.error("PERMISSION_DENIED", "Audio permission is required to scan Music/Melodica/.", null)
            return
        }
        repository.scanWatchedFolder(result)
    }

    /** Validates arguments before committing a staged download file. */
    private fun handleCommitStagedFile(call: MethodCall, result: MethodChannel.Result) {
        val stagingFilePath = call.argument<String>("stagingFilePath")
        val desiredFileName = call.argument<String>("desiredFileName")
        val mimeType = call.argument<String>("mimeType")

        if (stagingFilePath.isNullOrBlank() || desiredFileName.isNullOrBlank()) {
            result.error("INVALID_ARGS", "stagingFilePath and desiredFileName are required.", null)
            return
        }

        repository.commitStagedFile(stagingFilePath, desiredFileName, mimeType, result)
    }

    /** Extracts deletion identifiers and delegates to [MediaStoreRepository]. */
    private fun handleDeleteFile(call: MethodCall, result: MethodChannel.Result) {
        val mediaStoreId = call.argument<Number>("mediaStoreId")?.toLong()
        val contentUriString = call.argument<String>("contentUri")
        val filePath = call.argument<String>("filePath")
        repository.deleteFile(mediaStoreId, contentUriString, filePath, result)
    }

    companion object {
        const val CHANNEL_NAME = "com.melodica.app/media_storage"
    }
}
