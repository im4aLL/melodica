import 'dart:async';

import 'package:audio_service/audio_service.dart';

import '../../models/playback_state.dart';
import '../../models/track.dart';
import 'audio_engine_models.dart';
import 'audio_service_state_mapper.dart';
import 'audio_session_controller.dart';
import 'melodica_audio_handler.dart';

/// Factory signature for creating or registering a [MelodicaAudioHandler].
///
/// Implementations should wire [browseDelegate] into the handler and invoke
/// [onHandlerCreated] before completing platform service registration so queued
/// cold-start Android Auto callbacks (`getChildren`, `prepare`, `play`) can
/// resolve the browse catalog and call back into the session controller without
/// racing or deadlocking.
typedef MelodicaAudioHandlerInitializer = Future<MelodicaAudioHandler> Function(
  void Function(AudioPlaybackFailure failure) onPlaybackFailure, {
  MediaBrowseCatalogDelegate? browseDelegate,
  void Function(MelodicaAudioHandler handler)? onHandlerCreated,
});

/// Android/native [AudioSessionController] backed by `just_audio`,
/// `audio_service` (foreground service + media notification + headset buttons),
/// and `audio_session` (music audio focus).
class JustAudioSessionController implements AudioSessionController {
  /// Creates a [JustAudioSessionController].
  ///
  /// An optional [handlerInitializer] can be supplied in tests to bypass
  /// `AudioService.init` platform channel registration.
  JustAudioSessionController({
    MelodicaAudioHandlerInitializer? handlerInitializer,
  }) : _handlerInitializer = handlerInitializer ?? _defaultHandlerInitializer;

  /// Android notification channel identifier for foreground playback.
  ///
  /// Must stay aligned with `applicationId` (`com.melodica.app`) in
  /// `android/app/build.gradle.kts` so Android does not create a second
  /// orphaned notification channel.
  static const String notificationChannelId = 'com.melodica.app.channel.audio';

  /// User-visible Android notification channel name.
  static const String notificationChannelName = 'Melodica Playback';

  static const AudioServiceStateMapper _stateMapper = AudioServiceStateMapper();

  final MelodicaAudioHandlerInitializer _handlerInitializer;

  MelodicaAudioHandler? _handler;
  Future<void>? _initializationFuture;
  Object? _initializationError;
  bool _isDisposed = false;

  PlaybackQueueState _currentState = const PlaybackQueueState(
    currentTrackId: null,
    queueTrackIds: <String>[],
    position: Duration.zero,
    isPlaying: false,
    isShuffleEnabled: false,
    repeatMode: PlaybackRepeatMode.off,
  );

  final StreamController<PlaybackQueueState> _stateController =
      StreamController<PlaybackQueueState>.broadcast();
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();
  final StreamController<AudioPlaybackFailure> _failureController =
      StreamController<AudioPlaybackFailure>.broadcast();

  StreamSubscription<PlaybackState>? _playbackStateSub;
  StreamSubscription<List<MediaItem>>? _queueSub;
  StreamSubscription<MediaItem?>? _mediaItemSub;
  StreamSubscription<Duration>? _positionSub;

  @override
  PlaybackQueueState get currentState => _currentState;

  @override
  Stream<PlaybackQueueState> get stateStream => _stateController.stream;

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Stream<AudioPlaybackFailure> get playbackFailureStream =>
      _failureController.stream;

  @override
  Future<void> initialize({MediaBrowseCatalogDelegate? browseDelegate}) async {
    if (_isDisposed) {
      return;
    }

    if (_handler != null) {
      if (browseDelegate != null) {
        _handler!.browseDelegate = browseDelegate;
      }

      return;
    }

    if (_initializationError != null) {
      return;
    }

    if (_initializationFuture != null) {
      await _initializationFuture;

      if (browseDelegate != null && _handler != null) {
        _handler!.browseDelegate = browseDelegate;
      }

      return;
    }

    final Completer<void> completer = Completer<void>();
    _initializationFuture = completer.future;

    try {
      final MelodicaAudioHandler handler = await _handlerInitializer(
        _emitFailure,
        browseDelegate: browseDelegate,
        onHandlerCreated: (MelodicaAudioHandler created) {
          if (_isDisposed) {
            return;
          }

          if (browseDelegate != null) {
            created.browseDelegate = browseDelegate;
          }

          _bindHandler(created);
        },
      );

      if (browseDelegate != null) {
        handler.browseDelegate = browseDelegate;
      }

      if (_isDisposed) {
        await _detachHandlerListeners();
        _handler = null;
        await handler.dispose();
        completer.complete();
        return;
      }

      _bindHandler(handler);
      await handler.initializeFocus();

      if (_isDisposed) {
        await _detachHandlerListeners();
        _handler = null;
        await handler.dispose();
        completer.complete();
        return;
      }

      _syncStateFromHandler();
      completer.complete();
    } catch (error) {
      await _detachHandlerListeners();
      _handler = null;
      _initializationError = error;
      _emitFailure(
        AudioPlaybackFailure(
          trackId: '',
          message: 'Audio playback service failed to initialize: $error',
        ),
      );
      completer.complete();
      rethrow;
    }
  }

