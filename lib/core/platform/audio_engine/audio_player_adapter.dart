import 'package:just_audio/just_audio.dart';

/// A [ShuffleOrder] that preserves the exact playlist order across its initial
/// population and `just_audio`'s load-time shuffle, while delegating all
/// subsequent shuffles, insertions, and removals to [DefaultShuffleOrder].
///
/// `just_audio` 0.10.6's `AudioPlayer.setAudioSources(..., preload: true)`
/// calls `clear()`, `insert(0, count)`, and then unconditionally invokes
/// `shuffle(initialIndex: ...)` inside `AudioPlayer._load`. Overriding both
/// [insert] and [shuffle] consumes that single load-time shuffle as a no-op so
/// cold-start restoration reproduces the exact persisted shuffled queue order.
class PreservedInitialShuffleOrder extends DefaultShuffleOrder {
  /// Creates a [PreservedInitialShuffleOrder].
  PreservedInitialShuffleOrder({super.random});

  bool _preserveNextInsert = true;
  bool _consumeNextLoadShuffle = false;

  @override
  void clear() {
    super.clear();
    _preserveNextInsert = true;
    _consumeNextLoadShuffle = false;
  }

  @override
  void insert(int index, int count) {
    if (_preserveNextInsert && indices.isEmpty && index == 0) {
      _preserveNextInsert = false;
      _consumeNextLoadShuffle = true;
      indices.addAll(List<int>.generate(count, (int i) => i));
      return;
    }

    _preserveNextInsert = false;
    super.insert(index, count);
  }

  @override
  void shuffle({int? initialIndex}) {
    if (_consumeNextLoadShuffle) {
      _consumeNextLoadShuffle = false;
      return;
    }

    super.shuffle(initialIndex: initialIndex);
  }
}

/// Narrow abstraction over `just_audio`'s [AudioPlayer] exposing only the
/// playback, queue, and stream members required by MelodicaAudioHandler.
abstract interface class AudioPlayerAdapter {
  /// Whether audio is currently playing.
  bool get playing;

  /// Current playback position within the active track.
  Duration get position;

  /// Buffered playback position within the active track.
  Duration get bufferedPosition;

  /// Active playback speed multiplier.
  double get speed;

  /// Zero-based index of the active audio source in the playlist, or `null`.
  int? get currentIndex;

  /// Current processing/buffering state of the player.
  ProcessingState get processingState;

  /// Active loop/repeat mode (`off`, `all`, or `one`).
  LoopMode get loopMode;

  /// Whether shuffle mode is currently enabled.
  bool get shuffleModeEnabled;

  /// Effective playback index order (shuffled when enabled, sequential
  /// otherwise), or `null` when unavailable.
  List<int>? get effectiveIndices;

  /// Stream of player lifecycle/position/error events.
  Stream<PlaybackEvent> get playbackEventStream;

  /// Stream emitting active playlist index changes.
  Stream<int?> get currentIndexStream;

  /// Stream emitting play/pause state transitions.
  Stream<bool> get playingStream;

  /// Stream emitting shuffle mode toggles.
  Stream<bool> get shuffleModeEnabledStream;

  /// Stream emitting loop/repeat mode changes.
  Stream<LoopMode> get loopModeStream;

  /// Stream emitting live playback position updates.
  Stream<Duration> get positionStream;

  /// Loads a gapless list of [children] audio sources.
  Future<Duration?> setAudioSources(
    List<AudioSource> children, {
    int? initialIndex,
    Duration? initialPosition,
    bool preload = true,
    ShuffleOrder? shuffleOrder,
  });

  /// Starts or resumes playback.
  Future<void> play();

  /// Pauses playback.
  Future<void> pause();

  /// Stops playback and resets player state.
  Future<void> stop();

  /// Seeks to [position], optionally jumping to playlist [index].
  Future<void> seek(Duration? position, {int? index});

  /// Enables or disables shuffle mode.
  Future<void> setShuffleModeEnabled(bool enabled);

