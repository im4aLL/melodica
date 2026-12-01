package com.melodica.app

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.graphics.Bitmap
import android.graphics.Canvas
import android.net.Uri
import android.os.ParcelFileDescriptor
import androidx.core.content.ContextCompat
import java.io.File
import java.io.FileNotFoundException
import java.io.FileOutputStream

/**
 * Read-only [ContentProvider] exposing cached album artwork thumbnails and a
 * clean fallback cover image to Android Auto, Bluetooth AVRCP, and system
 * media notifications over `content://<applicationId>.artwork/...` URIs.
 *
 * Supported routes:
 * - `content://<applicationId>.artwork/cache/<filename>`: serves validated
 *   cached images inside `<cacheDir>/artwork_cache/`, falling back to the
 *   default cover image if the cached file was evicted.
 * - `content://<applicationId>.artwork/fallback`: serves Melodica's fallback
 *   cover art PNG.
 */
class ArtworkContentProvider : ContentProvider() {
    companion object {
        private const val FALLBACK_BITMAP_SIZE_PX = 256
    }

    /**
     * Initializes the read-only artwork provider.
     */
    override fun onCreate(): Boolean = true

    /**
     * Returns the image MIME type for supported artwork URIs, or `null`
     * otherwise.
     */
    override fun getType(uri: Uri): String? {
        return ArtworkUriPathResolver.mimeTypeForSegments(uri.pathSegments)
    }

    /**
     * Opens a read-only [ParcelFileDescriptor] for cached album artwork or the
     * fallback cover PNG.
     *
     * Rejects any non-read [mode] with [SecurityException] and invalid routes
     * with [FileNotFoundException].
     */
    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        if (!ArtworkUriPathResolver.isReadOnlyMode(mode)) {
            throw SecurityException("ArtworkContentProvider is read-only: $mode")
        }

        val appContext = context?.applicationContext
            ?: throw FileNotFoundException("Provider context unavailable")

        val route = ArtworkUriPathResolver.resolve(
            cacheRootDir = appContext.cacheDir,
            pathSegments = uri.pathSegments,
        ) ?: throw FileNotFoundException("Unsupported artwork URI: $uri")

        val targetFile = when (route) {
            is ArtworkRoute.CachedFile -> {
                if (route.file.isFile && route.file.length() > 0L) {
                    route.file
                } else {
                    ensureFallbackArtworkFile(appContext)
                }
            }
            ArtworkRoute.Fallback -> ensureFallbackArtworkFile(appContext)
        }

        return ParcelFileDescriptor.open(targetFile, ParcelFileDescriptor.MODE_READ_ONLY)
    }

    /**
     * Not supported; [ArtworkContentProvider] only serves binary image streams.
     */
    override fun query(
        uri: Uri,
        projection: Array<out String>?,
        selection: String?,
        selectionArgs: Array<out String>?,
        sortOrder: String?,
    ): Cursor? = null

    /**
     * Not supported; [ArtworkContentProvider] is strictly read-only.
     */
    override fun insert(uri: Uri, values: ContentValues?): Uri {
        throw UnsupportedOperationException("ArtworkContentProvider is read-only")
    }

    /**
     * Not supported; [ArtworkContentProvider] is strictly read-only.
     */
    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int {
        throw UnsupportedOperationException("ArtworkContentProvider is read-only")
    }

    /**
     * Not supported; [ArtworkContentProvider] is strictly read-only.
     */
    override fun update(
        uri: Uri,
        values: ContentValues?,
        selection: String?,
        selectionArgs: Array<out String>?,
    ): Int {
        throw UnsupportedOperationException("ArtworkContentProvider is read-only")
    }

    /**
     * Renders `R.drawable.ic_car_artwork_fallback` to a cached PNG file once
     * so external media clients can stream it via [ParcelFileDescriptor].
     */
    @Synchronized
    private fun ensureFallbackArtworkFile(context: Context): File {
        val artworkDir = File(context.cacheDir, ArtworkUriPathResolver.ARTWORK_CACHE_DIR_NAME)

        if (!artworkDir.exists()) {
            artworkDir.mkdirs()
        }

        val fallbackFile = File(artworkDir, ArtworkUriPathResolver.FALLBACK_FILE_NAME)

        if (fallbackFile.isFile && fallbackFile.length() > 0L) {
            return fallbackFile
        }

        val drawable = ContextCompat.getDrawable(context, R.drawable.ic_car_artwork_fallback)
            ?: throw FileNotFoundException("Fallback artwork drawable not found")

        val bitmap = Bitmap.createBitmap(
            FALLBACK_BITMAP_SIZE_PX,
            FALLBACK_BITMAP_SIZE_PX,
            Bitmap.Config.ARGB_8888,
        )

        try {
            val canvas = Canvas(bitmap)
            drawable.setBounds(0, 0, FALLBACK_BITMAP_SIZE_PX, FALLBACK_BITMAP_SIZE_PX)
            drawable.draw(canvas)

            val tempFile = File(artworkDir, "${ArtworkUriPathResolver.FALLBACK_FILE_NAME}.tmp")
            FileOutputStream(tempFile).use { stream ->
                bitmap.compress(Bitmap.CompressFormat.PNG, 100, stream)
                stream.flush()
            }

            if (!tempFile.renameTo(fallbackFile)) {
                tempFile.copyTo(fallbackFile, overwrite = true)
                tempFile.delete()
            }
        } finally {
            bitmap.recycle()
        }

        return fallbackFile
    }
}
