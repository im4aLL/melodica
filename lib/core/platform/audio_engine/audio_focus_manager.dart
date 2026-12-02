import 'dart:async';

import 'package:audio_session/audio_session.dart';

/// Narrow abstraction over `audio_session`'s [AudioSession] so audio focus
/// behavior can be tested deterministically without platform channels.
abstract interface class AudioSessionAdapter {
  /// Applies [configuration] to the platform audio session.
  Future<void> configure(AudioSessionConfiguration configuration);

  /// Activates or deactivates the platform audio session.
  Future<bool> setActive(bool active);

  /// Stream of OS audio focus interruption events (calls, navigation, etc.).
  Stream<AudioInterruptionEvent> get interruptionEventStream;

  /// Stream of becoming-noisy events (wired headphone unplug, BT disconnect).
  Stream<void> get becomingNoisyEventStream;

  /// Stream of audio device connection/disconnection events.
  Stream<AudioDevicesChangedEvent> get devicesChangedEventStream;
}

/// Platform implementation of [AudioSessionAdapter] backed by [AudioSession].
class PlatformAudioSessionAdapter implements AudioSessionAdapter {
  /// Creates a [PlatformAudioSessionAdapter].
  PlatformAudioSessionAdapter();

  AudioSession? _session;
  final StreamController<AudioInterruptionEvent> _interruptionController =
      StreamController<AudioInterruptionEvent>.broadcast();
  final StreamController<void> _becomingNoisyController =
      StreamController<void>.broadcast();
  final StreamController<AudioDevicesChangedEvent> _devicesChangedController =
      StreamController<AudioDevicesChangedEvent>.broadcast();
  StreamSubscription<AudioInterruptionEvent>? _interruptionSub;
  StreamSubscription<void>? _noisySub;
  StreamSubscription<AudioDevicesChangedEvent>? _devicesChangedSub;

  @override
  Stream<AudioInterruptionEvent> get interruptionEventStream =>
      _interruptionController.stream;

  @override
  Stream<void> get becomingNoisyEventStream => _becomingNoisyController.stream;

  @override
  Stream<AudioDevicesChangedEvent> get devicesChangedEventStream =>
      _devicesChangedController.stream;

  @override
  Future<void> configure(AudioSessionConfiguration configuration) async {
    final AudioSession session = await _ensureSession();
    await session.configure(configuration);
  }

  @override
  Future<bool> setActive(bool active) async {
    final AudioSession session = await _ensureSession();

    return session.setActive(active);
  }

  /// Releases internal stream forwarders created by this adapter.
  Future<void> dispose() async {
    await _interruptionSub?.cancel();
    await _noisySub?.cancel();
    await _devicesChangedSub?.cancel();
    await _interruptionController.close();
    await _becomingNoisyController.close();
    await _devicesChangedController.close();
  }

  /// Lazily obtains the shared [AudioSession] instance and attaches forwarders.
  Future<AudioSession> _ensureSession() async {
    if (_session != null) {
      return _session!;
    }

    final AudioSession session = await AudioSession.instance;
    _session = session;
    _interruptionSub = session.interruptionEventStream.listen(
      _interruptionController.add,
    );
    _noisySub = session.becomingNoisyEventStream.listen(
      (_) => _becomingNoisyController.add(null),
    );
    _devicesChangedSub = session.devicesChangedEventStream.listen(
      _devicesChangedController.add,
    );

    return session;
  }
}

/// Coordinates Android music audio focus rules: pausing on phone calls,
/// becoming-noisy output changes, and Bluetooth/headphone device removals;
/// ducking for navigation prompts; and resuming after transient focus loss
/// when playback was active.
class AudioFocusManager {
  /// Creates an [AudioFocusManager] wired to playback transport callbacks.
  AudioFocusManager({
    required this._isPlaying,
    required this._onPause,
    required this._onResume,
    required this._onSetVolume,
    AudioSessionAdapter? sessionAdapter,
  }) : _sessionAdapter = sessionAdapter ?? PlatformAudioSessionAdapter(),
       _ownsAdapter = sessionAdapter == null;

  /// Full playback gain when not ducked.
  static const double normalVolume = 1.0;

  /// Reduced playback gain while a navigation prompt or transient cue ducks.
  static const double duckedVolume = 0.3;

  final bool Function() _isPlaying;
  final Future<void> Function() _onPause;
  final Future<void> Function() _onResume;
  final Future<void> Function(double volume) _onSetVolume;
  final AudioSessionAdapter _sessionAdapter;
  final bool _ownsAdapter;

  StreamSubscription<AudioInterruptionEvent>? _interruptionSubscription;
  StreamSubscription<void>? _becomingNoisySubscription;
  StreamSubscription<AudioDevicesChangedEvent>? _devicesChangedSubscription;
  Future<void>? _initializingFuture;
  bool _initialized = false;
  bool _resumeAfterInterruption = false;
  bool _isDucked = false;

  /// Whether playback volume is currently ducked for a transient audio prompt.
  bool get isDucked => _isDucked;

  /// Configures the music audio session with ducking enabled and subscribes to
  /// focus, becoming-noisy, and audio-device change streams.
  Future<void> initialize() async {
    if (_initialized) {
      return;
    }

    final Future<void>? inFlight = _initializingFuture;

    if (inFlight != null) {
      await inFlight;
      return;
    }

    final Future<void> initTask = _performInitialize();
    _initializingFuture = initTask;

    try {
      await initTask;
    } finally {
      if (identical(_initializingFuture, initTask)) {
        _initializingFuture = null;
      }
    }
  }

