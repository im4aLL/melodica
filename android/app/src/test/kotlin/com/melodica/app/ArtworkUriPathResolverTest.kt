package com.melodica.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

/**
 * Unit tests for [ArtworkUriPathResolver] verifying route resolution,
 * MIME-type mapping, read-only mode checks, and path-traversal rejection.
 */
class ArtworkUriPathResolverTest {
    @get:Rule
    val tempFolder = TemporaryFolder()

    @Test
    fun resolvesFallbackRouteAndMimeType() {
        val route = ArtworkUriPathResolver.resolve(
            cacheRootDir = tempFolder.root,
            pathSegments = listOf("fallback"),
        )

        assertEquals(ArtworkRoute.Fallback, route)
        assertEquals("image/png", ArtworkUriPathResolver.mimeTypeForSegments(listOf("fallback")))
    }

    @Test
    fun resolvesValidCachedArtworkFileInsideArtworkCache() {
        val route = ArtworkUriPathResolver.resolve(
            cacheRootDir = tempFolder.root,
            pathSegments = listOf("cache", "art_0123456789abcdef.png"),
        )

        assertTrue(route is ArtworkRoute.CachedFile)
        val cached = route as ArtworkRoute.CachedFile
        val expectedFile = File(
            File(tempFolder.root, ArtworkUriPathResolver.ARTWORK_CACHE_DIR_NAME),
            "art_0123456789abcdef.png",
        ).canonicalFile

        assertEquals(expectedFile, cached.file)
        assertEquals("image/png", cached.mimeType)
        assertEquals(
            "image/jpeg",
            ArtworkUriPathResolver.mimeTypeForSegments(listOf("cache", "cover.jpg")),
        )
        assertEquals(
            "image/webp",
            ArtworkUriPathResolver.mimeTypeForSegments(listOf("cache", "cover.webp")),
        )
    }

    @Test
    fun rejectsTraversalHiddenFilesAndUnsupportedExtensions() {
        val invalidPaths = listOf(
            emptyList(),
            listOf("unknown"),
            listOf("cache"),
            listOf("cache", "a", "b.png"),
            listOf("cache", ".."),
            listOf("cache", "../secret.png"),
            listOf("cache", "foo..bar.png"),
            listOf("cache", ".hidden.png"),
            listOf("cache", "notes.txt"),
            listOf("cache", "noextension"),
            listOf("cache", "bad/name.png"),
            listOf("cache", "bad\\name.png"),
        )

        for (segments in invalidPaths) {
            assertNull("Expected null for $segments", ArtworkUriPathResolver.resolve(tempFolder.root, segments))
            assertNull("Expected null MIME for $segments", ArtworkUriPathResolver.mimeTypeForSegments(segments))
        }
    }

    @Test
    fun enforcesReadOnlyOpenModes() {
        assertTrue(ArtworkUriPathResolver.isReadOnlyMode("r"))
        assertTrue(ArtworkUriPathResolver.isReadOnlyMode("R"))
        assertTrue(ArtworkUriPathResolver.isReadOnlyMode("rt"))
        assertFalse(ArtworkUriPathResolver.isReadOnlyMode("w"))
        assertFalse(ArtworkUriPathResolver.isReadOnlyMode("rw"))
        assertFalse(ArtworkUriPathResolver.isReadOnlyMode("rwt"))
        assertFalse(ArtworkUriPathResolver.isReadOnlyMode(""))
    }
}
