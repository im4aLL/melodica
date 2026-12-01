package com.melodica.app

import android.content.Context
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

/**
 * MethodChannel handler extracting embedded audio metadata and cover artwork
 * off the UI thread using Android's [MediaMetadataRetriever].
 */
class MetadataHandler(context: Context) : MethodChannel.MethodCallHandler {
    private val appContext = context.applicationContext
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    private var isDisposed = false

    /** Dispatches incoming `com.melodica.app/metadata` method calls. */
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "readMetadata" -> handleReadMetadata(call, result)
            "writeMetadata" -> handleWriteMetadata(call, result)
            else -> result.notImplemented()
        }
    }

    /** Shuts down the background metadata executor. */
    fun dispose() {
        isDisposed = true
        executor.shutdown()
    }

    /** Validates source arguments and reads metadata on a background thread. */
    private fun handleReadMetadata(call: MethodCall, result: MethodChannel.Result) {
        if (isDisposed) {
            return
        }

        val filePath = call.argument<String>("filePath")
        val contentUri = call.argument<String>("contentUri")

        if (filePath.isNullOrBlank() && contentUri.isNullOrBlank()) {
            result.success(null)
            return
        }

        try {
            executor.execute {
                if (isDisposed) {
                    return@execute
                }
                val payload = extractMetadataMap(filePath = filePath, contentUri = contentUri)
                mainHandler.post {
                    if (!isDisposed) {
                        result.success(payload)
                    }
                }
            }
        } catch (_: RejectedExecutionException) {
            // Handler disposed concurrently with incoming platform call.
        }
    }

    /** Validates arguments and writes supported audio tags on a background thread. */
    private fun handleWriteMetadata(call: MethodCall, result: MethodChannel.Result) {
        if (isDisposed) {
            return
        }

        val filePath = call.argument<String>("filePath")?.trim()
        if (filePath.isNullOrEmpty()) {
            result.success(false)
            return
        }

        val title = call.argument<String>("title")
        val artist = call.argument<String>("artist")
        val albumArtist = call.argument<String>("albumArtist")
        val album = call.argument<String>("album")
        val trackNumber = call.argument<Number>("trackNumber")?.toInt()
        val discNumber = call.argument<Number>("discNumber")?.toInt()

        try {
            executor.execute {
                if (isDisposed) {
                    return@execute
                }
                val written = try {
                    Id3v2TagWriter.writeMp3Tags(
                        file = java.io.File(filePath),
                        title = title,
                        artist = artist,
                        albumArtist = albumArtist,
                        album = album,
                        trackNumber = trackNumber,
                        discNumber = discNumber,
                    )
                } catch (_: Exception) {
                    false
                }
                mainHandler.post {
                    if (!isDisposed) {
                        result.success(written)
                    }
                }
            }
        } catch (_: RejectedExecutionException) {
            // Handler disposed concurrently with incoming platform call.
        }
    }

    /** Extracts embedded tags, duration, and cover bytes, returning `null` on failure. */
    private fun extractMetadataMap(
        filePath: String?,
        contentUri: String?,
    ): Map<String, Any?>? {
        val retriever = MediaMetadataRetriever()
        return try {
            if (!contentUri.isNullOrBlank()) {
                retriever.setDataSource(appContext, Uri.parse(contentUri))
            } else if (!filePath.isNullOrBlank()) {
                retriever.setDataSource(filePath)
            } else {
                return null
            }

            val title = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_TITLE)
                ?.trim()?.takeIf { it.isNotEmpty() }
            val artist = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ARTIST)
                ?.trim()?.takeIf { it.isNotEmpty() }
            val albumArtist = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ALBUMARTIST)
                ?.trim()?.takeIf { it.isNotEmpty() }
            val album = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ALBUM)
                ?.trim()?.takeIf { it.isNotEmpty() }
            val trackNumber = parseLeadingPositiveInt(
                retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_CD_TRACK_NUMBER),
            )
            val discNumber = parseLeadingPositiveInt(
                retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DISC_NUMBER),
            )
            val durationMs = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.trim()?.toLongOrNull()?.takeIf { it >= 0L }
            val artworkBytes = retriever.embeddedPicture
            val artworkMimeType = if (artworkBytes != null && artworkBytes.isNotEmpty()) {
                detectImageMimeType(artworkBytes)
            } else {
                null
            }

            hashMapOf<String, Any?>(
                "title" to title,
                "artist" to artist,
                "albumArtist" to albumArtist,
                "album" to album,
                "trackNumber" to trackNumber,
                "discNumber" to discNumber,
                "durationMs" to durationMs,
                "artworkBytes" to artworkBytes,
                "artworkMimeType" to artworkMimeType,
            )
        } catch (_: Exception) {
            null
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {
                // Ignore release errors on malformed files.
            }
        }
    }

    companion object {
        const val CHANNEL_NAME = "com.melodica.app/metadata"

        /** Parses `"3/12"` or `"03"` into `3`, returning `null` if invalid or <= 0. */
        fun parseLeadingPositiveInt(raw: String?): Int? {
            if (raw.isNullOrBlank()) {
                return null
            }
            val token = raw.trim().substringBefore('/').trim()
            val parsed = token.toIntOrNull() ?: return null
            return if (parsed > 0) parsed else null
        }

        /** Detects common embedded cover image MIME types from magic bytes. */
        fun detectImageMimeType(bytes: ByteArray): String {
            if (bytes.size >= 4 &&
                bytes[0] == 0x89.toByte() &&
                bytes[1] == 0x50.toByte() &&
                bytes[2] == 0x4E.toByte() &&
                bytes[3] == 0x47.toByte()
            ) {
                return "image/png"
            }
            if (bytes.size >= 12 &&
                bytes[0] == 'R'.code.toByte() &&
                bytes[1] == 'I'.code.toByte() &&
                bytes[2] == 'F'.code.toByte() &&
                bytes[3] == 'F'.code.toByte() &&
                bytes[8] == 'W'.code.toByte() &&
                bytes[9] == 'E'.code.toByte() &&
                bytes[10] == 'B'.code.toByte() &&
                bytes[11] == 'P'.code.toByte()
            ) {
                return "image/webp"
            }
            if (bytes.size >= 3 &&
                bytes[0] == 'G'.code.toByte() &&
                bytes[1] == 'I'.code.toByte() &&
                bytes[2] == 'F'.code.toByte()
            ) {
                return "image/gif"
            }
            return "image/jpeg"
        }
    }
}