  @override
  Future<void> loadQueue(
    List<Track> queue, {
    int initialIndex = 0,
    Duration initialPosition = Duration.zero,
    bool autoPlay = true,
    bool preserveShuffleOrder = false,
  }) async {
    final MelodicaAudioHandler? handler = await _ensureHandler();

    if (handler == null) {
      return;
    }

    await handler.loadTracks(
      queue,
      initialIndex: initialIndex,
      initialPosition: initialPosition,
      autoPlay: autoPlay,
      preserveShuffleOrder: preserveShuffleOrder,
    );
    _syncStateFromHandler();
  }

  @override
  Future<void> play() async {
    final MelodicaAudioHandler? handler = await _ensureHandler();

    if (handler == null) {
      return;
    }

    await handler.play();
    _syncStateFromHandler();
  }

  @override
  Future<void> pause() async {
    final MelodicaAudioHandler? handler = _handler;

    if (handler == null) {
      return;
    }

    await handler.pause();
    _syncStateFromHandler();
  }

  @override
  Future<void> stop() async {
    final MelodicaAudioHandler? handler = _handler;

    if (handler == null) {
      return;
    }

    await handler.stop();
    _syncStateFromHandler();
  }

  @override
  Future<void> seekTo(Duration position) async {
    final MelodicaAudioHandler? handler = _handler;

    if (handler == null) {
      return;
    }

    await handler.seek(position);
    _syncStateFromHandler();
  }

  @override
  Future<void> skipToNext() async {
    final MelodicaAudioHandler? handler = _handler;

    if (handler == null) {
      return;
    }

    await handler.skipToNext();
    _syncStateFromHandler();
  }

  @override
  Future<void> skipToPrevious() async {
    final MelodicaAudioHandler? handler = _handler;

    if (handler == null) {
      return;
    }

    await handler.skipToPrevious();
    _syncStateFromHandler();
  }

  @override
  Future<void> skipToQueueIndex(int index) async {
    final MelodicaAudioHandler? handler = _handler;

    if (handler == null) {
      return;
    }

    await handler.skipToQueueItem(index);
    _syncStateFromHandler();
  }

  @override
  Future<void> setShuffleEnabled(bool enabled, {bool reshuffle = true}) async {
    final MelodicaAudioHandler? handler = await _ensureHandler();

    if (handler == null) {
      return;
    }

    await handler.setShuffleEnabled(enabled, reshuffle: reshuffle);
    _syncStateFromHandler();
  }

  @override
  Future<void> setRepeatMode(PlaybackRepeatMode repeatMode) async {
    final MelodicaAudioHandler? handler = await _ensureHandler();

    if (handler == null) {
      return;
    }

    await handler.setRepeatMode(_stateMapper.toServiceRepeatMode(repeatMode));
    _syncStateFromHandler();
  }

  @override
  Future<void> playNext(Track track) async {
    final MelodicaAudioHandler? handler = await _ensureHandler();

    if (handler == null) {
      return;
    }

    await handler.playNextTrack(track);
    _syncStateFromHandler();
  }

  @override
  Future<void> addToQueue(Track track) async {
    final MelodicaAudioHandler? handler = await _ensureHandler();

    if (handler == null) {
      return;
    }

    await handler.addTrackToQueue(track);
    _syncStateFromHandler();
  }

  @override
  Future<void> reorderQueueItem(int oldIndex, int newIndex) async {
    final MelodicaAudioHandler? handler = _handler;

    if (handler == null) {
      return;
    }

    await handler.reorderQueueItem(oldIndex, newIndex);
    _syncStateFromHandler();
  }

  @override
  Future<void> removeQueueItemAt(int index) async {
    final MelodicaAudioHandler? handler = _handler;

    if (handler == null) {
      return;
    }

    await handler.removeQueueItemAt(index);
    _syncStateFromHandler();
  }

