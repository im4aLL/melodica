import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/album_palette.dart';
import 'artwork_palette_extractor.dart';

/// Result of caching a downscaled album artwork thumbnail and extracting its
/// color palette.
@immutable
class CachedArtworkResult {
  /// Creates a [CachedArtworkResult].
  const CachedArtworkResult({
    required this.cachePath,
    required this.palette,
  });

  /// Local filesystem path to the cached downscaled thumbnail file.
  final String cachePath;

  /// Extracted dominant/accent [AlbumPalette], if pixel decoding succeeded.
  final AlbumPalette? palette;
}

/// Processed downscaled PNG bytes and extracted [AlbumPalette].
@immutable
class ProcessedArtwork {
  /// Creates a [ProcessedArtwork].
  const ProcessedArtwork({
    required this.pngBytes,
    required this.palette,
  });

  /// Downscaled PNG-encoded artwork bytes.
  final Uint8List pngBytes;

  /// Extracted dominant/accent [AlbumPalette], if pixel extraction succeeded.
  final AlbumPalette? palette;
}

/// Callback signature for decoding, downscaling, and extracting an
/// [AlbumPalette] from raw embedded artwork bytes.
typedef ArtworkImageProcessor = Future<ProcessedArtwork?> Function(
  Uint8List rawBytes, {
  required int maxDimension,
  required String label,
});

/// Decodes, downscales, deduplicates, and caches embedded album artwork
/// thumbnails in app cache storage while extracting dominant/accent palettes.
class ArtworkCacheService {
  /// Creates an [ArtworkCacheService].
  ///
  /// [cacheDirectoryProvider] and [imageProcessor] may be injected in tests to
  /// avoid platform `path_provider` or `dart:ui` raster-thread dependencies.
  ArtworkCacheService({
    Future<Directory> Function()? cacheDirectoryProvider,
    this.imageProcessor,
    this.maxDimension = 512,
  }) : _cacheDirectoryProvider =
            cacheDirectoryProvider ?? getApplicationCacheDirectory;

  /// Subdirectory inside the application cache directory for thumbnails.
  static const String cacheSubdirectory = 'artwork_cache';

  /// Maximum pixel width/height for cached artwork thumbnails.
  final int maxDimension;

  final Future<Directory> Function() _cacheDirectoryProvider;

  /// Optional custom image processor for downscaling and palette extraction.
  final ArtworkImageProcessor? imageProcessor;

  final Map<String, CachedArtworkResult> _memoryCache =
      <String, CachedArtworkResult>{};
  int _tempSequence = 0;

  /// Caches a downscaled thumbnail for [artworkBytes] (deduplicated by content
  /// hash) and extracts an [AlbumPalette].
  ///
  /// Returns `null` when [artworkBytes] is empty or cannot be decoded.
  Future<CachedArtworkResult?> cacheArtworkAndExtractPalette(
    Uint8List artworkBytes, {
    String label = 'Extracted Artwork',
  }) async {
    if (artworkBytes.isEmpty) {
      return null;
    }

    final String hash = computeContentHash(artworkBytes);
    final CachedArtworkResult? memCached = _memoryCache[hash];
    if (memCached != null && await File(memCached.cachePath).exists()) {
      return memCached;
    }

    final Directory artDir = await _ensureCacheDirectory();
    final String filePath = p.join(artDir.path, 'art_$hash.png');
    final File targetFile = File(filePath);

    final CachedArtworkResult? diskHit =
        await _tryReadExistingCache(targetFile, label: label);
    if (diskHit != null) {
      _memoryCache[hash] = diskHit;
      return diskHit;
    }

    final ProcessedArtwork? processed =
        await _processArtwork(artworkBytes, label: label);
    if (processed == null) {
      return null;
    }

    await _writeAtomically(artDir, filePath, hash, processed.pngBytes);

    final CachedArtworkResult result = CachedArtworkResult(
      cachePath: filePath,
      palette: processed.palette,
    );
    _memoryCache[hash] = result;
    return result;
  }

  /// Computes a deterministic 64-bit FNV-1a hex digest for [bytes] so
  /// identical cover art across tracks deduplicates to one file.
  static String computeContentHash(Uint8List bytes) {
    int hashHigh = 0xcbf29ce4;
    int hashLow = 0x84222325;

    for (final int byte in bytes) {
      hashLow ^= byte;
      final int nextLow = (hashLow * 0x01000193) & 0xffffffff;
      final int nextHigh =
          ((hashHigh ^ (nextLow >> 16)) * 0x01000193) & 0xffffffff;
      hashLow = nextLow;
      hashHigh = nextHigh;
    }

    final String highHex = hashHigh.toRadixString(16).padLeft(8, '0');
    final String lowHex = hashLow.toRadixString(16).padLeft(8, '0');
    return '$highHex$lowHex';
  }

