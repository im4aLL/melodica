import 'package:flutter/material.dart';

import '../../../core/platform/media_storage/media_storage_models.dart';

/// Displays a concise floating [SnackBar] using [messenger] when mounted.
void showFloatingLibrarySnackBar(
  ScaffoldMessengerState? messenger,
  String message,
) {
  if (messenger == null || !messenger.mounted) {
    return;
  }

  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 2),
    ),
  );
}

/// Formats a user-facing summary message for a completed
/// [LocalAudioImportResult].
String formatLocalAudioImportFeedback(LocalAudioImportResult result) {
  final int imported = result.importedCount;
  final String songWord = imported == 1 ? 'song' : 'songs';

  if (result.insufficientStorage) {
    if (imported > 0) {
      return 'Added $imported $songWord before device storage ran low';
    }
    return 'Not enough storage space to import into Music/Melodica/';
  }

  if (imported == 0) {
    if (result.skippedAlreadyInLibraryCount > 0 &&
        result.failedCount == 0 &&
        result.skippedUnsupportedCount == 0) {
      return result.skippedAlreadyInLibraryCount == 1
          ? 'Selected file is already in Music/Melodica/'
          : 'Selected files are already in Music/Melodica/';
    }
    if (result.skippedUnsupportedCount > 0 && result.failedCount == 0) {
      return 'No supported audio files were imported';
    }
    return 'Could not import the selected audio files';
  }

  final List<String> details = <String>[];
  if (result.deletedSourceCount > 0 && result.failedSourceDeleteCount == 0) {
    final String origWord =
        result.deletedSourceCount == 1 ? 'original' : 'originals';
    details.add('deleted ${result.deletedSourceCount} $origWord');
  } else if (result.failedSourceDeleteCount > 0) {
    final String origWord =
        result.failedSourceDeleteCount == 1 ? 'original' : 'originals';
    details.add(
      '${result.failedSourceDeleteCount} $origWord could not be deleted',
    );
  }

  if (result.skippedAlreadyInLibraryCount > 0) {
    details.add('${result.skippedAlreadyInLibraryCount} already in library');
  }

  if (result.failedCount > 0) {
    details.add('${result.failedCount} failed');
  }

  if (details.isEmpty) {
    return 'Added $imported $songWord to Music/Melodica/';
  }

  return 'Added $imported $songWord (${details.join(', ')})';
}