  @override
  Future<void> notifyBrowseChildrenChanged(String parentNodeId) async {
    // Car browse-tree change notifications will be connected when Android Auto
    // browse catalog subscriptions are wired in Phase 2.
  }

  @override
  Future<void> dispose() async {
    if (_isDisposed) {
      return;
    }

    _isDisposed = true;
    await _playbackStateSub?.cancel();
    await _queueSub?.cancel();
    await _mediaItemSub?.cancel();
    await _positionSub?.cancel();
    await _handler?.dispose();
    _handler = null;
    await _stateController.close();
    await _positionController.close();
    await _failureController.close();
  }

  /// Registers [MelodicaAudioHandler] with `audio_service` foreground service.
  static Future<MelodicaAudioHandler> _defaultHandlerInitializer(
    void Function(AudioPlaybackFailure failure) onPlaybackFailure, {
    MediaBrowseCatalogDelegate? browseDelegate,
    void Function(MelodicaAudioHandler handler)? onHandlerCreated,
  }) {
    return AudioService.init<MelodicaAudioHandler>(
      builder: () {
        final MelodicaAudioHandler handler = MelodicaAudioHandler(
          browseDelegate: browseDelegate,
          onPlaybackFailure: onPlaybackFailure,
        );
        onHandlerCreated?.call(handler);
        return handler;
      },
      config: const AudioServiceConfig(
        androidNotificationChannelId: notificationChannelId,
        androidNotificationChannelName: notificationChannelName,
        androidNotificationChannelDescription:
            'Playback controls for Melodica local music library',
        androidNotificationOngoing: false,
        androidStopForegroundOnPause: false,
        artDownscaleWidth: 512,
        artDownscaleHeight: 512,
        androidBrowsableRootExtras: <String, dynamic>{
          AndroidContentStyle.supportedKey: true,
          AndroidContentStyle.browsableHintKey:
              AndroidContentStyle.listItemHintValue,
          AndroidContentStyle.playableHintKey:
              AndroidContentStyle.listItemHintValue,
        },
      ),
    );
  }

  /// Binds [handler] as the active handler and attaches stream listeners once.
  void _bindHandler(MelodicaAudioHandler handler) {
    if (identical(_handler, handler)) {
      return;
    }

    _handler = handler;
    _attachHandlerListeners(handler);
  }

  /// Cancels any active stream subscriptions attached to [_handler].
  Future<void> _detachHandlerListeners() async {
    await _playbackStateSub?.cancel();
    await _queueSub?.cancel();
    await _mediaItemSub?.cancel();
    await _positionSub?.cancel();
    _playbackStateSub = null;
    _queueSub = null;
    _mediaItemSub = null;
    _positionSub = null;
  }

  /// Ensures the audio handler is initialized before executing a command.
  Future<MelodicaAudioHandler?> _ensureHandler() async {
    if (_isDisposed || _initializationError != null) {
      return null;
    }

    if (_handler == null) {
      await initialize();
    }

    return _handler;
  }

  /// Subscribes to handler state and position streams.
  void _attachHandlerListeners(MelodicaAudioHandler handler) {
    _playbackStateSub = handler.playbackState.listen(
      (_) => _syncStateFromHandler(),
    );
    _queueSub = handler.queue.listen((_) => _syncStateFromHandler());
    _mediaItemSub = handler.mediaItem.listen((_) => _syncStateFromHandler());
    _positionSub = handler.positionStream.listen((Duration position) {
      if (_isDisposed || _positionController.isClosed) {
        return;
      }

      _currentState = PlaybackQueueState(
        currentTrackId: _currentState.currentTrackId,
        queueTrackIds: _currentState.queueTrackIds,
        position: position,
        isPlaying: _currentState.isPlaying,
        isShuffleEnabled: _currentState.isShuffleEnabled,
        repeatMode: _currentState.repeatMode,
      );
      _positionController.add(position);
    });
  }

  /// Refreshes [_currentState] from [_handler] and broadcasts updates.
  void _syncStateFromHandler() {
    final MelodicaAudioHandler? handler = _handler;

    if (handler == null || _isDisposed || _stateController.isClosed) {
      return;
    }

    _currentState = handler.currentQueueState;
    _stateController.add(_currentState);
  }

  /// Emits a non-fatal [AudioPlaybackFailure] to listeners.
  void _emitFailure(AudioPlaybackFailure failure) {
    if (!_isDisposed && !_failureController.isClosed) {
      _failureController.add(failure);
    }
  }
}
