import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';

import '../../models/playback_state.dart';
import '../../models/track.dart';
import 'audio_engine_models.dart';
import 'audio_focus_manager.dart';
import 'audio_player_adapter.dart';
import 'audio_service_state_mapper.dart';
import 'audio_source_resolver.dart';

/// Foreground `audio_service` handler backed by [AudioPlayerAdapter] and
/// [AudioFocusManager].
///
/// Bridges Android lock-screen controls, media notification actions, wired and
/// Bluetooth headset media buttons, gapless playlist playback, and car browse
/// callbacks to Melodica's playback state.
class MelodicaAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  /// Creates a [MelodicaAudioHandler] with optional injected collaborators.
  MelodicaAudioHandler({
    AudioPlayerAdapter? player,
    this._sourceResolver = const AudioSourceResolver(),
    this._stateMapper = const AudioServiceStateMapper(),
    AudioSessionAdapter? sessionAdapter,
    this.browseDelegate,
    this.onPlaybackFailure,
  }) : _player = player ?? JustAudioPlayerAdapter() {
    _focusManager = AudioFocusManager(
      isPlaying: () => _player.playing,
      onPause: _player.pause,
      onResume: _resumeFromFocus,
      onSetVolume: _player.setVolume,
      sessionAdapter: sessionAdapter,
    );
    _attachPlayerListeners();
  }

  /// Elapsed playback threshold above which Previous restarts the active track.
  static const Duration previousRestartThreshold = Duration(seconds: 3);

  final AudioPlayerAdapter _player;
  final AudioSourceResolver _sourceResolver;
  final AudioServiceStateMapper _stateMapper;
  late final AudioFocusManager _focusManager;

  /// Optional callback invoked when a track fails to resolve or decode.
  final void Function(AudioPlaybackFailure failure)? onPlaybackFailure;

  /// Optional delegate supplying car media browse nodes and media-ID playback.
  MediaBrowseCatalogDelegate? browseDelegate;

  final List<Track> _tracks = <Track>[];
  final List<StreamSubscription<dynamic>> _subscriptions =
      <StreamSubscription<dynamic>>[];
  Future<void>? _pendingAutoResumeFuture;
  int _consecutiveDecodeFailures = 0;

  /// Live playback position stream from the underlying audio player.
  Stream<Duration> get positionStream => _player.positionStream;

  /// Ordered snapshot of tracks currently loaded in the gapless playlist.
  List<Track> get loadedTracks => List<Track>.unmodifiable(_tracks);

  /// Current active playlist index reported by the player, or `-1` when idle.
  int get currentQueueIndex {
    final int? index = _player.currentIndex;

    if (index == null || index < 0 || index >= _tracks.length) {
      return -1;
    }

    return index;
  }

  /// Current immutable [PlaybackQueueState] snapshot in effective play order.
  PlaybackQueueState get currentQueueState {
    return _stateMapper.toQueueState(
      tracks: _tracks,
      currentIndex: currentQueueIndex,
      effectiveIndices: _player.effectiveIndices,
      position: _player.position,
      isPlaying: _player.playing,
      isShuffleEnabled: _player.shuffleModeEnabled,
      loopMode: _player.loopMode,
    );
  }

  /// Initializes the audio session focus rules for music playback.
  Future<void> initializeFocus() => _focusManager.initialize();

  /// Replaces the active gapless playlist with [tracks] starting at
  /// [initialIndex] and [initialPosition].
  ///
  /// When [preserveShuffleOrder] is `true`, initializes the player's shuffle
  /// order using [PreservedInitialShuffleOrder] so restoring a persisted
  /// shuffled queue preserves the exact saved effective order.
  Future<void> loadTracks(
    List<Track> tracks, {
    int initialIndex = 0,
    Duration initialPosition = Duration.zero,
    bool autoPlay = true,
    bool preserveShuffleOrder = false,
  }) async {
    final int requestedIndex = tracks.isEmpty
        ? -1
        : initialIndex.clamp(0, tracks.length - 1);

    final List<Track> playableTracks = <Track>[];
    final List<AudioSource> sources = <AudioSource>[];
    final List<MediaItem> mediaItems = <MediaItem>[];
    final List<Track> skippedOtherTracks = <Track>[];
    Track? skippedRequestedTrack;
    int? exactResolvedIndex;
    int? firstPlayableAfterRequested;
    int? lastPlayableBeforeRequested;

    for (int i = 0; i < tracks.length; i++) {
      final Track track = tracks[i];
      final AudioSource? source = _sourceResolver.buildAudioSource(track);

      if (source == null) {
        if (i == requestedIndex) {
          skippedRequestedTrack = track;
        } else {
          skippedOtherTracks.add(track);
        }

        continue;
      }

      final int playableIdx = playableTracks.length;

      if (i == requestedIndex) {
        exactResolvedIndex = playableIdx;
      } else if (i > requestedIndex && firstPlayableAfterRequested == null) {
        firstPlayableAfterRequested = playableIdx;
      } else if (i < requestedIndex) {
        lastPlayableBeforeRequested = playableIdx;
      }

      playableTracks.add(track);
      sources.add(source);
      mediaItems.add(_sourceResolver.buildMediaItem(track));
    }

    if (playableTracks.isEmpty) {
      if (skippedRequestedTrack != null) {
        onPlaybackFailure?.call(
          AudioPlaybackFailure(
            trackId: skippedRequestedTrack.id,
            message:
                'Unable to play "${skippedRequestedTrack.title}": unsupported or missing file.',
          ),
        );
      }

      for (final Track skipped in skippedOtherTracks) {
        onPlaybackFailure?.call(
          AudioPlaybackFailure(
            trackId: skipped.id,
            message:
                'Unable to play "${skipped.title}": unsupported or missing file.',
          ),
        );
      }

      await stop();
      return;
    }

    final int targetIndex =
        exactResolvedIndex ??
        firstPlayableAfterRequested ??
        lastPlayableBeforeRequested ??
        0;

    if (skippedRequestedTrack != null) {
      final Track startedTrack = playableTracks[targetIndex];
      onPlaybackFailure?.call(
        AudioPlaybackFailure(
          trackId: skippedRequestedTrack.id,
          message:
              'Unable to play "${skippedRequestedTrack.title}". Playing "${startedTrack.title}" instead.',
        ),
      );
    }

    for (final Track skipped in skippedOtherTracks) {
      onPlaybackFailure?.call(
        AudioPlaybackFailure(
          trackId: skipped.id,
          message: 'Skipped "${skipped.title}": unsupported or missing file.',
        ),
      );
    }

    _consecutiveDecodeFailures = 0;
    _tracks
      ..clear()
      ..addAll(playableTracks);
    mediaItem.add(mediaItems[targetIndex]);

    try {
      await _player.setAudioSources(
        sources,
        initialIndex: targetIndex,
        initialPosition: initialPosition.isNegative
            ? Duration.zero
            : initialPosition,
        preload: true,
        shuffleOrder: preserveShuffleOrder
            ? PreservedInitialShuffleOrder()
            : null,
      );
    } catch (error) {
      final Track activeTrack = _tracks[targetIndex];
      onPlaybackFailure?.call(
        AudioPlaybackFailure(
          trackId: activeTrack.id,
          message: 'Failed to load "${activeTrack.title}": $error',
        ),
      );

      if (!autoPlay) {
        _broadcastPlaybackState();
        return;
      }

      final bool recovered = await _recoverFromInitialLoadFailure(
        sources: sources,
        failedIndex: targetIndex,
        preserveShuffleOrder: preserveShuffleOrder,
      );

      if (!recovered) {
        await stop();
        return;
      }
    }

    _syncQueueMetadata();

    if (autoPlay) {
      await play();
    }
  }

  @override
  Future<void> prepare() async {
    if (_tracks.isEmpty) {
      await _ensureQueueRestored();
    }

    if (_tracks.isNotEmpty) {
      _syncQueueMetadata();
    } else {
      _broadcastPlaybackState();
    }
  }

  @override
  Future<void> prepareFromMediaId(
    String mediaId, [
    Map<String, dynamic>? extras,
  ]) async {
    await prepare();
  }

  @override
  Future<void> play() async {
    if (_tracks.isEmpty) {
      await _ensureQueueRestored();

      if (_tracks.isEmpty) {
        _broadcastPlaybackState();
        onPlaybackFailure?.call(
          const AudioPlaybackFailure(
            trackId: '',
            message: 'No playable tracks are loaded in the queue.',
          ),
        );
        return;
      }
    }

    final bool granted = await _focusManager.activate();

    if (!granted) {
      _broadcastPlaybackState();
      final int activeIndex = currentQueueIndex;
      final String trackId = activeIndex >= 0 ? _tracks[activeIndex].id : '';
      onPlaybackFailure?.call(
        AudioPlaybackFailure(
          trackId: trackId,
          message: 'Audio focus was denied by the system.',
        ),
      );
      return;
    }

    if (_player.processingState == ProcessingState.completed) {
      final List<int> order = _effectiveOrder();
      final int restartIndex = order.isNotEmpty ? order.first : 0;
      await _player.seek(Duration.zero, index: restartIndex);
    }

    _startPlayerPlayback();
  }

  @override
  Future<void> pause() async {
    _focusManager.clearPendingResume();
    await _player.pause();
  }

  @override
  Future<void> click([MediaButton button = MediaButton.media]) async {
    switch (button) {
      case MediaButton.media:
        if (_player.playing) {
          await pause();
        } else {
          await play();
        }
      case MediaButton.next:
        await skipToNext();
      case MediaButton.previous:
        await skipToPrevious();
    }
  }

  @override
  Future<void> stop() async {
    _consecutiveDecodeFailures = 0;
    await _focusManager.deactivate();
    await _player.stop();
    _tracks.clear();
    queue.add(const <MediaItem>[]);
    mediaItem.add(null);
    playbackState.add(_stateMapper.toIdlePlaybackState(playbackState.value));
  }

  @override
  Future<void> seek(Duration position) async {
    final Duration clamped = position.isNegative ? Duration.zero : position;
    await _player.seek(clamped);
  }

  @override
  Future<void> skipToNext() async {
    if (_tracks.isEmpty) {
      await _ensureQueueRestored();

      if (_tracks.isEmpty) {
        return;
      }
    }

    final List<int> order = _effectiveOrder();
    final int posInOrder = order.indexOf(currentQueueIndex);
    final int? targetPlaylistIndex;

    if (posInOrder < 0) {
      targetPlaylistIndex = order.first;
    } else if (posInOrder + 1 < order.length) {
      targetPlaylistIndex = order[posInOrder + 1];
    } else if (_player.loopMode == LoopMode.all) {
      targetPlaylistIndex = order.first;
    } else {
      targetPlaylistIndex = null;
    }

    if (targetPlaylistIndex == null) {
      return;
    }

    await _player.seek(Duration.zero, index: targetPlaylistIndex);
    _syncQueueMetadata();
  }

  @override
  Future<void> skipToPrevious() async {
    if (_tracks.isEmpty) {
      await _ensureQueueRestored();

      if (_tracks.isEmpty) {
        return;
      }
    }

    if (_player.position > previousRestartThreshold) {
      await _player.seek(Duration.zero);
      _broadcastPlaybackState();
      return;
    }

    final List<int> order = _effectiveOrder();
    final int posInOrder = order.indexOf(currentQueueIndex);

    if (posInOrder > 0) {
      await _player.seek(Duration.zero, index: order[posInOrder - 1]);
      _syncQueueMetadata();
      return;
    }

    if (_player.loopMode == LoopMode.all) {
      await _player.seek(Duration.zero, index: order.last);
      _syncQueueMetadata();
      return;
    }

    await _player.seek(Duration.zero);
    _broadcastPlaybackState();
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    final List<int> order = _effectiveOrder();

    if (index < 0 || index >= order.length) {
      return;
    }

    await _player.seek(Duration.zero, index: order[index]);

    if (!_player.playing) {
      await play();
    }
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final bool enabled = shuffleMode != AudioServiceShuffleMode.none;
    await setShuffleEnabled(enabled, reshuffle: true);
  }

  /// Enables or disables shuffle mode on the active playlist.
  ///
  /// When [reshuffle] is `true` and [enabled] is `true`, calls
  /// [AudioPlayerAdapter.shuffle] to randomize the queue. Pass
  /// `reshuffle: false` when restoring a persisted shuffled queue whose order
  /// was already preserved via `preserveShuffleOrder: true`.
  Future<void> setShuffleEnabled(bool enabled, {bool reshuffle = true}) async {
    if (enabled && reshuffle) {
      await _player.shuffle();
    }

    await _player.setShuffleModeEnabled(enabled);
    _syncQueueMetadata();
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    await _player.setLoopMode(_stateMapper.toLoopMode(repeatMode));
    _broadcastPlaybackState();
  }

  /// Inserts [track] immediately after the currently playing track without
  /// interrupting audio output.
  Future<void> playNextTrack(Track track) async {
    if (_tracks.isEmpty) {
      await loadTracks(<Track>[track], autoPlay: true);
      return;
    }

    final int activeIndex = currentQueueIndex;

    if (activeIndex >= 0 && _tracks[activeIndex].id == track.id) {
      return;
    }

    final AudioSource? source = _sourceResolver.buildAudioSource(track);

    if (source == null) {
      onPlaybackFailure?.call(
        AudioPlaybackFailure(
          trackId: track.id,
          message:
              'Unable to queue "${track.title}": unsupported or missing file.',
        ),
      );
      return;
    }

    final int existingIndex = _tracks.indexWhere(
      (Track item) => item.id == track.id,
    );

    if (existingIndex >= 0) {
      await _player.removeAudioSourceAt(existingIndex);
      _tracks.removeAt(existingIndex);
    }

    final int updatedCurrentIndex = currentQueueIndex;
    final int insertIndex = updatedCurrentIndex < 0
        ? 0
        : (updatedCurrentIndex + 1).clamp(0, _tracks.length);

    await _player.insertAudioSource(insertIndex, source);
    _tracks.insert(insertIndex, track);
    _syncQueueMetadata();
  }

  /// Appends [track] to the end of the active gapless queue.
  Future<void> addTrackToQueue(Track track) async {
    if (_tracks.isEmpty) {
      await loadTracks(<Track>[track], autoPlay: true);
      return;
    }

    if (_tracks.any((Track item) => item.id == track.id)) {
      return;
    }

    final AudioSource? source = _sourceResolver.buildAudioSource(track);

    if (source == null) {
      onPlaybackFailure?.call(
        AudioPlaybackFailure(
          trackId: track.id,
          message:
              'Unable to queue "${track.title}": unsupported or missing file.',
        ),
      );
      return;
    }

    await _player.addAudioSource(source);
    _tracks.add(track);
    _syncQueueMetadata();
  }

  /// Moves a queued item from [oldIndex] to [newIndex] without interrupting
  /// the currently playing track.
  Future<void> reorderQueueItem(int oldIndex, int newIndex) async {
    final List<int> order = _effectiveOrder();

    if (oldIndex < 0 ||
        oldIndex >= order.length ||
        newIndex < 0 ||
        newIndex >= order.length ||
        oldIndex == newIndex) {
      return;
    }

    final int sourceOldIndex = order[oldIndex];
    final int sourceNewIndex = order[newIndex];

    await _player.moveAudioSource(sourceOldIndex, sourceNewIndex);
    final Track moved = _tracks.removeAt(sourceOldIndex);
    _tracks.insert(sourceNewIndex, moved);
    _syncQueueMetadata();
  }

  /// Removes the queued item at [index], advancing cleanly to the next track
  /// if the removed item was active or stopping playback if the queue empties.
  @override
  Future<void> removeQueueItemAt(int index) async {
    final List<int> order = _effectiveOrder();

    if (index < 0 || index >= order.length) {
      return;
    }

    final int sourceIndex = order[index];
    final bool wasActive = sourceIndex == currentQueueIndex;
    final bool wasPlaying = _player.playing;
    int? nextSourceIndex;

    if (wasActive && order.length > 1) {
      final int nextOrderPos = index + 1 < order.length ? index + 1 : 0;
      final int rawNext = order[nextOrderPos];
      nextSourceIndex = rawNext > sourceIndex ? rawNext - 1 : rawNext;
    }

    await _player.removeAudioSourceAt(sourceIndex);
    _tracks.removeAt(sourceIndex);

    if (_tracks.isEmpty) {
      await stop();
      return;
    }

    if (wasActive && nextSourceIndex != null) {
      await _player.seek(Duration.zero, index: nextSourceIndex);

      if (wasPlaying && !_player.playing) {
        await play();
      }
    }

    _syncQueueMetadata();
  }

  @override
  Future<List<MediaItem>> getChildren(
    String parentMediaId, [
    Map<String, dynamic>? options,
  ]) async {
    final MediaBrowseCatalogDelegate? delegate = browseDelegate;

    if (delegate == null) {
      return const <MediaItem>[];
    }

    final List<MediaBrowseNode> nodes = await delegate.getChildren(
      parentMediaId,
    );

    return nodes
        .map(
          (MediaBrowseNode node) => MediaItem(
            id: node.id,
            title: node.title,
            artist: node.artist,
            album: node.album,
            duration: node.duration,
            displayTitle: node.title,
            displaySubtitle: node.subtitle,
            playable: node.isPlayable,
            artUri: node.artworkUri,
            extras: node.extras,
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<void> playFromMediaId(
    String mediaId, [
    Map<String, dynamic>? extras,
  ]) async {
    await browseDelegate?.playFromMediaId(mediaId);
  }

  /// Releases subscriptions, audio focus listeners, and the underlying player.
  Future<void> dispose() async {
    for (final StreamSubscription<dynamic> sub in _subscriptions) {
      await sub.cancel();
    }

    _subscriptions.clear();
    await _focusManager.dispose();
    await _player.dispose();
  }

  /// Coalesces concurrent cold-start queue restoration requests from back-to-back
  /// Android Auto `prepare()` and `play()` callbacks.
  Future<void> _ensureQueueRestored() async {
    if (_tracks.isNotEmpty) {
      return;
    }

    final Future<void>? inFlight = _pendingAutoResumeFuture;

    if (inFlight != null) {
      await inFlight;
      return;
    }

    final MediaBrowseCatalogDelegate? delegate = browseDelegate;

    if (delegate == null) {
      return;
    }

    final Future<void> restoreTask = delegate.onCarAutoResumeRequested();
    _pendingAutoResumeFuture = restoreTask;

    try {
      await restoreTask;
    } finally {
      if (identical(_pendingAutoResumeFuture, restoreTask)) {
        _pendingAutoResumeFuture = null;
      }
    }
  }

  /// Returns the effective index order matching the engine's shuffle state.
  List<int> _effectiveOrder() {
    return _stateMapper.resolveEffectiveOrder(
      trackCount: _tracks.length,
      effectiveIndices: _player.effectiveIndices,
      isShuffleEnabled: _player.shuffleModeEnabled,
    );
  }

  /// Subscribes to player streams to keep media notifications and lock-screen
  /// state synchronized.
  void _attachPlayerListeners() {
    _subscriptions.add(
      _player.playbackEventStream.listen((_) {
        if (_player.processingState == ProcessingState.ready) {
          _consecutiveDecodeFailures = 0;
        }

        _broadcastPlaybackState();
      }, onError: (Object error, StackTrace stackTrace) {
        _handlePlayerStreamError(error, stackTrace);
      }),
    );
    _subscriptions.add(
      _player.currentIndexStream.listen(_handleCurrentIndexChanged),
    );
    _subscriptions.add(
      _player.playingStream.listen((_) => _broadcastPlaybackState()),
    );
    _subscriptions.add(
      _player.shuffleModeEnabledStream.listen((_) => _syncQueueMetadata()),
    );
    _subscriptions.add(
      _player.loopModeStream.listen((_) => _broadcastPlaybackState()),
    );
  }

  /// Starts player output without awaiting `just_audio`'s playback-completion
  /// future, which otherwise stays pending until playback pauses, stops, or
  /// reaches the end of the queue.
  void _startPlayerPlayback({bool resumeOnAdvance = true}) {
    try {
      final Future<void> playFuture = _player.play();
      _broadcastPlaybackState();
      unawaited(
        playFuture.catchError((Object error, StackTrace stackTrace) {
          _handlePlayerStreamError(
            error,
            stackTrace,
            resumeOnAdvance: resumeOnAdvance,
          );
        }),
      );
    } catch (error, stackTrace) {
      _handlePlayerStreamError(
        error,
        stackTrace,
        resumeOnAdvance: resumeOnAdvance,
      );
    }
  }

  /// Resumes playback when transient audio focus loss ends.
  Future<void> _resumeFromFocus() async {
    if (_tracks.isEmpty) {
      return;
    }

    final bool granted = await _focusManager.activate();

    if (granted) {
      _startPlayerPlayback();
    }
  }

  /// Updates the active [mediaItem] when the gapless playlist advances.
  void _handleCurrentIndexChanged(int? index) {
    if (index == null || index < 0 || index >= _tracks.length) {
      return;
    }

    mediaItem.add(_sourceResolver.buildMediaItem(_tracks[index]));
    _broadcastPlaybackState();
  }

  /// Attempts to load subsequent tracks after [failedIndex] fails during
  /// [loadTracks] with `autoPlay: true`, returning `true` if a playable track
  /// was loaded or `false` if every remaining candidate failed.
  Future<bool> _recoverFromInitialLoadFailure({
    required List<AudioSource> sources,
    required int failedIndex,
    required bool preserveShuffleOrder,
  }) async {
    if (_tracks.length <= 1) {
      return false;
    }

    final List<int> order = _effectiveOrder();
    final int startPos = order.indexOf(failedIndex);
    final List<int> candidates = <int>[
      if (startPos >= 0) ...order.sublist(startPos + 1),
      if (startPos > 0 && _player.loopMode == LoopMode.all)
        ...order.sublist(0, startPos),
    ];

    for (final int candidateIndex in candidates) {
      final Track candidate = _tracks[candidateIndex];
      mediaItem.add(_sourceResolver.buildMediaItem(candidate));

      try {
        await _player.setAudioSources(
          sources,
          initialIndex: candidateIndex,
          initialPosition: Duration.zero,
          preload: true,
          shuffleOrder: preserveShuffleOrder
              ? PreservedInitialShuffleOrder()
              : null,
        );
        return true;
      } catch (error) {
        onPlaybackFailure?.call(
          AudioPlaybackFailure(
            trackId: candidate.id,
            message: 'Failed to load "${candidate.title}": $error',
          ),
        );
      }
    }

    return false;
  }

  /// Reports non-fatal player decode errors and skips to the next distinct
  /// playable track without looping across failed indices.
  void _handlePlayerStreamError(
    Object error,
    StackTrace stackTrace, {
    bool resumeOnAdvance = false,
  }) {
    final int failedIndex = currentQueueIndex;
    final String trackId = failedIndex >= 0 ? _tracks[failedIndex].id : '';
    final String title = failedIndex >= 0
        ? _tracks[failedIndex].title
        : 'track';
    final bool shouldResume = resumeOnAdvance || _player.playing;

    _consecutiveDecodeFailures++;

    if (_tracks.isNotEmpty && _consecutiveDecodeFailures >= _tracks.length) {
      onPlaybackFailure?.call(
        AudioPlaybackFailure(
          trackId: trackId,
          message: _tracks.length == 1
              ? 'Could not play "$title": $error'
              : 'Stopped playback: no playable tracks remain in the queue.',
        ),
      );
      unawaited(stop());
      return;
    }

    onPlaybackFailure?.call(
      AudioPlaybackFailure(
        trackId: trackId,
        message: 'Could not play "$title": $error',
      ),
    );

    if (_tracks.length <= 1 || failedIndex < 0) {
      return;
    }

    final List<int> order = _effectiveOrder();
    final int posInOrder = order.indexOf(failedIndex);
    final int? nextIndex;

    if (posInOrder >= 0 && posInOrder + 1 < order.length) {
      nextIndex = order[posInOrder + 1];
    } else if (_player.loopMode == LoopMode.all) {
      nextIndex = order.first;
    } else {
      nextIndex = null;
    }

    if (nextIndex != null && nextIndex != failedIndex) {
      unawaited(
        _advanceAfterDecodeError(nextIndex, shouldResume: shouldResume),
      );
    }
  }

  /// Safely seeks to [nextIndex] after a decode error and resumes playback
  /// when [shouldResume] is `true`, cascading recovery if the target track
  /// also fails to seek or decode.
  Future<void> _advanceAfterDecodeError(
    int nextIndex, {
    required bool shouldResume,
  }) async {
    try {
      await _player.seek(Duration.zero, index: nextIndex);

      if (shouldResume && !_player.playing) {
        _startPlayerPlayback(resumeOnAdvance: shouldResume);
      }
    } catch (error, stackTrace) {
      _handlePlayerStreamError(
        error,
        stackTrace,
        resumeOnAdvance: shouldResume,
      );
    }
  }

  /// Publishes updated `audio_service` [queue] metadata in effective play order.
  void _syncQueueMetadata() {
    final List<int> order = _effectiveOrder();
    final List<MediaItem> items = order
        .map((int index) => _sourceResolver.buildMediaItem(_tracks[index]))
        .toList(growable: false);
    queue.add(items);

    final int activeIndex = currentQueueIndex;

    if (activeIndex >= 0 && activeIndex < _tracks.length) {
      mediaItem.add(_sourceResolver.buildMediaItem(_tracks[activeIndex]));
    }

    _broadcastPlaybackState();
  }

  /// Broadcasts the current [PlaybackState] to `audio_service`.
  void _broadcastPlaybackState() {
    final List<int> order = _effectiveOrder();
    final int activeIndex = currentQueueIndex;
    final int? effectiveQueueIndex = activeIndex >= 0
        ? order.indexOf(activeIndex)
        : null;

    playbackState.add(
      _stateMapper.toAudioServicePlaybackState(
        current: playbackState.value,
        playing: _player.playing,
        processingState: _player.processingState,
        loopMode: _player.loopMode,
        shuffleModeEnabled: _player.shuffleModeEnabled,
        position: _player.position,
        bufferedPosition: _player.bufferedPosition,
        speed: _player.speed,
        queueIndex: effectiveQueueIndex != null && effectiveQueueIndex >= 0
            ? effectiveQueueIndex
            : null,
      ),
    );
  }
}