  /// Re-randomizes the internal shuffle order.
  Future<void> shuffle();

  /// Sets the active [LoopMode].
  Future<void> setLoopMode(LoopMode mode);

  /// Sets output gain in the range `0.0` to `1.0`.
  Future<void> setVolume(double volume);

  /// Inserts [audioSource] at [index] without interrupting active playback.
  Future<void> insertAudioSource(int index, AudioSource audioSource);

  /// Appends [audioSource] to the end of the playlist.
  Future<void> addAudioSource(AudioSource audioSource);

  /// Moves the audio source at [currentIndex] to [newIndex].
  Future<void> moveAudioSource(int currentIndex, int newIndex);

  /// Removes the audio source at [index].
  Future<void> removeAudioSourceAt(int index);

  /// Releases underlying player resources.
  Future<void> dispose();
}

/// Concrete [AudioPlayerAdapter] backed by `just_audio`'s [AudioPlayer].
class JustAudioPlayerAdapter implements AudioPlayerAdapter {
  /// Creates a [JustAudioPlayerAdapter] wrapping [player] or constructing a
  /// default [AudioPlayer] with external interruption handling.
  JustAudioPlayerAdapter({AudioPlayer? player})
    : _player =
          player ??
          AudioPlayer(
            handleInterruptions: false,
            androidApplyAudioAttributes: true,
            handleAudioSessionActivation: false,
          );

  final AudioPlayer _player;

  @override
  bool get playing => _player.playing;

  @override
  Duration get position => _player.position;

  @override
  Duration get bufferedPosition => _player.bufferedPosition;

  @override
  double get speed => _player.speed;

  @override
  int? get currentIndex => _player.currentIndex;

  @override
  ProcessingState get processingState => _player.processingState;

  @override
  LoopMode get loopMode => _player.loopMode;

  @override
  bool get shuffleModeEnabled => _player.shuffleModeEnabled;

  @override
  List<int>? get effectiveIndices => _player.effectiveIndices;

  @override
  Stream<PlaybackEvent> get playbackEventStream => _player.playbackEventStream;

  @override
  Stream<int?> get currentIndexStream => _player.currentIndexStream;

  @override
  Stream<bool> get playingStream => _player.playingStream;

  @override
  Stream<bool> get shuffleModeEnabledStream => _player.shuffleModeEnabledStream;

  @override
  Stream<LoopMode> get loopModeStream => _player.loopModeStream;

  @override
  Stream<Duration> get positionStream => _player.positionStream;

  @override
  Future<Duration?> setAudioSources(
    List<AudioSource> children, {
    int? initialIndex,
    Duration? initialPosition,
    bool preload = true,
    ShuffleOrder? shuffleOrder,
  }) {
    return _player.setAudioSources(
      children,
      initialIndex: initialIndex,
      initialPosition: initialPosition,
      preload: preload,
      shuffleOrder: shuffleOrder,
    );
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> seek(Duration? position, {int? index}) {
    return _player.seek(position, index: index);
  }

  @override
  Future<void> setShuffleModeEnabled(bool enabled) {
    return _player.setShuffleModeEnabled(enabled);
  }

  @override
  Future<void> shuffle() => _player.shuffle();

  @override
  Future<void> setLoopMode(LoopMode mode) => _player.setLoopMode(mode);

  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);

  @override
  Future<void> insertAudioSource(int index, AudioSource audioSource) {
    return _player.insertAudioSource(index, audioSource);
  }

  @override
  Future<void> addAudioSource(AudioSource audioSource) {
    return _player.addAudioSource(audioSource);
  }

  @override
  Future<void> moveAudioSource(int currentIndex, int newIndex) {
    return _player.moveAudioSource(currentIndex, newIndex);
  }

  @override
  Future<void> removeAudioSourceAt(int index) {
    return _player.removeAudioSourceAt(index);
  }

  @override
  Future<void> dispose() => _player.dispose();
}
