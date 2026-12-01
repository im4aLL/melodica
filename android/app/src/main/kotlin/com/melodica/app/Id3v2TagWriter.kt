package com.melodica.app

import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.nio.charset.StandardCharsets

/**
 * Writes ID3v2.3 / ID3v2.4 metadata text frames (`TIT2`, `TPE1`, `TPE2`,
 * `TALB`, `TRCK`, `TPOS`) into staged `.mp3` files while preserving existing
 * non-replaced frames (such as `APIC` cover art) and streaming the underlying
 * audio payload without loading it into memory.
 */
internal object Id3v2TagWriter {
    private val REPLACED_FRAME_IDS = setOf("TIT2", "TPE1", "TPE2", "TALB", "TRCK", "TPOS")

    /**
     * Updates ID3v2 tags on [file] when it is an `.mp3` file.
     *
     * Supports untagged MP3s (writing ID3v2.3), ID3v2.3, and ID3v2.4 without
     * unsynchronisation. Returns `true` if tags were written, or `false` if the
     * container/tag version is unsupported or writing failed (leaving [file]
     * untouched).
     */
    fun writeMp3Tags(
        file: File,
        title: String?,
        artist: String?,
        albumArtist: String?,
        album: String?,
        trackNumber: Int?,
        discNumber: Int?,
    ): Boolean {
        if (!file.exists() || !file.isFile) {
            return false
        }

        if (!file.name.lowercase().endsWith(".mp3")) {
            return false
        }

        val existing = parseExistingTag(file) ?: return false
        val targetVersion = existing.majorVersion

        val framesOut = ByteArrayOutputStream()
        for (preservedFrame in existing.preservedFrames) {
            framesOut.write(preservedFrame)
        }

        appendTextFrameIfPresent(framesOut, "TIT2", title, targetVersion)
        appendTextFrameIfPresent(framesOut, "TPE1", artist, targetVersion)
        appendTextFrameIfPresent(framesOut, "TPE2", albumArtist, targetVersion)
        appendTextFrameIfPresent(framesOut, "TALB", album, targetVersion)
        appendTextFrameIfPresent(framesOut, "TRCK", trackNumber?.takeIf { it > 0 }?.toString(), targetVersion)
        appendTextFrameIfPresent(framesOut, "TPOS", discNumber?.takeIf { it > 0 }?.toString(), targetVersion)

        val frameBytes = framesOut.toByteArray()
        val header = buildId3v2Header(majorVersion = targetVersion, tagBodySize = frameBytes.size)

        val tempFile = File(file.parentFile, ".${file.name}.tag.tmp")
        return try {
            tempFile.outputStream().use { out ->
                out.write(header)
                out.write(frameBytes)
                FileInputStream(file).use { input ->
                    skipFully(input, existing.audioOffset.toLong())
                    input.copyTo(out)
                }
            }
            if (!tempFile.renameTo(file)) {
                tempFile.delete()
                return false
            }
            true
        } catch (_: Exception) {
            tempFile.delete()
            false
        }
    }

    /**
     * Reads only the ID3v2 header and tag body from [file] and returns preserved
     * frames, tag major version, and the byte offset where MPEG audio begins.
     *
     * Returns `null` if the file has an unsupported ID3v2 version or
     * unsynchronisation flag so callers leave [file] untouched.
     */
    private fun parseExistingTag(file: File): ParsedId3Tag? {
        return try {
            val fileLength = file.length()
            if (fileLength < 10L) {
                return ParsedId3Tag(
                    majorVersion = 3,
                    audioOffset = 0,
                    preservedFrames = emptyList(),
                )
            }

            val headerBytes = ByteArray(10)
            FileInputStream(file).use { input ->
                if (!readFully(input, headerBytes, 10)) {
                    return null
                }
            }

            if (headerBytes[0] != 'I'.code.toByte() ||
                headerBytes[1] != 'D'.code.toByte() ||
                headerBytes[2] != '3'.code.toByte()
            ) {
                return ParsedId3Tag(
                    majorVersion = 3,
                    audioOffset = 0,
                    preservedFrames = emptyList(),
                )
            }

            val majorVersion = headerBytes[3].toInt() and 0xFF
            val flags = headerBytes[5].toInt() and 0xFF
            if ((majorVersion != 3 && majorVersion != 4) || (flags and 0x80) != 0) {
                return null
            }

            val tagSize = decodeSynchsafeInt(headerBytes, 6)
            if (tagSize < 0 || 10L + tagSize > fileLength) {
                return null
            }

            val tagBody = ByteArray(tagSize)
            FileInputStream(file).use { input ->
                skipFully(input, 10L)
                if (!readFully(input, tagBody, tagSize)) {
                    return null
                }
            }

            val hasFooter = majorVersion == 4 && (flags and 0x10) != 0
            val audioOffset = (10L + tagSize + if (hasFooter) 10L else 0L)
                .coerceAtMost(fileLength)
                .toInt()

            var cursor = 0
            if ((flags and 0x40) != 0 && cursor + 4 <= tagSize) {
                val extHeaderSize = if (majorVersion == 4) {
                    decodeSynchsafeInt(tagBody, cursor)
                } else {
                    4 + decodeBigEndianInt(tagBody, cursor)
                }
                if (extHeaderSize < 0 || cursor + extHeaderSize > tagSize) {
                    return null
                }
                cursor += extHeaderSize
            }

            val preserved = mutableListOf<ByteArray>()
            while (cursor + 10 <= tagSize) {
                if (tagBody[cursor] == 0.toByte()) {
                    break
                }

                val frameId = String(tagBody, cursor, 4, StandardCharsets.ISO_8859_1)
                val frameSize = if (majorVersion == 4) {
                    decodeSynchsafeInt(tagBody, cursor + 4)
                } else {
                    decodeBigEndianInt(tagBody, cursor + 4)
                }

                if (frameSize <= 0 || cursor + 10 + frameSize > tagSize) {
                    break
                }

                if (!REPLACED_FRAME_IDS.contains(frameId)) {
                    preserved.add(tagBody.copyOfRange(cursor, cursor + 10 + frameSize))
                }
                cursor += 10 + frameSize
            }

            ParsedId3Tag(
                majorVersion = majorVersion,
                audioOffset = audioOffset,
                preservedFrames = preserved,
            )
        } catch (_: Exception) {
            null
        }
    }

