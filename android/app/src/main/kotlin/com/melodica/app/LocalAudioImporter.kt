package com.melodica.app

import android.app.Activity
import android.content.ContentUris
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.OpenableColumns
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.concurrent.ExecutorService

/**
 * Handles Android Storage Access Framework (`ACTION_OPEN_DOCUMENT`) multi-file
 * audio selection, streaming copies into `Music/Melodica/` via `MediaStore`,
 * and safe post-copy deletion of original source files.
 */
internal class LocalAudioImporter(
    private val activity: Activity,
    private val repository: MediaStoreRepository,
    private val executor: ExecutorService,
    private val mainHandler: Handler,
) {
    private var pendingPickResult: MethodChannel.Result? = null
    private var pendingImportResult: MethodChannel.Result? = null
    private var pendingBatchDeleteSummary: PendingImportSummary? = null

    /**
     * Launches Android's system multi-file audio picker (`ACTION_OPEN_DOCUMENT`)
     * and returns inspected metadata for each selected document.
     */
    fun pickLocalAudioFiles(result: MethodChannel.Result) {
        if (pendingPickResult != null) {
            result.error("PICK_IN_PROGRESS", "A local file pick request is already active.", null)
            return
        }

        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "audio/*"
            putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("audio/*", "application/ogg"))
            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        }

        try {
            pendingPickResult = result
            activity.startActivityForResult(intent, REQUEST_PICK_AUDIO_CODE)
        } catch (error: Exception) {
            pendingPickResult = null
            result.error("PICK_FAILED", error.message ?: "Could not open file picker.", null)
        }
    }

    /**
     * Copies each URI in [sourceUriStrings] into `Music/Melodica/` using
     * collision-safe naming and, when [deleteSourcesAfterImport] is `true`,
     * deletes each original file only after its copy is finalized and verified.
     */
    fun importPickedAudioFiles(
        sourceUriStrings: List<String>,
        deleteSourcesAfterImport: Boolean,
        result: MethodChannel.Result,
    ) {
        if (pendingImportResult != null) {
            result.error("IMPORT_IN_PROGRESS", "A local import is already active.", null)
            return
        }

        pendingImportResult = result

        executor.execute {
            val importedFiles = mutableListOf<Map<String, Any?>>()
            val pendingBatchDeleteUris = mutableListOf<Uri>()
            var skippedUnsupportedCount = 0
            var skippedAlreadyInLibraryCount = 0
            var failedCount = 0
            var deletedSourceCount = 0
            var failedSourceDeleteCount = 0
            var insufficientStorage = false

            for (rawUri in sourceUriStrings) {
                val sourceUri = runCatching { Uri.parse(rawUri) }.getOrNull()
                if (sourceUri == null) {
                    failedCount++
                    continue
                }

                val inspected = inspectDocument(sourceUri)
                val sanitizedName = repository.sanitizeFileName(inspected.fileName)
                if (sanitizedName == null || !repository.isSupportedExtension(sanitizedName)) {
                    skippedUnsupportedCount++
                    continue
                }

                if (isUriAlreadyInWatchedFolder(sourceUri, inspected.mediaStoreUri)) {
                    skippedAlreadyInLibraryCount++
                    continue
                }

                if (!repository.hasEnoughStorageSpace(inspected.fileSizeBytes)) {
                    insufficientStorage = true
                    break
                }

                var insertedUri: Uri? = null
                try {
                    val resolvedName = repository.resolveCollisionSafeFileName(sanitizedName)
                    val collection = MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
                    val values = ContentValues().apply {
                        put(MediaStore.Audio.Media.DISPLAY_NAME, resolvedName)
                        put(MediaStore.Audio.Media.RELATIVE_PATH, WATCHED_RELATIVE_PATH)
                        put(MediaStore.Audio.Media.IS_PENDING, 1)
                        if (!inspected.mimeType.isNullOrBlank()) {
                            put(MediaStore.Audio.Media.MIME_TYPE, inspected.mimeType)
                        }
                    }

                    insertedUri = activity.contentResolver.insert(collection, values)
                    val targetUri = insertedUri
                        ?: throw IllegalStateException("Unable to create MediaStore entry.")

                    val inputStream = activity.contentResolver.openInputStream(sourceUri)
                        ?: throw IllegalStateException("Unable to open selected audio file.")
                    val outputStream = activity.contentResolver.openOutputStream(targetUri)
                        ?: throw IllegalStateException("Unable to open MediaStore output stream.")

                    var bytesCopied = 0L
                    outputStream.use { output ->
                        inputStream.use { input ->
                            val buffer = ByteArray(COPY_BUFFER_BYTES)
                            while (true) {
                                val read = input.read(buffer)
                                if (read <= 0) {
                                    break
                                }
                                output.write(buffer, 0, read)
                                bytesCopied += read
                            }
                            output.flush()
                        }
                    }

                    if (bytesCopied <= 0L ||
                        (inspected.fileSizeBytes > 0L && bytesCopied != inspected.fileSizeBytes)
                    ) {
                        throw IOException("Copied file size verification failed.")
                    }

                    val finalizeValues = ContentValues().apply {
                        put(MediaStore.Audio.Media.IS_PENDING, 0)
                    }
                    val updatedRows = activity.contentResolver.update(targetUri, finalizeValues, null, null)
                    if (updatedRows <= 0) {
                        throw IllegalStateException("Failed to finalize imported MediaStore entry.")
                    }

                    val mediaStoreId = ContentUris.parseId(targetUri)
                    importedFiles.add(
                        mapOf(
                            "resolvedFileName" to resolvedName,
                            "mediaStoreId" to mediaStoreId,
                            "contentUri" to targetUri.toString(),
                            "filePath" to null,
                            "fileSizeBytes" to bytesCopied,
                            "dateAddedMs" to System.currentTimeMillis(),
                        ),
                    )

                    if (deleteSourcesAfterImport) {
                        val directDeleted = if (inspected.supportsDirectDelete) {
                            runCatching {
                                DocumentsContract.deleteDocument(activity.contentResolver, sourceUri)
                            }.getOrDefault(false)
                        } else {
                            false
                        }

                        if (directDeleted) {
                            deletedSourceCount++
                        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
                            inspected.mediaStoreUri != null &&
                            inspected.mediaStoreUri != targetUri
                        ) {
                            pendingBatchDeleteUris.add(inspected.mediaStoreUri)
                        } else {
                            failedSourceDeleteCount++
                        }
                    }
                } catch (error: IOException) {
                    insertedUri?.let { orphanUri ->
                        runCatching { activity.contentResolver.delete(orphanUri, null, null) }
                    }
                    if (repository.isLowStorageError(error)) {
                        insufficientStorage = true
                        break
                    }
                    failedCount++
                } catch (_: Exception) {
                    insertedUri?.let { orphanUri ->
                        runCatching { activity.contentResolver.delete(orphanUri, null, null) }
                    }
                    failedCount++
                }
            }

            val summary = PendingImportSummary(
                importedFiles = importedFiles,
                skippedUnsupportedCount = skippedUnsupportedCount,
                skippedAlreadyInLibraryCount = skippedAlreadyInLibraryCount,
                failedCount = failedCount,
                deletedSourceCount = deletedSourceCount,
                failedSourceDeleteCount = failedSourceDeleteCount,
                insufficientStorage = insufficientStorage,
                batchDeleteCount = pendingBatchDeleteUris.size,
            )

            if (pendingBatchDeleteUris.isNotEmpty() && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                launchBatchDeleteConsent(pendingBatchDeleteUris, summary)
            } else {
                completeImport(summary.toResultMap())
            }
        }
    }

    /**
     * Handles SAF picker and Android 11+ batch source-delete consent results
     * forwarded from [Activity.onActivityResult].
     */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        return when (requestCode) {
            REQUEST_PICK_AUDIO_CODE -> handlePickActivityResult(resultCode, data)
            REQUEST_DELETE_IMPORTED_SOURCES_CODE -> handleBatchDeleteActivityResult(resultCode)
            else -> false
        }
    }

    /** Clears pending callbacks on teardown. */
    fun dispose() {
        pendingPickResult = null
        pendingImportResult = null
        pendingBatchDeleteSummary = null
    }

    /** Parses picked URIs off the main thread and returns inspected metadata. */
    private fun handlePickActivityResult(resultCode: Int, data: Intent?): Boolean {
        val pending = pendingPickResult
        pendingPickResult = null

        if (pending == null) {
            return true
        }

        if (resultCode != Activity.RESULT_OK || data == null) {
            pending.success(emptyList<Map<String, Any?>>())
            return true
        }

        val uris = linkedSetOf<Uri>()
        val clipData = data.clipData
        if (clipData != null) {
            for (index in 0 until clipData.itemCount) {
                clipData.getItemAt(index)?.uri?.let { uris.add(it) }
            }
        } else {
            data.data?.let { uris.add(it) }
        }

        if (uris.isEmpty()) {
            pending.success(emptyList<Map<String, Any?>>())
            return true
        }

        executor.execute {
            val inspectedItems = uris.map { uri ->
                val inspected = inspectDocument(uri)
                val sanitizedName = repository.sanitizeFileName(inspected.fileName)
                val isSupported = sanitizedName != null && repository.isSupportedExtension(sanitizedName)
                val canDelete = inspected.supportsDirectDelete ||
                    (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && inspected.mediaStoreUri != null)

                mapOf(
                    "uri" to uri.toString(),
                    "fileName" to inspected.fileName,
                    "fileSizeBytes" to inspected.fileSizeBytes,
                    "mimeType" to inspected.mimeType,
                    "isSupported" to isSupported,
                    "canDeleteSource" to canDelete,
                )
            }
            mainHandler.post { pending.success(inspectedItems) }
        }
        return true
    }

    /** Completes a pending import after the OS batch delete prompt returns. */
    private fun handleBatchDeleteActivityResult(resultCode: Int): Boolean {
        val pending = pendingImportResult
        val summary = pendingBatchDeleteSummary

        pendingImportResult = null
        pendingBatchDeleteSummary = null

        if (pending == null || summary == null) {
            return true
        }

        val resolvedSummary = if (resultCode == Activity.RESULT_OK) {
            summary.copy(deletedSourceCount = summary.deletedSourceCount + summary.batchDeleteCount)
        } else {
            summary.copy(failedSourceDeleteCount = summary.failedSourceDeleteCount + summary.batchDeleteCount)
        }

        pending.success(resolvedSummary.toResultMap())
        return true
    }

    /** Launches a single Android 11+ `MediaStore.createDeleteRequest` consent sheet. */
    private fun launchBatchDeleteConsent(
        urisToDelete: List<Uri>,
        summary: PendingImportSummary,
    ) {
        mainHandler.post {
            if (pendingImportResult == null) {
                return@post
            }

            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    val intentSender = MediaStore.createDeleteRequest(
                        activity.contentResolver,
                        urisToDelete,
                    ).intentSender

                    pendingBatchDeleteSummary = summary
                    activity.startIntentSenderForResult(
                        intentSender,
                        REQUEST_DELETE_IMPORTED_SOURCES_CODE,
                        null,
                        0,
                        0,
                        0,
                    )
                } else {
                    val fallback = summary.copy(
                        failedSourceDeleteCount = summary.failedSourceDeleteCount + summary.batchDeleteCount,
                    )
                    completeImportImmediate(fallback.toResultMap())
                }
            } catch (_: Exception) {
                pendingBatchDeleteSummary = null
                val fallback = summary.copy(
                    failedSourceDeleteCount = summary.failedSourceDeleteCount + summary.batchDeleteCount,
                )
                completeImportImmediate(fallback.toResultMap())
            }
        }
    }

    /** Posts the final import summary to the main thread. */
    private fun completeImport(resultMap: Map<String, Any?>) {
        mainHandler.post { completeImportImmediate(resultMap) }
    }

    /** Resolves and clears [pendingImportResult] on the main thread. */
    private fun completeImportImmediate(resultMap: Map<String, Any?>) {
        val pending = pendingImportResult
        pendingImportResult = null
        pendingBatchDeleteSummary = null
        pending?.success(resultMap)
    }

    /** Queries display name, size, MIME type, delete capability, and MediaStore URI. */
    private fun inspectDocument(uri: Uri): InspectedDocument {
        var fileName = uri.lastPathSegment?.substringAfterLast('/') ?: "audio"
        var fileSizeBytes = 0L
        var supportsDirectDelete = false

        runCatching {
            activity.contentResolver.query(
                uri,
                arrayOf(
                    OpenableColumns.DISPLAY_NAME,
                    OpenableColumns.SIZE,
                    DocumentsContract.Document.COLUMN_FLAGS,
                ),
                null,
                null,
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val nameIdx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (nameIdx >= 0) {
                        val resolved = cursor.getString(nameIdx)
                        if (!resolved.isNullOrBlank()) {
                            fileName = resolved
                        }
                    }

                    val sizeIdx = cursor.getColumnIndex(OpenableColumns.SIZE)
                    if (sizeIdx >= 0 && !cursor.isNull(sizeIdx)) {
                        fileSizeBytes = cursor.getLong(sizeIdx).coerceAtLeast(0L)
                    }

                    val flagsIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_FLAGS)
                    if (flagsIdx >= 0 && !cursor.isNull(flagsIdx)) {
                        val flags = cursor.getInt(flagsIdx)
                        supportsDirectDelete = (flags and DocumentsContract.Document.FLAG_SUPPORTS_DELETE) != 0
                    }
                }
            }
        }

        val mimeType = runCatching { activity.contentResolver.getType(uri) }.getOrNull()
        val mediaStoreUri = resolveMediaStoreUri(uri)

        return InspectedDocument(
            fileName = fileName,
            fileSizeBytes = fileSizeBytes,
            mimeType = mimeType,
            supportsDirectDelete = supportsDirectDelete,
            mediaStoreUri = mediaStoreUri,
        )
    }

    /** Resolves a MediaStore URI from a SAF document URI on API 29+ when supported. */
    private fun resolveMediaStoreUri(uri: Uri): Uri? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            return null
        }
        return runCatching { MediaStore.getMediaUri(activity, uri) }.getOrNull()
    }

    /**
     * Returns `true` when [sourceUri] already resides inside `Music/Melodica/`,
     * preventing duplicate copies and accidental self-deletion.
     */
    private fun isUriAlreadyInWatchedFolder(sourceUri: Uri, mediaStoreUri: Uri?): Boolean {
        val docId = runCatching { DocumentsContract.getDocumentId(sourceUri) }.getOrNull()
        if (!docId.isNullOrBlank()) {
            val normalizedPath = docId.substringAfter(':', docId)
                .replace('\\', '/')
                .trimStart('/')
            if (repository.isInWatchedFolder(normalizedPath)) {
                return true
            }
        }

        if (mediaStoreUri != null) {
            val relativePath = runCatching {
                activity.contentResolver.query(
                    mediaStoreUri,
                    arrayOf(MediaStore.Audio.Media.RELATIVE_PATH),
                    null,
                    null,
                    null,
                )?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val idx = cursor.getColumnIndex(MediaStore.Audio.Media.RELATIVE_PATH)
                        if (idx >= 0) cursor.getString(idx) else null
                    } else {
                        null
                    }
                }
            }.getOrNull()

            if (!relativePath.isNullOrBlank() && repository.isInWatchedFolder(relativePath)) {
                return true
            }
        }

        return false
    }

    private data class InspectedDocument(
        val fileName: String,
        val fileSizeBytes: Long,
        val mimeType: String?,
        val supportsDirectDelete: Boolean,
        val mediaStoreUri: Uri?,
    )

    private data class PendingImportSummary(
        val importedFiles: List<Map<String, Any?>>,
        val skippedUnsupportedCount: Int,
        val skippedAlreadyInLibraryCount: Int,
        val failedCount: Int,
        val deletedSourceCount: Int,
        val failedSourceDeleteCount: Int,
        val insufficientStorage: Boolean,
        val batchDeleteCount: Int,
    ) {
        fun toResultMap(): Map<String, Any?> = mapOf(
            "importedCount" to importedFiles.size,
            "skippedUnsupportedCount" to skippedUnsupportedCount,
            "skippedAlreadyInLibraryCount" to skippedAlreadyInLibraryCount,
            "failedCount" to failedCount,
            "deletedSourceCount" to deletedSourceCount,
            "failedSourceDeleteCount" to failedSourceDeleteCount,
            "insufficientStorage" to insufficientStorage,
            "importedFiles" to importedFiles,
        )
    }

    companion object {
        private const val WATCHED_RELATIVE_PATH = "Music/Melodica/"
        private const val COPY_BUFFER_BYTES = 64 * 1024
        private const val REQUEST_PICK_AUDIO_CODE = 10043
        private const val REQUEST_DELETE_IMPORTED_SOURCES_CODE = 10044
    }
}
