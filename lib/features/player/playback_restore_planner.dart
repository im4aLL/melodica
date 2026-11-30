import 'package:flutter/foundation.dart';

import '../../core/models/playback_state.dart';
import '../../core/models/track.dart';

/// Resolved cold-start playback plan produced after filtering out tracks that
/// no longer exist in the local library.
@immutable
class RestoredPlaybackPlan {
  /// Creates an immutable [RestoredPlaybackPlan].
  const RestoredPlaybackPlan({
    required this.queue,
    required this.initialIndex,
    required this.initialPosition,
    required this.isShuffleEnabled,
    required this.repeatMode,
  });

  /// Surviving ordered tracks to load into the playback queue in persisted
  /// effective playback order.
  final List<Track> queue;

  /// Zero-based index into [queue] for the active track to position at.
  final int initialIndex;

  /// Clamped playback timestamp within `queue[initialIndex]`.
  final Duration initialPosition;

  /// Restored shuffle setting.
  final bool isShuffleEnabled;

  /// Restored repeat mode setting.
  final PlaybackRepeatMode repeatMode;
}

/// Pure planning helpers that reconcile a [PersistedPlaybackState] against the
/// currently available local library tracks on app cold start.
abstract final class PlaybackRestorePlanner {
  /// Collects all unique track IDs referenced by [saved] in queue order,
  /// appending `currentTrackId` when absent from `queueTrackIds`.
  static List<String> collectCandidateIds(PersistedPlaybackState saved) {
    final List<String> ids = <String>[];
    final Set<String> seen = <String>{};

    for (final String id in saved.queueTrackIds) {
      if (seen.add(id)) {
        ids.add(id);
      }
    }

    final String? currentId = saved.currentTrackId;

    if (currentId != null && seen.add(currentId)) {
      ids.add(currentId);
    }

    return ids;
  }

  /// Filters [saved] down to tracks present in [resolvedTracks] while
  /// preserving persisted queue order and deduplicating repeated IDs.
  static List<Track> filterSurvivingQueue(
    PersistedPlaybackState saved,
    List<Track> resolvedTracks,
  ) {
    final Map<String, Track> byId = <String, Track>{
      for (final Track track in resolvedTracks) track.id: track,
    };

    final List<Track> surviving = <Track>[];
    final Set<String> added = <String>{};

    for (final String id in saved.queueTrackIds) {
      final Track? track = byId[id];

      if (track != null && added.add(id)) {
        surviving.add(track);
      }
    }

    if (surviving.isEmpty && saved.currentTrackId != null) {
      final Track? current = byId[saved.currentTrackId];

      if (current != null) {
        surviving.add(current);
      }
    }

    return surviving;
  }

  /// Computes the restored queue index and clamped playback position within
  /// [survivingQueue].
  ///
  /// When the previously active track survived, clamps `saved.position` to its
  /// duration. When the previously active track was deleted, positions at the
  /// first surviving track that originally followed it (or index `0`) at
  /// [Duration.zero].
  static ({int initialIndex, Duration initialPosition}) resolveRestoreTarget(
    PersistedPlaybackState saved,
    List<Track> survivingQueue,
  ) {
    final String? savedCurrentId = saved.currentTrackId;

    if (savedCurrentId != null) {
      final int exactIndex = survivingQueue.indexWhere(
        (Track track) => track.id == savedCurrentId,
      );

      if (exactIndex >= 0) {
        final Track activeTrack = survivingQueue[exactIndex];
        Duration clampedPosition = saved.position.isNegative
            ? Duration.zero
            : saved.position;

        if (activeTrack.duration > Duration.zero &&
            clampedPosition > activeTrack.duration) {
          clampedPosition = activeTrack.duration;
        }

        return (initialIndex: exactIndex, initialPosition: clampedPosition);
      }

      final int oldCurrentIndex = saved.queueTrackIds.indexOf(savedCurrentId);

      if (oldCurrentIndex >= 0) {
        for (
          int i = oldCurrentIndex + 1;
          i < saved.queueTrackIds.length;
          i++
        ) {
          final int nextSurvivingIndex = survivingQueue.indexWhere(
            (Track track) => track.id == saved.queueTrackIds[i],
          );

          if (nextSurvivingIndex >= 0) {
            return (
              initialIndex: nextSurvivingIndex,
              initialPosition: Duration.zero,
            );
          }
        }
      }
    }

    return (initialIndex: 0, initialPosition: Duration.zero);
  }
}