  /// Performs one-time audio session configuration and listener registration.
  Future<void> _performInitialize() async {
    final AudioSessionConfiguration musicConfig =
        const AudioSessionConfiguration.music().copyWith(
          androidWillPauseWhenDucked: false,
        );
    await _sessionAdapter.configure(musicConfig);

    _interruptionSubscription = _sessionAdapter.interruptionEventStream.listen(
      _handleInterruptionEvent,
    );
    _becomingNoisySubscription = _sessionAdapter.becomingNoisyEventStream
        .listen((_) => _handleBecomingNoisy());
    _devicesChangedSubscription = _sessionAdapter.devicesChangedEventStream
        .listen(_handleDevicesChanged);

    _initialized = true;
  }

  /// Requests audio focus from the operating system before starting playback.
  Future<bool> activate() async {
    if (!_initialized) {
      await initialize();
    }

    return _sessionAdapter.setActive(true);
  }

  /// Releases audio focus and restores full volume if currently ducked.
  Future<void> deactivate() async {
    _resumeAfterInterruption = false;

    if (_isDucked) {
      _isDucked = false;
      await _onSetVolume(normalVolume);
    }

    if (_initialized) {
      await _sessionAdapter.setActive(false);
    }
  }

  /// Clears any pending auto-resume flag when the user explicitly pauses/stops.
  void clearPendingResume() {
    _resumeAfterInterruption = false;
  }

  /// Cancels audio focus listeners and releases owned adapter resources.
  Future<void> dispose() async {
    await _interruptionSubscription?.cancel();
    await _becomingNoisySubscription?.cancel();
    await _devicesChangedSubscription?.cancel();
    _interruptionSubscription = null;
    _becomingNoisySubscription = null;
    _devicesChangedSubscription = null;
    _initialized = false;

    if (_ownsAdapter && _sessionAdapter is PlatformAudioSessionAdapter) {
      await _sessionAdapter.dispose();
    }
  }

  /// Responds to OS audio focus interruption start and end events.
  Future<void> _handleInterruptionEvent(AudioInterruptionEvent event) async {
    if (event.begin) {
      switch (event.type) {
        case AudioInterruptionType.duck:
          _isDucked = true;
          await _onSetVolume(duckedVolume);
        case AudioInterruptionType.pause:
          _resumeAfterInterruption = _isPlaying();
          if (_resumeAfterInterruption) {
            await _onPause();
          }
        case AudioInterruptionType.unknown:
          _resumeAfterInterruption = false;
          if (_isPlaying()) {
            await _onPause();
          }
      }

      return;
    }

    switch (event.type) {
      case AudioInterruptionType.duck:
        if (_isDucked) {
          _isDucked = false;
          await _onSetVolume(normalVolume);
        }
      case AudioInterruptionType.pause:
        if (_resumeAfterInterruption) {
          _resumeAfterInterruption = false;
          await _onResume();
        }
      case AudioInterruptionType.unknown:
        _resumeAfterInterruption = false;
    }
  }

  /// Pauses playback immediately when headphones unplug or Bluetooth drops.
  Future<void> _handleBecomingNoisy() async {
    _resumeAfterInterruption = false;

    if (_isPlaying()) {
      await _onPause();
    }
  }

  /// Pauses playback when a Bluetooth or wired audio output device disconnects
  /// without an accompanying output route handoff (e.g. connecting to Android
  /// Auto or switching between Bluetooth profiles).
  Future<void> _handleDevicesChanged(AudioDevicesChangedEvent event) async {
    final bool addedOutputDevice = event.devicesAdded.any(
      (AudioDevice device) => device.isOutput,
    );

    if (addedOutputDevice) {
      return;
    }

    final bool removedMediaOutput = event.devicesRemoved.any(
      (AudioDevice device) => device.isOutput && _isMediaListeningOutput(device),
    );

    if (!removedMediaOutput) {
      return;
    }

    _resumeAfterInterruption = false;

    if (_isPlaying()) {
      await _onPause();
    }
  }

  /// Returns `true` when [device] represents an external media listening output
  /// whose removal should pause playback (excluding telephony/SCO/built-in
  /// transient route switches).
  // ignore: experimental_member_use
  static bool _isMediaListeningOutput(AudioDevice device) {
    // ignore: experimental_member_use
    return switch (device.type) {
      // ignore: experimental_member_use
      AudioDeviceType.wiredHeadset ||
      // ignore: experimental_member_use
      AudioDeviceType.wiredHeadphones ||
      // ignore: experimental_member_use
      AudioDeviceType.bluetoothA2dp ||
      // ignore: experimental_member_use
      AudioDeviceType.bluetoothLe ||
      // ignore: experimental_member_use
      AudioDeviceType.usbAudio ||
      // ignore: experimental_member_use
      AudioDeviceType.carAudio ||
      // ignore: experimental_member_use
      AudioDeviceType.lineAnalog ||
      // ignore: experimental_member_use
      AudioDeviceType.lineDigital ||
      // ignore: experimental_member_use
      AudioDeviceType.auxLine ||
      // ignore: experimental_member_use
      AudioDeviceType.hdmi ||
      // ignore: experimental_member_use
      AudioDeviceType.hdmiArc ||
      // ignore: experimental_member_use
      AudioDeviceType.hearingAid => true,
      _ => false,
    };
  }
}
