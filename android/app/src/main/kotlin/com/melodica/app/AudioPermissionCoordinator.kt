package com.melodica.app

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.MethodChannel

/**
 * Coordinates Android runtime audio permission checks, permission requests,
 * permanently-denied detection, and OS App Settings navigation.
 */
internal class AudioPermissionCoordinator(private val activity: Activity) {
    private var pendingPermissionResult: MethodChannel.Result? = null

    /**
     * Returns `true` when the platform's required audio read permission is
     * currently granted.
     */
    fun hasAudioPermission(): Boolean {
        return ContextCompat.checkSelfPermission(
            activity,
            requiredAudioPermission(),
        ) == PackageManager.PERMISSION_GRANTED
    }

    /**
     * Evaluates the current audio permission state as `"granted"`, `"denied"`,
     * or `"permanentlyDenied"`.
     */
    fun checkPermissionStatus(): String {
        val prefs = activity.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

        if (hasAudioPermission()) {
            if (prefs.getBoolean(KEY_HAS_REQUESTED_AUDIO_PERMISSION, false)) {
                prefs.edit().putBoolean(KEY_HAS_REQUESTED_AUDIO_PERMISSION, false).apply()
            }
            return STATUS_GRANTED
        }

        val hasRequestedBefore = prefs.getBoolean(KEY_HAS_REQUESTED_AUDIO_PERMISSION, false)
        val shouldShowRationale = ActivityCompat.shouldShowRequestPermissionRationale(
            activity,
            requiredAudioPermission(),
        )

        return if (hasRequestedBefore && !shouldShowRationale) {
            STATUS_PERMANENTLY_DENIED
        } else {
            STATUS_DENIED
        }
    }

    /**
     * Launches the runtime permission prompt for audio (and notifications on
     * API 33+) and resolves [result] when the prompt completes.
     */
    fun requestPermission(result: MethodChannel.Result) {
        if (hasAudioPermission()) {
            result.success(checkPermissionStatus())
            return
        }

        if (pendingPermissionResult != null) {
            result.error("PERMISSION_IN_PROGRESS", "A permission request is already active.", null)
            return
        }

        pendingPermissionResult = result
        ActivityCompat.requestPermissions(
            activity,
            permissionsToRequest(),
            REQUEST_AUDIO_PERMISSIONS_CODE,
        )
    }

    /**
     * Handles the callback from [Activity.onRequestPermissionsResult] and
     * updates persisted denial tracking only on explicit audio denial.
     */
    fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST_AUDIO_PERMISSIONS_CODE) {
            return false
        }

        val audioPermission = requiredAudioPermission()
        val audioIndex = permissions.indexOf(audioPermission)

        if (audioIndex >= 0 && audioIndex < grantResults.size) {
            val prefs = activity.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val explicitlyDenied = grantResults[audioIndex] != PackageManager.PERMISSION_GRANTED
            prefs.edit().putBoolean(KEY_HAS_REQUESTED_AUDIO_PERMISSION, explicitlyDenied).apply()
        }

        val pending = pendingPermissionResult ?: return true
        pendingPermissionResult = null
        pending.success(checkPermissionStatus())
        return true
    }

    /**
     * Opens Android's Application Details Settings screen for Melodica.
     */
    fun openAppPermissionSettings(): Boolean {
        return try {
            val intent = Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", activity.packageName, null),
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    /**
     * Clears any pending permission callback when the activity/engine tears down.
     */
    fun dispose() {
        pendingPermissionResult = null
    }

    /** Returns the Android runtime permission required to read audio files. */
    private fun requiredAudioPermission(): String {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            Manifest.permission.READ_MEDIA_AUDIO
        } else {
            Manifest.permission.READ_EXTERNAL_STORAGE
        }
    }

    /** Returns the full permission array to request for the current API level. */
    private fun permissionsToRequest(): Array<String> {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            arrayOf(
                Manifest.permission.READ_MEDIA_AUDIO,
                Manifest.permission.POST_NOTIFICATIONS,
            )
        } else {
            arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE)
        }
    }

    companion object {
        private const val PREFS_NAME = "melodica_permissions"
        private const val KEY_HAS_REQUESTED_AUDIO_PERMISSION = "has_requested_audio_permission"
        private const val REQUEST_AUDIO_PERMISSIONS_CODE = 10041

        private const val STATUS_GRANTED = "granted"
        private const val STATUS_DENIED = "denied"
        private const val STATUS_PERMANENTLY_DENIED = "permanentlyDenied"
    }
}
