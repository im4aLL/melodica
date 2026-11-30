import '../../models/playback_state.dart';
import '../../models/track.dart';
import 'audio_engine_models.dart';

/// Platform boundary for native-backed audio playback, gapless queue control,
/// audio focus handling, system media notifications, and car browse hooks.
///
/// Android v1 implements this interface with `just_audio`, `audio_session`, and
/// `audio_service` (`MediaBrowserService` + AVRCP + Android Auto). Future iOS
/// builds can implement the same contract atop `AVAudioSession` and CarPlay.
abstract interface class AudioSessionController {
  /// Latest synchronous snapshot of the active queue and transport state.
  PlaybackQueueState get currentState;

  /// Broadcast stream emitting transport, queue, shuffle, and repeat updates.
  Stream<PlaybackQueueState> get stateStream;

  /// Broadcast stream emitting live playback position updates for seek bars.
  Stream<Duration> get positionStream;

  /// Broadcast stream emitting recoverable track load/decode failures.
  Stream<AudioPlaybackFailure> get playbackFailureStream;

  /// Initializes the underlying audio session, configures audio focus rules
  /// (call pause, noisy-output pause, navigation ducking), and attaches an
  /// optional [browseDelegate] for car media browsing.
  Future<void> initialize({MediaBrowseCatalogDelegate? browseDelegate});

  /// Replaces the active playback queue with [queue], positioning at
  /// [initialIndex] and [initialPosition], and starts playback when [autoPlay]
  /// is `true`.
  ///
  /// When [preserveShuffleOrder] is `true`, the initial shuffle order matches
  /// the exact order of [queue] rather than randomizing on load, allowing
  /// cold-start restoration to reproduce a persisted shuffled queue exactly.
  Future<void> loadQueue(
    List<Track> queue, {
    int initialIndex = 0,
    Duration initialPosition = Duration.zero,
    bool autoPlay = true,
    bool preserveShuffleOrder = false,
  });

  /// Starts or resumes audio playback.
  Future<void> play();

  /// Pauses audio playback while retaining audio session state.
  Future<void> pause();

  /// Stops playback and clears the active queue and notification.
  Future<void> stop();

  /// Seeks within the active track to [position].
  Future<void> seekTo(Duration position);

  /// Advances to the next track in the active queue.
  Future<void> skipToNext();

  /// Restarts the current track when elapsed position exceeds 3 seconds, or
  /// steps back to the previous track otherwise.
  Future<void> skipToPrevious();

  /// Jumps directly to the track at [index] in the active queue.
  Future<void> skipToQueueIndex(int index);

  /// Enables or disables shuffle mode on the active queue.
  ///
  /// When [reshuffle] is `true` (the default) and [enabled] is `true`, the
  /// player generates a fresh random shuffle order. Pass `reshuffle: false`
  /// when restoring a persisted shuffled queue whose order was already loaded
  /// with `preserveShuffleOrder: true`.
  Future<void> setShuffleEnabled(bool enabled, {bool reshuffle = true});

  /// Updates the repeat mode (`off`, `all`, or `one`) on the active queue.
  Future<void> setRepeatMode(PlaybackRepeatMode repeatMode);

  /// Inserts [track] immediately after the currently playing queue item.
  Future<void> playNext(Track track);

  /// Appends [track] to the end of the active playback queue.
  Future<void> addToQueue(Track track);

  /// Moves a queued item from [oldIndex] to [newIndex] without interrupting
  /// playback of the current track.
  Future<void> reorderQueueItem(int oldIndex, int newIndex);

  /// Removes the queued item at [index].
  Future<void> removeQueueItemAt(int index);

  /// Notifies connected car browse clients (Android Auto / CarPlay) that the
  /// children under [parentNodeId] have changed.
  Future<void> notifyBrowseChildrenChanged(String parentNodeId);

  /// Releases native player, audio focus, and stream resources.
  Future<void> dispose();
}
