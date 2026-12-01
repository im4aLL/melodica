package com.melodica.app

import java.io.File

/**
 * Resolved route for an incoming `content://com.melodica.app.artwork/...` URI.
 */
sealed class ArtworkRoute {
    /**
     * Route pointing to a validated cached thumbnail file inside `artwork_cache/`.
     */
    data class CachedFile(
        val file: File,
        val mimeType: String,
    ) : ArtworkRoute()

    /**
     * Route pointing to Melodica's fallback cover art PNG.
     */
    data object Fallback : ArtworkRoute()
}

/**
 * Pure, JVM-testable URI path and MIME-type resolver for [ArtworkContentProvider].
 *
 * Strictly confines cached artwork lookups to `<cacheRoot>/artwork_cache/` and
 * rejects path traversal segments, non-image extensions, and non-read open modes.
 */
object ArtworkUriPathResolver {
    /** Subdirectory under the app cache directory where thumbnails are stored. */
    const val ARTWORK_CACHE_DIR_NAME: String = "artwork_cache"

    /** Path segment prefix for cached thumbnail URIs. */
    const val CACHE_PATH_SEGMENT: String = "cache"

    /** Path segment for fallback album artwork URIs. */
    const val FALLBACK_PATH_SEGMENT: String = "fallback"

    /** Filename used to persist the rendered fallback PNG inside `artwork_cache/`. */
    const val FALLBACK_FILE_NAME: String = "_melodica_fallback_artwork.png"

    private val SAFE_FILENAME_REGEX = Regex("^[A-Za-z0-9._-]+$")

    private val EXTENSION_MIME_TYPES = mapOf(
        "png" to "image/png",
        "jpg" to "image/jpeg",
        "jpeg" to "image/jpeg",
        "webp" to "image/webp",
    )

    /**
     * Returns `true` when [mode] requests read-only access.
     */
    fun isReadOnlyMode(mode: String): Boolean {
        val normalized = mode.trim().lowercase()
        return normalized == "r" || normalized == "rt"
    }

    /**
     * Resolves [pathSegments] against [cacheRootDir] into an [ArtworkRoute],
     * or returns `null` when the URI path is unknown or unsafe.
     */
    fun resolve(cacheRootDir: File, pathSegments: List<String>): ArtworkRoute? {
        if (pathSegments.isEmpty()) {
            return null
        }

        if (pathSegments.size == 1 && pathSegments[0] == FALLBACK_PATH_SEGMENT) {
            return ArtworkRoute.Fallback
        }

        if (pathSegments.size != 2 || pathSegments[0] != CACHE_PATH_SEGMENT) {
            return null
        }

        val fileName = pathSegments[1]

        if (!isSafeImageFileName(fileName)) {
            return null
        }

        val mimeType = mimeTypeForFileName(fileName) ?: return null
        val artworkDir = File(cacheRootDir, ARTWORK_CACHE_DIR_NAME)
        val candidate = File(artworkDir, fileName)

        val canonicalDir = artworkDir.canonicalFile
        val canonicalCandidate = candidate.canonicalFile

        if (canonicalCandidate.parentFile != canonicalDir) {
            return null
        }

        return ArtworkRoute.CachedFile(
            file = canonicalCandidate,
            mimeType = mimeType,
        )
    }

    /**
     * Returns the MIME type for [pathSegments], or `null` when unrecognized.
     */
    fun mimeTypeForSegments(pathSegments: List<String>): String? {
        if (pathSegments.size == 1 && pathSegments[0] == FALLBACK_PATH_SEGMENT) {
            return "image/png"
        }

        if (pathSegments.size == 2 && pathSegments[0] == CACHE_PATH_SEGMENT) {
            val fileName = pathSegments[1]

            if (!isSafeImageFileName(fileName)) {
                return null
            }

            return mimeTypeForFileName(fileName)
        }

        return null
    }

    /**
     * Validates that [fileName] is a single safe image filename without path
     * separators or traversal markers.
     */
    fun isSafeImageFileName(fileName: String): Boolean {
        if (fileName.isEmpty() || fileName.contains("..") || fileName.startsWith(".")) {
            return false
        }

        if (!SAFE_FILENAME_REGEX.matches(fileName)) {
            return false
        }

        return mimeTypeForFileName(fileName) != null
    }

    /**
     * Maps a filename's lowercase extension to its image MIME type, or `null`
     * if unsupported.
     */
    fun mimeTypeForFileName(fileName: String): String? {
        val dotIndex = fileName.lastIndexOf('.')

        if (dotIndex <= 0 || dotIndex >= fileName.length - 1) {
            return null
        }

        val extension = fileName.substring(dotIndex + 1).lowercase()
        return EXTENSION_MIME_TYPES[extension]
    }
}
