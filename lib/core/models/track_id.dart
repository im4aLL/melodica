/// Derives a deterministic [Track.id] from storage identifiers in priority
/// order: [mediaStoreId], [filePath], [contentUri], and finally [fileName].
///
/// Shared between `LibrarySyncService` and `DownloadSaveCoordinator` so saved
/// downloads and rescanned library files always resolve to the same track ID.
String deriveDeterministicTrackId({
  required String fileName,
  int? mediaStoreId,
  String? filePath,
  String? contentUri,
}) {
  if (mediaStoreId != null) {
    return 'ms_$mediaStoreId';
  }

  if (filePath != null && filePath.isNotEmpty) {
    return 'fp_${_fnv1aHex(filePath)}';
  }

  if (contentUri != null && contentUri.isNotEmpty) {
    return 'uri_${_fnv1aHex(contentUri)}';
  }

  return 'fn_${_fnv1aHex(fileName)}';
}

/// Computes a deterministic 31-bit FNV-1a hex digest for stable track IDs.
String _fnv1aHex(String input) {
  int hash = 0x811c9dc5;

  for (final int unit in input.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }

  return hash.toRadixString(16).padLeft(8, '0');
}
