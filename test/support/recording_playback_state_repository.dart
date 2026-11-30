import 'package:melodica/core/database/melodica_database.dart';
import 'package:melodica/core/database/playback_state_repository.dart';
import 'package:melodica/core/models/playback_state.dart';

/// In-memory [PlaybackStateRepository] double that records every save without
/// ever opening a SQLite connection.
///
/// Overrides [savePlaybackState], [savePosition], and [loadPlaybackState] so
/// tests can inject persisted snapshots, count full and position-only writes,
/// and force load/save failures deterministically.
class RecordingPlaybackStateRepository extends PlaybackStateRepository {
  /// Creates a recording repository, optionally pre-seeded with [stored].
  RecordingPlaybackStateRepository({this.stored}) : super(MelodicaDatabase());

  /// Persisted snapshot returned by [loadPlaybackState] and updated on save.
  PersistedPlaybackState? stored;

  /// Ordered log of every snapshot passed to [savePlaybackState] or updated
  /// via [savePosition].
  final List<PersistedPlaybackState> saves = <PersistedPlaybackState>[];

  /// Number of full-row [savePlaybackState] invocations.
  int fullSaveCount = 0;

  /// Number of position-only [savePosition] invocations.
  int positionSaveCount = 0;

  /// Number of [loadPlaybackState] invocations.
  int loadCount = 0;

  /// Number of [clearPlaybackState] invocations.
  int clearCount = 0;

  /// When non-null, [loadPlaybackState] throws this error.
  Object? loadError;

  /// When non-null, [savePlaybackState] throws this error.
  Object? saveError;

  @override
  Future<void> savePlaybackState(PersistedPlaybackState state) async {
    final Object? error = saveError;

    if (error != null) {
      throw error;
    }

    fullSaveCount++;
    saves.add(state);
    stored = state;
  }

  @override
  Future<bool> savePosition({
    required String? currentTrackId,
    required Duration position,
    required DateTime updatedAt,
  }) async {
    final Object? error = saveError;

    if (error != null) {
      throw error;
    }

    final PersistedPlaybackState? existing = stored;

    if (existing == null) {
      return false;
    }

    positionSaveCount++;
    final PersistedPlaybackState updated = PersistedPlaybackState(
      currentTrackId: currentTrackId,
      queueTrackIds: existing.queueTrackIds,
      position: position.isNegative ? Duration.zero : position,
      isShuffleEnabled: existing.isShuffleEnabled,
      repeatMode: existing.repeatMode,
      updatedAt: updatedAt,
    );
    saves.add(updated);
    stored = updated;
    return true;
  }

  @override
  Future<PersistedPlaybackState?> loadPlaybackState() async {
    loadCount++;

    final Object? error = loadError;

    if (error != null) {
      throw error;
    }

    return stored;
  }

  @override
  Future<void> clearPlaybackState() async {
    clearCount++;
    stored = null;
  }
}
