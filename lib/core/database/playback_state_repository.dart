import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../models/playback_state.dart';
import 'melodica_database.dart';
import 'melodica_schema.dart';

/// Typed SQLite repository managing the single-row `playback_state` table for
/// cold-start queue restoration and car auto-resume.
class PlaybackStateRepository {
  /// Creates a [PlaybackStateRepository] backed by [database].
  const PlaybackStateRepository(this._database);

  static const int _singletonRowId = 1;

  final MelodicaDatabase _database;

  /// Persists [state] into the single-row `playback_state` table (`id = 1`),
  /// overwriting any previously saved snapshot.
  Future<void> savePlaybackState(PersistedPlaybackState state) async {
    final Database db = await _database.open();
    final int clampedPositionMs =
        state.position.isNegative ? 0 : state.position.inMilliseconds;

    await db.rawInsert(
      '''
      INSERT INTO ${MelodicaSchema.playbackStateTable} (
        id,
        current_track_id,
        position_ms,
        shuffle_enabled,
        repeat_mode,
        queue_track_ids_json,
        updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        current_track_id = excluded.current_track_id,
        position_ms = excluded.position_ms,
        shuffle_enabled = excluded.shuffle_enabled,
        repeat_mode = excluded.repeat_mode,
        queue_track_ids_json = excluded.queue_track_ids_json,
        updated_at = excluded.updated_at
      ''',
      <Object?>[
        _singletonRowId,
        state.currentTrackId,
        clampedPositionMs,
        state.isShuffleEnabled ? 1 : 0,
        _encodeRepeatMode(state.repeatMode),
        jsonEncode(state.queueTrackIds),
        state.updatedAt.millisecondsSinceEpoch,
      ],
    );
  }

  /// Updates only `current_track_id`, `position_ms`, and `updated_at` on the
  /// existing `playback_state` row (`id = 1`) without re-encoding or rewriting
  /// `queue_track_ids_json`, `shuffle_enabled`, or `repeat_mode`.
  ///
  /// Returns `true` when the singleton row existed and was updated, or `false`
  /// when no full playback snapshot has been persisted yet.
  Future<bool> savePosition({
    required String? currentTrackId,
    required Duration position,
    required DateTime updatedAt,
  }) async {
    final Database db = await _database.open();
    final int clampedPositionMs =
        position.isNegative ? 0 : position.inMilliseconds;

    final int updated = await db.update(
      MelodicaSchema.playbackStateTable,
      <String, Object?>{
        'current_track_id': currentTrackId,
        'position_ms': clampedPositionMs,
        'updated_at': updatedAt.millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: const <Object?>[_singletonRowId],
    );

    return updated > 0;
  }

  /// Loads the persisted [PersistedPlaybackState], returning `null` if no
  /// playback snapshot has been saved yet.
  Future<PersistedPlaybackState?> loadPlaybackState() async {
    final Database db = await _database.open();
    final List<Map<String, Object?>> rows = await db.query(
      MelodicaSchema.playbackStateTable,
      where: 'id = ?',
      whereArgs: const <Object?>[_singletonRowId],
      limit: 1,
    );

    if (rows.isEmpty) {
      return null;
    }

    return _stateFromRow(rows.first);
  }

  /// Clears any persisted playback snapshot from `playback_state`.
  Future<void> clearPlaybackState() async {
    final Database db = await _database.open();
    await db.delete(
      MelodicaSchema.playbackStateTable,
      where: 'id = ?',
      whereArgs: const <Object?>[_singletonRowId],
    );
  }

  /// Maps a raw `playback_state` [row] into a [PersistedPlaybackState].
  static PersistedPlaybackState _stateFromRow(Map<String, Object?> row) {
    final int rawPositionMs = (row['position_ms'] as int?) ?? 0;

    return PersistedPlaybackState(
      currentTrackId: row['current_track_id'] as String?,
      queueTrackIds: _decodeQueueIds(row['queue_track_ids_json'] as String?),
      position: Duration(milliseconds: rawPositionMs < 0 ? 0 : rawPositionMs),
      isShuffleEnabled: ((row['shuffle_enabled'] as int?) ?? 0) != 0,
      repeatMode: _decodeRepeatMode(row['repeat_mode'] as String?),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        row['updated_at']! as int,
      ),
    );
  }

  /// Decodes `queue_track_ids_json` defensively into an unmodifiable list.
  static List<String> _decodeQueueIds(String? rawJson) {
    if (rawJson == null || rawJson.trim().isEmpty) {
      return const <String>[];
    }

    try {
      final Object? decoded = jsonDecode(rawJson);

      if (decoded is List<Object?>) {
        return List<String>.unmodifiable(decoded.whereType<String>());
      }
    } on FormatException {
      return const <String>[];
    }

    return const <String>[];
  }

  /// Serializes [mode] into its canonical SQLite string representation.
  static String _encodeRepeatMode(PlaybackRepeatMode mode) {
    return switch (mode) {
      PlaybackRepeatMode.off => 'off',
      PlaybackRepeatMode.all => 'all',
      PlaybackRepeatMode.one => 'one',
    };
  }

  /// Deserializes [raw] into a [PlaybackRepeatMode], defaulting to
  /// [PlaybackRepeatMode.off] for unknown values.
  static PlaybackRepeatMode _decodeRepeatMode(String? raw) {
    return switch (raw) {
      'all' => PlaybackRepeatMode.all,
      'one' => PlaybackRepeatMode.one,
      _ => PlaybackRepeatMode.off,
    };
  }
}
