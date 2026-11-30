import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:melodica/core/models/playback_state.dart';
import 'package:melodica/core/platform/audio_engine/audio_service_state_mapper.dart';

/// Mapper shared by every test in this file.
const AudioServiceStateMapper _mapper = AudioServiceStateMapper();

/// Maps player inputs through [_mapper] with deterministic values for every
/// parameter the calling test does not care about.
PlaybackState _mapState({
  bool playing = true,
  ProcessingState processingState = ProcessingState.ready,
  LoopMode loopMode = LoopMode.off,
  bool shuffleModeEnabled = false,
  Duration position = const Duration(seconds: 12),
  Duration bufferedPosition = const Duration(seconds: 30),
  double speed = 1.5,
  int? queueIndex = 2,
}) {
  return _mapper.toAudioServicePlaybackState(
    current: PlaybackState(),
    playing: playing,
    processingState: processingState,
    loopMode: loopMode,
    shuffleModeEnabled: shuffleModeEnabled,
    position: position,
    bufferedPosition: bufferedPosition,
    speed: speed,
    queueIndex: queueIndex,
  );
}

void main() {
  group('notification controls', () {
    test('playing state exposes previous, pause, next, and stop', () {
      final PlaybackState state = _mapState(playing: true);

      expect(state.controls, <MediaControl>[
        MediaControl.skipToPrevious,
        MediaControl.pause,
        MediaControl.skipToNext,
        MediaControl.stop,
      ]);
      expect(state.androidCompactActionIndices, <int>[0, 1, 2]);
      expect(state.systemActions, <MediaAction>{
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
      });
      expect(state.playing, isTrue);
    });

    test('paused state exposes play instead of pause', () {
      final PlaybackState state = _mapState(playing: false);

      expect(state.controls, <MediaControl>[
        MediaControl.skipToPrevious,
        MediaControl.play,
        MediaControl.skipToNext,
        MediaControl.stop,
      ]);
      expect(state.playing, isFalse);
    });
  });

  group('playback state translations', () {
    test('translates every just_audio processing state', () {
      expect(
        _mapState(processingState: ProcessingState.idle).processingState,
        AudioProcessingState.idle,
      );
      expect(
        _mapState(processingState: ProcessingState.loading).processingState,
        AudioProcessingState.loading,
      );
      expect(
        _mapState(processingState: ProcessingState.buffering).processingState,
        AudioProcessingState.buffering,
      );
      expect(
        _mapState(processingState: ProcessingState.ready).processingState,
        AudioProcessingState.ready,
      );
      expect(
        _mapState(processingState: ProcessingState.completed).processingState,
        AudioProcessingState.completed,
      );
    });

    test('maps loop modes to service repeat modes', () {
      expect(
        _mapState(loopMode: LoopMode.off).repeatMode,
        AudioServiceRepeatMode.none,
      );
      expect(
        _mapState(loopMode: LoopMode.one).repeatMode,
        AudioServiceRepeatMode.one,
      );
      expect(
        _mapState(loopMode: LoopMode.all).repeatMode,
        AudioServiceRepeatMode.all,
      );
    });

    test('maps shuffle state to service shuffle modes', () {
      expect(
        _mapState(shuffleModeEnabled: true).shuffleMode,
        AudioServiceShuffleMode.all,
      );
      expect(
        _mapState(shuffleModeEnabled: false).shuffleMode,
        AudioServiceShuffleMode.none,
      );
    });

    test('passes through position, buffer, speed, and queue index', () {
      final PlaybackState state = _mapState(
        position: const Duration(seconds: 7),
        bufferedPosition: const Duration(seconds: 21),
        speed: 1.25,
        queueIndex: 4,
      );

      expect(state.updatePosition, const Duration(seconds: 7));
      expect(state.bufferedPosition, const Duration(seconds: 21));
      expect(state.speed, closeTo(1.25, 0.0001));
      expect(state.queueIndex, 4);
      expect(_mapState(queueIndex: null).queueIndex, isNull);
    });
  });

  group('toIdlePlaybackState', () {
    test('clears controls, queue index, and positions', () {
      final PlaybackState playing = _mapState(
        queueIndex: 3,
        position: const Duration(seconds: 9),
        bufferedPosition: const Duration(seconds: 18),
        loopMode: LoopMode.all,
      );

      final PlaybackState idle = _mapper.toIdlePlaybackState(playing);

      expect(idle.controls, isEmpty);
      expect(idle.queueIndex, isNull);
      expect(idle.updatePosition, Duration.zero);
      expect(idle.bufferedPosition, Duration.zero);
      expect(idle.processingState, AudioProcessingState.idle);
      expect(idle.playing, isFalse);
      expect(idle.repeatMode, AudioServiceRepeatMode.all);
    });
  });

  group('resolveEffectiveOrder', () {
    test('returns the shuffle order when enabled and valid', () {
      expect(
        _mapper.resolveEffectiveOrder(
          trackCount: 3,
          effectiveIndices: <int>[2, 0, 1],
          isShuffleEnabled: true,
        ),
        <int>[2, 0, 1],
      );
    });

    test('falls back to sequential order when shuffle is disabled', () {
      expect(
        _mapper.resolveEffectiveOrder(
          trackCount: 3,
          effectiveIndices: <int>[2, 0, 1],
          isShuffleEnabled: false,
        ),
        <int>[0, 1, 2],
      );
    });

    test('falls back when the shuffle order length does not match', () {
      expect(
        _mapper.resolveEffectiveOrder(
          trackCount: 3,
          effectiveIndices: <int>[1, 0],
          isShuffleEnabled: true,
        ),
        <int>[0, 1, 2],
      );

      expect(
        _mapper.resolveEffectiveOrder(
          trackCount: 2,
          effectiveIndices: null,
          isShuffleEnabled: true,
        ),
        <int>[0, 1],
      );
    });

    test('falls back when the shuffle order has out-of-range indices', () {
      expect(
        _mapper.resolveEffectiveOrder(
          trackCount: 3,
          effectiveIndices: <int>[0, 1, 3],
          isShuffleEnabled: true,
        ),
        <int>[0, 1, 2],
      );

      expect(
        _mapper.resolveEffectiveOrder(
          trackCount: 2,
          effectiveIndices: <int>[-1, 0],
          isShuffleEnabled: true,
        ),
        <int>[0, 1],
      );
    });

    test('returns an empty order for an empty queue', () {
      expect(
        _mapper.resolveEffectiveOrder(
          trackCount: 0,
          effectiveIndices: const <int>[],
          isShuffleEnabled: true,
        ),
        isEmpty,
      );
    });
  });

  group('repeat mode mapping', () {
    test('toRepeatMode maps just_audio loop modes', () {
      expect(_mapper.toRepeatMode(LoopMode.off), PlaybackRepeatMode.off);
      expect(_mapper.toRepeatMode(LoopMode.all), PlaybackRepeatMode.all);
      expect(_mapper.toRepeatMode(LoopMode.one), PlaybackRepeatMode.one);
    });

    test('toLoopMode maps service repeat modes including group', () {
      expect(_mapper.toLoopMode(AudioServiceRepeatMode.none), LoopMode.off);
      expect(_mapper.toLoopMode(AudioServiceRepeatMode.one), LoopMode.one);
      expect(_mapper.toLoopMode(AudioServiceRepeatMode.all), LoopMode.all);
      expect(_mapper.toLoopMode(AudioServiceRepeatMode.group), LoopMode.all);
    });

    test('toServiceRepeatMode maps playback repeat modes', () {
      expect(
        _mapper.toServiceRepeatMode(PlaybackRepeatMode.off),
        AudioServiceRepeatMode.none,
      );
      expect(
        _mapper.toServiceRepeatMode(PlaybackRepeatMode.all),
        AudioServiceRepeatMode.all,
      );
      expect(
        _mapper.toServiceRepeatMode(PlaybackRepeatMode.one),
        AudioServiceRepeatMode.one,
      );
    });
  });
}