  /// Ensures the `artwork_cache` directory exists and returns it.
  Future<Directory> _ensureCacheDirectory() async {
    final Directory cacheRoot = await _cacheDirectoryProvider();
    final Directory artDir = Directory(p.join(cacheRoot.path, cacheSubdirectory));
    if (!await artDir.exists()) {
      await artDir.create(recursive: true);
    }
    return artDir;
  }

  /// Reads an existing cached thumbnail on disk, deleting and returning `null`
  /// if the file is empty or corrupt so the caller can regenerate it.
  Future<CachedArtworkResult?> _tryReadExistingCache(
    File targetFile, {
    required String label,
  }) async {
    if (!await targetFile.exists()) {
      return null;
    }

    try {
      if (await targetFile.length() == 0) {
        await targetFile.delete();
        return null;
      }

      final Uint8List existingBytes = await targetFile.readAsBytes();
      final AlbumPalette? palette = imageProcessor != null
          ? (await imageProcessor!(
              existingBytes,
              maxDimension: maxDimension,
              label: label,
            ))
              ?.palette
          : await _extractPaletteFromImageBytes(existingBytes, label: label);

      if (palette == null) {
        await targetFile.delete();
        return null;
      }

      return CachedArtworkResult(
        cachePath: targetFile.path,
        palette: palette,
      );
    } catch (_) {
      try {
        if (await targetFile.exists()) {
          await targetFile.delete();
        }
      } catch (_) {
        // Ignore cleanup failures.
      }
      return null;
    }
  }

  /// Writes [bytes] to a temporary file in [artDir] and atomically renames it
  /// to [targetPath].
  Future<void> _writeAtomically(
    Directory artDir,
    String targetPath,
    String hash,
    Uint8List bytes,
  ) async {
    final int seq = _tempSequence++;
    final File tempFile = File(p.join(artDir.path, 'art_${hash}_$seq.tmp'));
    try {
      await tempFile.writeAsBytes(bytes, flush: true);
      await tempFile.rename(targetPath);
    } catch (_) {
      try {
        if (await tempFile.exists()) {
          await tempFile.delete();
        }
      } catch (_) {
        // Ignore cleanup failures.
      }
      rethrow;
    }
  }

  /// Processes [artworkBytes] via [imageProcessor] or [_downscaleAndExtract].
  Future<ProcessedArtwork?> _processArtwork(
    Uint8List artworkBytes, {
    required String label,
  }) {
    if (imageProcessor != null) {
      return imageProcessor!(
        artworkBytes,
        maxDimension: maxDimension,
        label: label,
      );
    }
    return _downscaleAndExtract(artworkBytes, label: label);
  }

  /// Inspects encoded dimensions without full-res decoding, decodes once at
  /// target size, encodes as PNG, and extracts an [AlbumPalette].
  Future<ProcessedArtwork?> _downscaleAndExtract(
    Uint8List rawBytes, {
    required String label,
  }) async {
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? image;

    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(rawBytes);
      descriptor = await ui.ImageDescriptor.encoded(buffer);

      final int srcWidth = descriptor.width;
      final int srcHeight = descriptor.height;
      if (srcWidth <= 0 || srcHeight <= 0) {
        return null;
      }

      final int longest = math.max(srcWidth, srcHeight);
      final double scale = longest > maxDimension ? maxDimension / longest : 1.0;
      final int targetWidth = math.max(1, (srcWidth * scale).round());
      final int targetHeight = math.max(1, (srcHeight * scale).round());

      codec = await descriptor.instantiateCodec(
        targetWidth: targetWidth,
        targetHeight: targetHeight,
      );
      final ui.FrameInfo frame = await codec.getNextFrame();
      image = frame.image;

      final ByteData? pngData =
          await image.toByteData(format: ui.ImageByteFormat.png);
      if (pngData == null) {
        return null;
      }

      final ByteData? rgbaData =
          await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final AlbumPalette? palette = rgbaData == null
          ? null
          : ArtworkPaletteExtractor.extractFromRgba(
              rgbaBytes: rgbaData.buffer.asUint8List(),
              width: image.width,
              height: image.height,
              label: label,
            );

      return ProcessedArtwork(
        pngBytes: pngData.buffer.asUint8List(),
        palette: palette,
      );
    } catch (_) {
      return null;
    } finally {
      image?.dispose();
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
    }
  }

  /// Extracts an [AlbumPalette] from already-cached PNG/image [bytes].
  Future<AlbumPalette?> _extractPaletteFromImageBytes(
    Uint8List bytes, {
    required String label,
  }) async {
    ui.Codec? codec;
    ui.Image? image;

    try {
      codec = await ui.instantiateImageCodec(bytes);
      final ui.FrameInfo frame = await codec.getNextFrame();
      image = frame.image;
      final ByteData? rgbaData =
          await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (rgbaData == null) {
        return null;
      }
      return ArtworkPaletteExtractor.extractFromRgba(
        rgbaBytes: rgbaData.buffer.asUint8List(),
        width: image.width,
        height: image.height,
        label: label,
      );
    } catch (_) {
      return null;
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }
}