    /** Appends an ID3v2.3 (UTF-16LE) or ID3v2.4 (UTF-8) text frame when [value] is non-blank. */
    private fun appendTextFrameIfPresent(
        out: ByteArrayOutputStream,
        frameId: String,
        value: String?,
        majorVersion: Int,
    ) {
        val trimmed = value?.trim()
        if (trimmed.isNullOrEmpty()) {
            return
        }

        out.write(frameId.toByteArray(StandardCharsets.ISO_8859_1))
        if (majorVersion == 4) {
            val textBytes = trimmed.toByteArray(StandardCharsets.UTF_8)
            val payloadSize = 1 + textBytes.size
            writeSynchsafeInt(out, payloadSize)
            out.write(0) // Frame flags byte 1
            out.write(0) // Frame flags byte 2
            out.write(0x03) // Encoding byte 0x03 (UTF-8)
            out.write(textBytes)
        } else {
            val textBytes = trimmed.toByteArray(StandardCharsets.UTF_16LE)
            val payloadSize = 3 + textBytes.size
            writeBigEndianInt(out, payloadSize)
            out.write(0) // Frame flags byte 1
            out.write(0) // Frame flags byte 2
            out.write(0x01) // Encoding byte 0x01 (UTF-16 with BOM)
            out.write(0xFF)
            out.write(0xFE)
            out.write(textBytes)
        }
    }

    /** Builds the 10-byte ID3v2 header for [majorVersion] and [tagBodySize] bytes. */
    private fun buildId3v2Header(majorVersion: Int, tagBodySize: Int): ByteArray {
        return byteArrayOf(
            'I'.code.toByte(),
            'D'.code.toByte(),
            '3'.code.toByte(),
            majorVersion.toByte(),
            0, // Revision 0
            0, // Flags
            ((tagBodySize shr 21) and 0x7F).toByte(),
            ((tagBodySize shr 14) and 0x7F).toByte(),
            ((tagBodySize shr 7) and 0x7F).toByte(),
            (tagBodySize and 0x7F).toByte(),
        )
    }

    /** Reads exactly [length] bytes from [input] into [buffer], returning `false` on EOF. */
    private fun readFully(input: FileInputStream, buffer: ByteArray, length: Int): Boolean {
        var offset = 0
        while (offset < length) {
            val read = input.read(buffer, offset, length - offset)
            if (read <= 0) {
                return false
            }
            offset += read
        }
        return true
    }

    /** Skips [bytesToSkip] bytes in [input], handling partial `skip` returns. */
    private fun skipFully(input: FileInputStream, bytesToSkip: Long) {
        var remaining = bytesToSkip
        while (remaining > 0L) {
            val skipped = input.skip(remaining)
            if (skipped > 0L) {
                remaining -= skipped
            } else {
                if (input.read() == -1) {
                    break
                }
                remaining -= 1L
            }
        }
    }

    /** Decodes a 4-byte ID3v2 synchsafe integer at [offset]. */
    private fun decodeSynchsafeInt(bytes: ByteArray, offset: Int): Int {
        return ((bytes[offset].toInt() and 0x7F) shl 21) or
            ((bytes[offset + 1].toInt() and 0x7F) shl 14) or
            ((bytes[offset + 2].toInt() and 0x7F) shl 7) or
            (bytes[offset + 3].toInt() and 0x7F)
    }

    /** Decodes a 4-byte big-endian integer at [offset]. */
    private fun decodeBigEndianInt(bytes: ByteArray, offset: Int): Int {
        return ((bytes[offset].toInt() and 0xFF) shl 24) or
            ((bytes[offset + 1].toInt() and 0xFF) shl 16) or
            ((bytes[offset + 2].toInt() and 0xFF) shl 8) or
            (bytes[offset + 3].toInt() and 0xFF)
    }

    /** Writes a 4-byte big-endian integer to [out]. */
    private fun writeBigEndianInt(out: ByteArrayOutputStream, value: Int) {
        out.write((value shr 24) and 0xFF)
        out.write((value shr 16) and 0xFF)
        out.write((value shr 8) and 0xFF)
        out.write(value and 0xFF)
    }

    /** Writes a 4-byte ID3v2 synchsafe integer to [out]. */
    private fun writeSynchsafeInt(out: ByteArrayOutputStream, value: Int) {
        out.write((value shr 21) and 0x7F)
        out.write((value shr 14) and 0x7F)
        out.write((value shr 7) and 0x7F)
        out.write(value and 0x7F)
    }

    /** Parsed metadata header state containing the tag version, audio start offset, and preserved frames. */
    private data class ParsedId3Tag(
        val majorVersion: Int,
        val audioOffset: Int,
        val preservedFrames: List<ByteArray>,
    )
}
