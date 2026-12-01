package com.melodica.app

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.charset.StandardCharsets

/** JVM unit tests for [Id3v2TagWriter]. */
class Id3v2TagWriterTest {
    @get:Rule
    val tempFolder = TemporaryFolder()

    @Test
    fun writesId3v23TagsToUntaggedMp3AndPreservesAudioPayload() {
        val audioPayload = byteArrayOf(0xFF.toByte(), 0xFB.toByte(), 0x90.toByte(), 0x64, 0x11, 0x22, 0x33)
        val mp3 = tempFolder.newFile("untagged.mp3").apply { writeBytes(audioPayload) }

        val written = Id3v2TagWriter.writeMp3Tags(
            file = mp3,
            title = "Midnight Drift",
            artist = "Aria Solis",
            albumArtist = "Aria Solis",
            album = "Winter Tapes",
            trackNumber = 3,
            discNumber = 1,
        )

        assertTrue(written)
        val bytes = mp3.readBytes()
        assertEquals('I'.code.toByte(), bytes[0])
        assertEquals('D'.code.toByte(), bytes[1])
        assertEquals('3'.code.toByte(), bytes[2])
        assertEquals(3.toByte(), bytes[3])
        val tagSize = decodeSynchsafe(bytes, 6)
        assertArrayEquals(audioPayload, bytes.copyOfRange(10 + tagSize, bytes.size))
        val tagBody = bytes.copyOfRange(10, 10 + tagSize)
        assertTrue(containsSubarray(tagBody, "Midnight Drift".toByteArray(StandardCharsets.UTF_16LE)))
        assertTrue(containsSubarray(tagBody, "Aria Solis".toByteArray(StandardCharsets.UTF_16LE)))
        assertTrue(containsSubarray(tagBody, "Winter Tapes".toByteArray(StandardCharsets.UTF_16LE)))
    }

    @Test
    fun preservesApicArtworkAndNonReplacedFramesInId3v23() {
        val apicPayload = byteArrayOf(0x00, 'i'.code.toByte(), 'm'.code.toByte(), 0x00, 0x03, 0x00, 0x77, 0x88.toByte())
        val apicFrame = buildV23Frame("APIC", apicPayload)
        val oldTitleFrame = buildV23Frame("TIT2", byteArrayOf(0x00) + "Old Title".toByteArray(StandardCharsets.ISO_8859_1))
        val body = oldTitleFrame + apicFrame
        val audioPayload = byteArrayOf(0xFF.toByte(), 0xFB.toByte(), 0x10, 0x20, 0x30)

        val mp3 = tempFolder.newFile("v23.mp3").apply {
            writeBytes(buildId3Header(3, 0, body.size) + body + audioPayload)
        }

        val written = Id3v2TagWriter.writeMp3Tags(
            file = mp3,
            title = "日本語タイトル",
            artist = "New Artist",
            albumArtist = null,
            album = "New Album",
            trackNumber = null,
            discNumber = null,
        )

        assertTrue(written)
        val bytes = mp3.readBytes()
        val tagSize = decodeSynchsafe(bytes, 6)
        assertArrayEquals(audioPayload, bytes.copyOfRange(10 + tagSize, bytes.size))
        // Preserved APIC frame bytes must still appear intact in the rewritten tag.
        assertTrue(containsSubarray(bytes.copyOfRange(10, 10 + tagSize), apicFrame))
    }

    @Test
    fun preservesApicArtworkAndFooterOffsetInId3v24() {
        val apicPayload = byteArrayOf(0x03, 'p'.code.toByte(), 'n'.code.toByte(), 'g'.code.toByte(), 0x00, 0x03, 0x55, 0x66)
        val apicFrame = buildV24Frame("APIC", apicPayload)
        val oldTitleFrame = buildV24Frame("TIT2", byteArrayOf(0x03) + "Old V24".toByteArray(StandardCharsets.UTF_8))
        val body = oldTitleFrame + apicFrame
        val footer = byteArrayOf('3'.code.toByte(), 'D'.code.toByte(), 'I'.code.toByte(), 4, 0, 0x10, 0, 0, 0, 0)
        val audioPayload = byteArrayOf(0xFF.toByte(), 0xFB.toByte(), 0x44, 0x55, 0x66)

        val mp3 = tempFolder.newFile("v24.mp3").apply {
            writeBytes(buildId3Header(4, 0x10, body.size) + body + footer + audioPayload)
        }

        val written = Id3v2TagWriter.writeMp3Tags(
            file = mp3,
            title = "Updated V24",
            artist = "Artist V24",
            albumArtist = null,
            album = "Album V24",
            trackNumber = 1,
            discNumber = null,
        )

        assertTrue(written)
        val bytes = mp3.readBytes()
        assertEquals(4.toByte(), bytes[3])
        val tagSize = decodeSynchsafe(bytes, 6)
        assertArrayEquals(audioPayload, bytes.copyOfRange(10 + tagSize, bytes.size))
        assertTrue(containsSubarray(bytes.copyOfRange(10, 10 + tagSize), apicFrame))
        val bodyText = String(bytes, 10, tagSize, StandardCharsets.UTF_8)
        assertTrue(bodyText.contains("Updated V24"))
        assertFalse(bodyText.contains("Old V24"))
    }

