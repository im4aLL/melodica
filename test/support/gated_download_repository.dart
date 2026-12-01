import 'dart:async';

import 'package:melodica/core/database/download_repository.dart';

/// [DownloadRepository] fake that can hold progress writes open until the test
/// releases a [Completer], so `flushPendingWrites()` can be observed as a real
/// contract instead of a timing workaround.
class GatedDownloadRepository extends DownloadRepository {
  /// Creates a [GatedDownloadRepository] over the real [database] handle.
  GatedDownloadRepository(super.database);

  Completer<void>? _progressGate;
  int _progressWriteCount = 0;

  /// Number of [updateProgress] invocations observed so far.
  int get progressWriteCount => _progressWriteCount;

  /// Gates subsequent [updateProgress] calls behind a fresh [Completer].
  ///
  /// Returns the gate so the test can decide exactly when the write settles.
  Completer<void> gateProgressWrites() {
    final Completer<void> gate = Completer<void>();
    _progressGate = gate;
    return gate;
  }

  /// Releases the active progress gate so blocked writes complete normally.
  void releaseProgressWrites() {
    final Completer<void>? gate = _progressGate;
    _progressGate = null;

    if (gate != null && !gate.isCompleted) {
      gate.complete();
    }
  }

  @override
  Future<bool> updateProgress(
    String id, {
    required double progress,
    required int bytesReceived,
    int? totalBytes,
  }) async {
    _progressWriteCount += 1;

    final Completer<void>? gate = _progressGate;

    if (gate != null) {
      await gate.future;
    }

    return super.updateProgress(
      id,
      progress: progress,
      bytesReceived: bytesReceived,
      totalBytes: totalBytes,
    );
  }
}
