package com.melodica.app

import android.app.Activity
import android.app.RecoverableSecurityException
import android.content.ContentUris
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.StatFs
import android.provider.MediaStore
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.Locale
import java.util.concurrent.ExecutorService

/**
 * Encapsulates Android Scoped Storage `MediaStore` operations strictly scoped
 * to `Music/Melodica/`, including scanning, staged file commits, and
 * confirmed deletion.
 */
internal class MediaStoreRepository(
    private val activity: Activity,
    private val executor: ExecutorService,
    private val mainHandler: Handler,
) {
    private var pendingDeleteResult: MethodChannel.Result? = null
    private var pendingDeleteUri: Uri? = null
    private var pendingDeleteRequiresRetry: Boolean = false

    /**
     * Queries `MediaStore.Audio.Media.EXTERNAL_CONTENT_URI` on [executor] for
     * non-pending audio files inside `Music/Melodica/` matching supported
     * extensions.
     */
    fun scanWatchedFolder(result: MethodChannel.Result) {
        executor.execute {
            try {
                val scanned = queryWatchedFolder()
                mainHandler.post { result.success(scanned) }
            } catch (error: Exception) {
                mainHandler.post {
                    result.error("SCAN_FAILED", error.message ?: "MediaStore scan failed.", null)
                }
            }
        }
    }

    /**
     * Commits [stagingFilePath] into `Music/Melodica/` via `MediaStore` using
     * a collision-safe filename derived from [desiredFileName].
     */
    fun commitStagedFile(
        stagingFilePath: String,
        desiredFileName: String,
        mimeType: String?,
        result: MethodChannel.Result,
    ) {
        val sanitizedName = sanitizeFileName(desiredFileName)
        if (sanitizedName == null) {
            result.error("INVALID_ARGS", "desiredFileName must be a valid filename without path separators.", null)
            return
        }

        executor.execute {
            var insertedUri: Uri? = null
            try {
                val sourceFile = File(stagingFilePath)
                if (!sourceFile.exists()) {
                    mainHandler.post {
                        result.error("SOURCE_MISSING", "Staged file does not exist.", null)
                    }
                    return@execute
                }

                if (!hasEnoughStorageSpace(sourceFile.length())) {
                    mainHandler.post {
                        result.error(
                            "INSUFFICIENT_STORAGE",
                            "Not enough storage space to save this file to Music/Melodica/.",
                            null,
                        )
                    }
                    return@execute
                }

                val resolvedName = resolveCollisionSafeFileName(sanitizedName)
                val collection = MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
                val values = ContentValues().apply {
                    put(MediaStore.Audio.Media.DISPLAY_NAME, resolvedName)
                    put(MediaStore.Audio.Media.RELATIVE_PATH, WATCHED_RELATIVE_PATH)
                    put(MediaStore.Audio.Media.IS_PENDING, 1)
                    if (!mimeType.isNullOrBlank()) {
                        put(MediaStore.Audio.Media.MIME_TYPE, mimeType)
                    }
                }

                insertedUri = activity.contentResolver.insert(collection, values)
                val targetUri = insertedUri ?: throw IllegalStateException("Unable to create MediaStore entry.")

                val outputStream = activity.contentResolver.openOutputStream(targetUri)
                    ?: throw IllegalStateException("Unable to open MediaStore output stream.")

                outputStream.use { output ->
                    sourceFile.inputStream().use { input ->
                        input.copyTo(output)
                    }
                }

                val finalizeValues = ContentValues().apply {
                    put(MediaStore.Audio.Media.IS_PENDING, 0)
                }
                val updatedRows = activity.contentResolver.update(targetUri, finalizeValues, null, null)
                if (updatedRows <= 0) {
                    throw IllegalStateException("Failed to finalize committed MediaStore entry.")
                }

                val mediaStoreId = ContentUris.parseId(targetUri)
                val committed = mapOf(
                    "resolvedFileName" to resolvedName,
                    "mediaStoreId" to mediaStoreId,
                    "contentUri" to targetUri.toString(),
                    "filePath" to null,
                    "fileSizeBytes" to sourceFile.length(),
                    "dateAddedMs" to System.currentTimeMillis(),
                )
                mainHandler.post { result.success(committed) }
            } catch (error: java.io.IOException) {
                insertedUri?.let { orphanUri ->
                    runCatching { activity.contentResolver.delete(orphanUri, null, null) }
                }
                val isLowStorage = isLowStorageError(error)
                val code = if (isLowStorage) "INSUFFICIENT_STORAGE" else "COMMIT_FAILED"
                val message = if (isLowStorage) {
                    "Not enough storage space to save this file to Music/Melodica/."
                } else {
                    error.message ?: "Failed to commit staged file."
                }
                mainHandler.post {
                    result.error(code, message, null)
                }
            } catch (error: Exception) {
                insertedUri?.let { orphanUri ->
                    runCatching { activity.contentResolver.delete(orphanUri, null, null) }
                }
                mainHandler.post {
                    result.error("COMMIT_FAILED", error.message ?: "Failed to commit staged file.", null)
                }
            }
        }
    }

    /**
     * Deletes an audio file from `Music/Melodica/` via `MediaStore`, handling
     * Android 10 [RecoverableSecurityException] and Android 11+
     * `MediaStore.createDeleteRequest` consent prompts when required.
     */
    fun deleteFile(
        mediaStoreId: Long?,
        contentUriString: String?,
        filePath: String?,
        result: MethodChannel.Result,
    ) {
        val targetUri: Uri? = when {
            !contentUriString.isNullOrBlank() -> Uri.parse(contentUriString)
            mediaStoreId != null -> ContentUris.withAppendedId(
                MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                mediaStoreId,
            )
            else -> null
        }

        if (targetUri == null) {
            deleteValidatedFallbackPath(filePath, result)
            return
        }

        executor.execute {
            try {
                val deletedRows = activity.contentResolver.delete(targetUri, null, null)
                mainHandler.post { result.success(deletedRows > 0) }
            } catch (securityException: SecurityException) {
                requestDeleteConsent(targetUri, securityException, result)
            } catch (_: Exception) {
                mainHandler.post { result.success(false) }
            }
        }
    }

    /**
     * Handles the OS delete confirmation result forwarded from
     * [Activity.onActivityResult], retrying `ContentResolver.delete` on API 29
     * after consent is granted.
     */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_DELETE_MEDIA_CODE) {
            return false
        }

        val pending = pendingDeleteResult
        val targetUri = pendingDeleteUri
        val requiresRetry = pendingDeleteRequiresRetry

        pendingDeleteResult = null
        pendingDeleteUri = null
        pendingDeleteRequiresRetry = false

        if (pending == null) {
            return true
        }

        if (resultCode != Activity.RESULT_OK) {
            pending.success(false)
            return true
        }

        if (!requiresRetry || targetUri == null) {
            pending.success(true)
            return true
        }

        executor.execute {
            val deleted = try {
                activity.contentResolver.delete(targetUri, null, null) > 0
            } catch (_: Exception) {
                false
            }
            mainHandler.post { pending.success(deleted) }
        }
        return true
    }

    /**
     * Clears any pending delete callback and URI state on teardown.
     */
    fun dispose() {
        pendingDeleteResult = null
        pendingDeleteUri = null
        pendingDeleteRequiresRetry = false
    }

    /** Executes the MediaStore cursor query scoped to `Music/Melodica/`. */
    private fun queryWatchedFolder(): List<Map<String, Any?>> {
        val items = mutableListOf<Map<String, Any?>>()
        val collection = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI

        val projection = arrayOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.DISPLAY_NAME,
            MediaStore.Audio.Media.SIZE,
            MediaStore.Audio.Media.DATE_ADDED,
            MediaStore.Audio.Media.DATE_MODIFIED,
            MediaStore.Audio.Media.MIME_TYPE,
            MediaStore.Audio.Media.RELATIVE_PATH,
            MediaStore.Audio.Media.IS_PENDING,
            MediaStore.Audio.Media.DATA,
        )

        val selection = "${MediaStore.Audio.Media.IS_PENDING} = 0 AND " +
            "(${MediaStore.Audio.Media.RELATIVE_PATH} = ? OR ${MediaStore.Audio.Media.RELATIVE_PATH} LIKE ?)"
        val selectionArgs = arrayOf(WATCHED_RELATIVE_PATH, "$WATCHED_RELATIVE_PATH%")
        val sortOrder = "${MediaStore.Audio.Media.DATE_ADDED} DESC, ${MediaStore.Audio.Media.DISPLAY_NAME} ASC"

        activity.contentResolver.query(
            collection,
            projection,
            selection,
            selectionArgs,
            sortOrder,
        )?.use { cursor ->
            val idCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
            val nameCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DISPLAY_NAME)
            val sizeCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.SIZE)
            val addedCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DATE_ADDED)
            val modifiedCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DATE_MODIFIED)
            val mimeCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.MIME_TYPE)
            val relPathCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.RELATIVE_PATH)
            val dataCol = cursor.getColumnIndex(MediaStore.Audio.Media.DATA)

            while (cursor.moveToNext()) {
                val relPath = cursor.getString(relPathCol) ?: ""
                if (!isInWatchedFolder(relPath)) {
                    continue
                }

                val fileName = cursor.getString(nameCol) ?: continue
                if (!isSupportedExtension(fileName)) {
                    continue
                }

                val id = cursor.getLong(idCol)
                val contentUri = ContentUris.withAppendedId(collection, id).toString()
                val sizeBytes = cursor.getLong(sizeCol).coerceAtLeast(0L)
                val dateAddedSec = cursor.getLong(addedCol)
                val dateModifiedSec = cursor.getLong(modifiedCol)
                val mimeType = cursor.getString(mimeCol)
                val filePath = if (dataCol >= 0) cursor.getString(dataCol) else null

                items.add(
                    mapOf(
                        "mediaStoreId" to id,
                        "contentUri" to contentUri,
                        "filePath" to filePath,
                        "fileName" to fileName,
                        "relativePath" to relPath,
                        "fileSizeBytes" to sizeBytes,
                        "dateAddedMs" to (if (dateAddedSec > 0) dateAddedSec * 1000L else System.currentTimeMillis()),
                        "lastModifiedMs" to (if (dateModifiedSec > 0) dateModifiedSec * 1000L else null),
                        "mimeType" to mimeType,
                    ),
                )
            }
        }

        return items
    }

    /**
     * Launches the OS delete-confirmation intent on the main thread for
     * externally owned MediaStore entries.
     */
    private fun requestDeleteConsent(
        targetUri: Uri,
        securityException: SecurityException,
        result: MethodChannel.Result,
    ) {
        val intentSender = when {
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.R -> null
            securityException is RecoverableSecurityException ->
                securityException.userAction.actionIntent.intentSender
            else -> null
        }
        val requiresRetry = Build.VERSION.SDK_INT < Build.VERSION_CODES.R

        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R && intentSender == null) {
            mainHandler.post { result.success(false) }
            return
        }

        mainHandler.post {
            if (pendingDeleteResult != null) {
                result.error("DELETE_IN_PROGRESS", "A delete request is already active.", null)
                return@post
            }

            try {
                val resolvedSender = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    MediaStore.createDeleteRequest(
                        activity.contentResolver,
                        listOf(targetUri),
                    ).intentSender
                } else {
                    intentSender!!
                }

                pendingDeleteResult = result
                pendingDeleteUri = targetUri
                pendingDeleteRequiresRetry = requiresRetry

                activity.startIntentSenderForResult(
                    resolvedSender,
                    REQUEST_DELETE_MEDIA_CODE,
                    null,
                    0,
                    0,
                    0,
                )
            } catch (_: Exception) {
                pendingDeleteResult = null
                pendingDeleteUri = null
                pendingDeleteRequiresRetry = false
                result.success(false)
            }
        }
    }

    /**
     * Deletes [filePath] on [executor] only when it resolves canonically inside
     * `Music/Melodica/`.
     */
    private fun deleteValidatedFallbackPath(
        filePath: String?,
        result: MethodChannel.Result,
    ) {
        if (filePath.isNullOrBlank()) {
            result.success(false)
            return
        }

        executor.execute {
            val deleted = try {
                val musicDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MUSIC)
                val watchedDir = File(musicDir, "Melodica").canonicalFile
                val targetFile = File(filePath).canonicalFile
                val watchedPrefix = watchedDir.path.trimEnd(File.separatorChar) + File.separatorChar

                targetFile.path.startsWith(watchedPrefix) &&
                    targetFile.exists() &&
                    targetFile.delete()
            } catch (_: Exception) {
                false
            }
            mainHandler.post { result.success(deleted) }
        }
    }

    /**
     * Generates a collision-safe display name inside `Music/Melodica/` by
     * appending ` (n)` when [desiredFileName] already exists.
     */
    internal fun resolveCollisionSafeFileName(desiredFileName: String): String {
        val existingNames = mutableSetOf<String>()
        val projection = arrayOf(MediaStore.Audio.Media.DISPLAY_NAME)
        val selection = "${MediaStore.Audio.Media.RELATIVE_PATH} = ?"
        val selectionArgs = arrayOf(WATCHED_RELATIVE_PATH)

        activity.contentResolver.query(
            MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
            projection,
            selection,
            selectionArgs,
            null,
        )?.use { cursor ->
            val nameCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DISPLAY_NAME)
            while (cursor.moveToNext()) {
                cursor.getString(nameCol)?.let { existingNames.add(it.lowercase(Locale.ROOT)) }
            }
        }

        if (!existingNames.contains(desiredFileName.lowercase(Locale.ROOT))) {
            return desiredFileName
        }

        val dotIndex = desiredFileName.lastIndexOf('.')
        val base = if (dotIndex > 0) desiredFileName.substring(0, dotIndex) else desiredFileName
        val ext = if (dotIndex > 0) desiredFileName.substring(dotIndex) else ""

        var counter = 1
        while (true) {
            val candidate = "$base ($counter)$ext"
            if (!existingNames.contains(candidate.lowercase(Locale.ROOT))) {
                return candidate
            }
            counter++
        }
    }

    /**
     * Rejects path separators and exact `.` / `..` segments in [desiredFileName],
     * and sanitizes illegal filesystem characters (`:*?"<>|` and control chars)
     * while preserving valid ellipses and extensions.
     */
    internal fun sanitizeFileName(desiredFileName: String): String? {
        val trimmed = desiredFileName.trim()
        if (trimmed.isEmpty() ||
            trimmed == "." ||
            trimmed == ".." ||
            trimmed.contains('/') ||
            trimmed.contains('\\')
        ) {
            return null
        }

        val dotIndex = trimmed.lastIndexOf('.')
        val hasExtension = dotIndex > 0 && dotIndex < trimmed.length - 1
        val rawBase = if (hasExtension) trimmed.substring(0, dotIndex) else trimmed
        val rawExt = if (hasExtension) trimmed.substring(dotIndex) else ""

        val sanitizedBase = ILLEGAL_FILENAME_CHARS_REGEX.replace(rawBase, "_")
            .replace(Regex("\\s+"), " ")
            .trim()
            .trim('.')
            .trim()
        val sanitizedExt = ILLEGAL_FILENAME_CHARS_REGEX.replace(rawExt, "")
            .replace(Regex("\\s+"), "")

        if (sanitizedBase.isEmpty() || sanitizedBase == "." || sanitizedBase == "..") {
            return null
        }
        return "$sanitizedBase$sanitizedExt"
    }

    /**
     * Checks whether external storage has at least [requiredBytes] available
     * before inserting a MediaStore row, falling back to `true` when `StatFs`
     * cannot inspect the volume so the subsequent write error path still handles
     * actual OS write failures.
     */
    internal fun hasEnoughStorageSpace(requiredBytes: Long): Boolean {
        if (requiredBytes <= 0L) {
            return true
        }
        return try {
            val externalDir = Environment.getExternalStorageDirectory()
            val stats = StatFs(externalDir.path)
            stats.availableBytes >= requiredBytes
        } catch (_: Exception) {
            true
        }
    }

    /**
     * Walks the exception cause chain for `ErrnoException(ENOSPC)` or common
     * low-storage error messages.
     */
    internal fun isLowStorageError(error: Throwable): Boolean {
        return generateSequence(error) { it.cause }.any { cause ->
            (cause is android.system.ErrnoException &&
                cause.errno == android.system.OsConstants.ENOSPC) ||
                cause.message?.let { msg ->
                    msg.contains("ENOSPC", ignoreCase = true) ||
                        msg.contains("No space left", ignoreCase = true) ||
                        msg.contains("not enough space", ignoreCase = true)
                } == true
        }
    }

    /** Returns `true` when [relativePath] is inside `Music/Melodica/`. */
    internal fun isInWatchedFolder(relativePath: String): Boolean {
        val normalized = relativePath.replace('\\', '/').trimStart('/')
        return normalized == WATCHED_RELATIVE_PATH || normalized.startsWith(WATCHED_RELATIVE_PATH)
    }

    /** Returns `true` when [fileName] ends with a supported audio extension. */
    internal fun isSupportedExtension(fileName: String): Boolean {
        val dotIndex = fileName.lastIndexOf('.')
        if (dotIndex < 0) {
            return false
        }
        val ext = fileName.substring(dotIndex).lowercase(Locale.ROOT)
        return SUPPORTED_EXTENSIONS.contains(ext)
    }

    companion object {
        private const val WATCHED_RELATIVE_PATH = "Music/Melodica/"
        private const val REQUEST_DELETE_MEDIA_CODE = 10042
        private val ILLEGAL_FILENAME_CHARS_REGEX = Regex("[:*?\"<>|\\x00-\\x1F]")

        private val SUPPORTED_EXTENSIONS = setOf(
            ".mp3",
            ".m4a",
            ".flac",
            ".ogg",
            ".wav",
            ".opus",
        )
    }
}