    @Test
    fun rejectsNonMp3AndUnsupportedUnsyncTagsWithoutMutating() {
        val wav = tempFolder.newFile("track.wav").apply { writeBytes(byteArrayOf(1, 2, 3, 4)) }
        assertFalse(
            Id3v2TagWriter.writeMp3Tags(
                file = wav,
                title = "Test",
                artist = "Artist",
                albumArtist = null,
                album = "Album",
                trackNumber = null,
                discNumber = null,
            ),
        )

        val unsyncBytes = buildId3Header(3, 0x80, 4) + byteArrayOf(0, 0, 0, 0) + byteArrayOf(0xFF.toByte(), 0xFB.toByte())
        val unsyncMp3 = tempFolder.newFile("unsync.mp3").apply { writeBytes(unsyncBytes) }
        assertFalse(
            Id3v2TagWriter.writeMp3Tags(
                file = unsyncMp3,
                title = "Should Not Write",
                artist = null,
                albumArtist = null,
                album = null,
                trackNumber = null,
                discNumber = null,
            ),
        )
        assertArrayEquals(unsyncBytes, unsyncMp3.readBytes())
    }

    /** Builds a 10-byte ID3v2 header for [major], [flags], and [size]. */
    private fun buildId3Header(major: Int, flags: Int, size: Int): ByteArray {
        return byteArrayOf(
            'I'.code.toByte(),
            'D'.code.toByte(),
            '3'.code.toByte(),
            major.toByte(),
            0,
            flags.toByte(),
            ((size shr 21) and 0x7F).toByte(),
            ((size shr 14) and 0x7F).toByte(),
            ((size shr 7) and 0x7F).toByte(),
            (size and 0x7F).toByte(),
        )
    }

    /** Builds an ID3v2.3 frame with big-endian size for [id] and [payload]. */
    private fun buildV23Frame(id: String, payload: ByteArray): ByteArray {
        val out = ByteArrayOutputStream()
        out.write(id.toByteArray(StandardCharsets.ISO_8859_1))
        out.write((payload.size shr 24) and 0xFF)
        out.write((payload.size shr 16) and 0xFF)
        out.write((payload.size shr 8) and 0xFF)
        out.write(payload.size and 0xFF)
        out.write(0)
        out.write(0)
        out.write(payload)
        return out.toByteArray()
    }

    /** Builds an ID3v2.4 frame with synchsafe size for [id] and [payload]. */
    private fun buildV24Frame(id: String, payload: ByteArray): ByteArray {
        val out = ByteArrayOutputStream()
        out.write(id.toByteArray(StandardCharsets.ISO_8859_1))
        out.write((payload.size shr 21) and 0x7F)
        out.write((payload.size shr 14) and 0x7F)
        out.write((payload.size shr 7) and 0x7F)
        out.write(payload.size and 0x7F)
        out.write(0)
        out.write(0)
        out.write(payload)
        return out.toByteArray()
    }

    /** Decodes a 4-byte ID3v2 synchsafe integer at [offset]. */
    private fun decodeSynchsafe(bytes: ByteArray, offset: Int): Int {
        return ((bytes[offset].toInt() and 0x7F) shl 21) or
            ((bytes[offset + 1].toInt() and 0x7F) shl 14) or
            ((bytes[offset + 2].toInt() and 0x7F) shl 7) or
            (bytes[offset + 3].toInt() and 0x7F)
    }

    /** Returns `true` when [haystack] contains [needle] as a contiguous slice. */
    private fun containsSubarray(haystack: ByteArray, needle: ByteArray): Boolean {
        if (needle.isEmpty() || haystack.size < needle.size) {
            return false
        }
        outer@ for (i in 0..(haystack.size - needle.size)) {
            for (j in needle.indices) {
                if (haystack[i + j] != needle[j]) {
                    continue@outer
                }
            }
            return true
        }
        return false
    }
}
