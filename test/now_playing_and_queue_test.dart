import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ionicons/ionicons.dart';
import 'package:melodica/app/melodica_app.dart';
import 'package:melodica/app/shell/melodica_bottom_nav_bar.dart';
import 'package:melodica/app/theme/melodica_colors.dart';
import 'package:melodica/core/fixtures/mock_fixtures.dart';
import 'package:melodica/core/models/album_palette.dart';
import 'package:melodica/core/models/playback_state.dart';
import 'package:melodica/core/models/track.dart';
import 'package:melodica/features/player/mock_playback_controller.dart';
import 'package:melodica/features/player/now_playing_atmosphere.dart';
import 'package:melodica/features/player/widgets/mini_player.dart';
import 'package:melodica/features/player/widgets/now_playing_seek_bar.dart';
import 'package:melodica/features/player/widgets/now_playing_sheet.dart';
import 'package:melodica/features/player/widgets/up_next_queue_sheet.dart';

void main() {
  group('MockPlaybackController queue and mode controls', () {
    test('toggleShuffle flips isShuffleEnabled and notifies listeners', () {
      final MockPlaybackController controller = MockPlaybackController();
      addTearDown(controller.dispose);
      int notifications = 0;
      controller.addListener(() => notifications++);

      expect(controller.state.isShuffleEnabled, isFalse);

      controller.toggleShuffle();
      expect(controller.state.isShuffleEnabled, isTrue);
      expect(notifications, 1);

      controller.toggleShuffle();
      expect(controller.state.isShuffleEnabled, isFalse);
      expect(notifications, 2);
    });

    test('cycleRepeatMode cycles off -> all -> one -> off', () {
      final MockPlaybackController controller = MockPlaybackController(
        initialState: const PlaybackQueueState(
          currentTrackId: 'trk_01',
          queueTrackIds: <String>['trk_01', 'trk_02'],
          position: Duration.zero,
          isPlaying: true,
          isShuffleEnabled: false,
          repeatMode: PlaybackRepeatMode.off,
        ),
      );
      addTearDown(controller.dispose);

      expect(controller.state.repeatMode, PlaybackRepeatMode.off);

      controller.cycleRepeatMode();
      expect(controller.state.repeatMode, PlaybackRepeatMode.all);

      controller.cycleRepeatMode();
      expect(controller.state.repeatMode, PlaybackRepeatMode.one);

      controller.cycleRepeatMode();
      expect(controller.state.repeatMode, PlaybackRepeatMode.off);
    });

    test('upNextTracks, reorderUpNext, removeUpNextAt, and clearUpNext update queue live',
        () {
      final MockPlaybackController controller = MockPlaybackController();
      addTearDown(controller.dispose);

      // Initial queue: ['trk_01', 'trk_02', 'trk_03', 'trk_05', 'trk_09'].
      expect(
        controller.upNextTracks.map((Track t) => t.id).toList(),
        <String>['trk_02', 'trk_03', 'trk_05', 'trk_09'],
      );

      // Move first upcoming track ('trk_02') to index 2.
      controller.reorderUpNext(0, 2);
      expect(
        controller.upNextTracks.map((Track t) => t.id).toList(),
        <String>['trk_03', 'trk_05', 'trk_02', 'trk_09'],
      );
      expect(controller.currentTrack?.id, 'trk_01');

      // Remove index 1 ('trk_05') from queue only (track stays in library).
      controller.removeUpNextAt(1);
      expect(
        controller.upNextTracks.map((Track t) => t.id).toList(),
        <String>['trk_03', 'trk_02', 'trk_09'],
      );
      expect(
        controller.tracks.any((Track t) => t.id == 'trk_05'),
        isTrue,
      );

      // Clear remaining upcoming tracks.
      controller.clearUpNext();
      expect(controller.upNextTracks, isEmpty);
      expect(controller.currentTrack?.id, 'trk_01');
    });
  });

  group('NowPlayingAtmosphere contrast and tinting', () {
    test('maintains WCAG AA contrast across all mock palettes in Dark and Light modes',
        () {
      for (final MelodicaColors baseColors in <MelodicaColors>[
        MelodicaColors.dark,
        MelodicaColors.light,
      ]) {
        for (final AlbumPalette palette in MockFixtures.palettes) {
          final NowPlayingAtmosphere atmosphere = NowPlayingAtmosphere.resolve(
            palette: palette,
            baseColors: baseColors,
          );
          final List<Color> stops = <Color>[
            atmosphere.gradientTop,
            atmosphere.gradientMid,
            atmosphere.gradientBottom,
          ];

          for (final Color stop in stops) {
            expect(
              NowPlayingAtmosphere.contrastRatio(atmosphere.accent, stop),
              greaterThanOrEqualTo(4.5),
              reason:
                  'Accent contrast failed for ${palette.id} in ${baseColors.brightness}',
            );
            expect(
              NowPlayingAtmosphere.contrastRatio(atmosphere.textPrimary, stop),
              greaterThanOrEqualTo(4.5),
              reason:
                  'Primary text contrast failed for ${palette.id} in ${baseColors.brightness}',
            );
            expect(
              NowPlayingAtmosphere.contrastRatio(
                atmosphere.textSecondary,
                stop,
              ),
              greaterThanOrEqualTo(4.5),
              reason:
                  'Secondary text contrast failed for ${palette.id} in ${baseColors.brightness}',
            );
          }

          expect(
            NowPlayingAtmosphere.contrastRatio(
              atmosphere.accent,
              atmosphere.onAccent,
            ),
            greaterThanOrEqualTo(4.5),
            reason:
                'onAccent contrast failed for ${palette.id} in ${baseColors.brightness}',
          );
        }
      }
    });

    test('produces distinct tinted backdrops for different artwork palettes', () {
      final NowPlayingAtmosphere indigo = NowPlayingAtmosphere.resolve(
        palette: MockFixtures.paletteById('indigo_nocturne'),
        baseColors: MelodicaColors.dark,
      );
      final NowPlayingAtmosphere amber = NowPlayingAtmosphere.resolve(
        palette: MockFixtures.paletteById('amber_dusk'),
        baseColors: MelodicaColors.dark,
      );

      expect(indigo.gradientTop, isNot(equals(amber.gradientTop)));
      expect(indigo.accent, isNot(equals(amber.accent)));
    });
  });

  group('NowPlayingSheet UI and interactions', () {
    testWidgets(
      'opens from mini-player, tints dynamically in Dark and Light modes, and supports drag-down-to-dismiss',
      (WidgetTester tester) async {
        final MockPlaybackController controller = MockPlaybackController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(MelodicaApp(playbackController: controller));

        // Open Now Playing via mini-player tap.
        await tester.tap(
          find.descendant(
            of: find.byType(MiniPlayer),
            matching: find.text('Glass Harbor'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(NowPlayingSheet), findsOneWidget);
        expect(find.text('Klara Lindqvist - Northern Echoes'), findsOneWidget);

        // Verify atmospheric gradient reflects indigo_nocturne.
        DecoratedBox backdrop = tester.widget<DecoratedBox>(
          find.byKey(const ValueKey<String>('now_playing_atmosphere_backdrop')),
        );
        final LinearGradient indigoGradient =
            (backdrop.decoration as BoxDecoration).gradient! as LinearGradient;

        // Switch to amber_dusk track and verify atmospheric gradient updates.
        final Track amberTrack = MockFixtures.tracks.firstWhere(
          (Track track) => track.paletteId == 'amber_dusk',
        );
        controller.playTrack(amberTrack);
        await tester.pumpAndSettle();

        backdrop = tester.widget<DecoratedBox>(
          find.byKey(const ValueKey<String>('now_playing_atmosphere_backdrop')),
        );
        final LinearGradient amberGradient =
            (backdrop.decoration as BoxDecoration).gradient! as LinearGradient;
        expect(
          amberGradient.colors.first,
          isNot(equals(indigoGradient.colors.first)),
        );

        // Short drag down below threshold snaps back without dismissing.
        await tester.drag(
          find.byKey(const ValueKey<String>('now_playing_drag_surface')),
          const Offset(0, 40),
        );
        await tester.pumpAndSettle();
        expect(find.byType(NowPlayingSheet), findsOneWidget);

        // Full drag down dismisses Now Playing back to the mini-player.
        await tester.drag(
          find.byKey(const ValueKey<String>('now_playing_drag_surface')),
          const Offset(0, 260),
        );
        await tester.pumpAndSettle();
        expect(find.byType(NowPlayingSheet), findsNothing);
        expect(find.byType(MiniPlayer), findsOneWidget);

        // Switch to Light mode via Settings and reopen Now Playing to verify Light atmospheric tinting.
        await tester.tap(find.byIcon(Ionicons.settingsOutline));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('theme_mode_light')));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Ionicons.arrowBack));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(MiniPlayer),
            matching: find.text('Terracotta Sky'),
          ),
        );
        await tester.pumpAndSettle();

        backdrop = tester.widget<DecoratedBox>(
          find.byKey(const ValueKey<String>('now_playing_atmosphere_backdrop')),
        );
        final LinearGradient lightGradient =
            (backdrop.decoration as BoxDecoration).gradient! as LinearGradient;
        expect(
          lightGradient.colors.first.computeLuminance(),
          greaterThan(0.5),
        );
      },
    );

    testWidgets(
      'controls favorite, shuffle, repeat cycle, seek bar live scrubbing, and add to playlist',
      (WidgetTester tester) async {
        final MockPlaybackController controller = MockPlaybackController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(MelodicaApp(playbackController: controller));

        await tester.tap(
          find.descendant(
            of: find.byType(MiniPlayer),
            matching: find.text('Glass Harbor'),
          ),
        );
        await tester.pumpAndSettle();

        // Favorite toggle flips current track's favorite flag.
        expect(controller.currentTrack?.isFavorite, isTrue);
        await tester.tap(
          find.byKey(const ValueKey<String>('now_playing_favorite_button')),
        );
        await tester.pumpAndSettle();
        expect(controller.currentTrack?.isFavorite, isFalse);

        // Shuffle toggle flips isShuffleEnabled.
        expect(controller.state.isShuffleEnabled, isFalse);
        await tester.tap(
          find.byKey(const ValueKey<String>('now_playing_shuffle_button')),
        );
        await tester.pumpAndSettle();
        expect(controller.state.isShuffleEnabled, isTrue);

        // Verify shuffle and repeat icons are vertically centered with play/pause.
        final double playPauseCenterY = tester
            .getCenter(
              find.descendant(
                of: find.byKey(
                  const ValueKey<String>('now_playing_play_pause_button'),
                ),
                matching: find.byType(Icon),
              ),
            )
            .dy;
        final double shuffleCenterY = tester
            .getCenter(
              find.descendant(
                of: find.byKey(
                  const ValueKey<String>('now_playing_shuffle_button'),
                ),
                matching: find.byType(Icon),
              ),
            )
            .dy;
        final double repeatCenterY = tester
            .getCenter(
              find.descendant(
                of: find.byKey(
                  const ValueKey<String>('now_playing_repeat_button'),
                ),
                matching: find.byType(Icon),
              ),
            )
            .dy;
        expect(shuffleCenterY, closeTo(playPauseCenterY, 0.01));
        expect(repeatCenterY, closeTo(playPauseCenterY, 0.01));

        // Repeat cycles All -> One -> Off -> All.
        expect(controller.state.repeatMode, PlaybackRepeatMode.all);
        await tester.tap(
          find.byKey(const ValueKey<String>('now_playing_repeat_button')),
        );
        await tester.pumpAndSettle();
        expect(controller.state.repeatMode, PlaybackRepeatMode.one);
        expect(find.byIcon(Ionicons.repeatSharp), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('now_playing_repeat_button')),
        );
        await tester.pumpAndSettle();
        expect(controller.state.repeatMode, PlaybackRepeatMode.off);

        // Seek bar live scrubbing preview and commit.
        final Finder seekTrack = find.byKey(
          const ValueKey<String>('now_playing_seek_track'),
        );
        expect(find.byType(NowPlayingSeekBar), findsOneWidget);
        final Rect trackRect = tester.getRect(seekTrack);
        final Duration initialPosition = controller.state.position;

        final TestGesture gesture = await tester.startGesture(
          Offset(trackRect.left + trackRect.width * 0.2, trackRect.center.dy),
        );
        await tester.pump();
        await gesture.moveTo(
          Offset(trackRect.left + trackRect.width * 0.75, trackRect.center.dy),
        );
        await tester.pump();

        // While scrubbing, the live preview pill is visible (opacity 1.0) and
        // position has not yet committed to the controller.
        final AnimatedOpacity previewOpacity = tester.widget<AnimatedOpacity>(
          find.ancestor(
            of: find.byKey(const ValueKey<String>('now_playing_scrub_preview')),
            matching: find.byType(AnimatedOpacity),
          ),
        );
        expect(previewOpacity.opacity, 1.0);
        expect(controller.state.position, initialPosition);

        await gesture.up();
        await tester.pumpAndSettle();

        // After releasing, controller seeks close to 75% of track duration.
        final int expectedSeconds =
            (controller.currentTrack!.duration.inSeconds * 0.75).round();
        expect(
          controller.state.position.inSeconds,
          closeTo(expectedSeconds, 6),
        );

        // Add to Playlist opens the multi-select playlist picker and saves selection.
        await tester.tap(
          find.byKey(
            const ValueKey<String>('now_playing_add_to_playlist_button'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Late Night Drive'), findsOneWidget);
        expect(find.text('Focus & Ambient'), findsOneWidget);
        await tester.tap(find.text('Focus & Ambient'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('add_to_playlist_save_button')),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Added "Glass Harbor" to Focus & Ambient'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'handles idle state when currentTrack is null without throwing',
      (WidgetTester tester) async {
        final MockPlaybackController emptyController = MockPlaybackController(
          tracks: const <Track>[],
          initialState: const PlaybackQueueState(
            currentTrackId: null,
            queueTrackIds: <String>[],
            position: Duration.zero,
            isPlaying: false,
            isShuffleEnabled: false,
            repeatMode: PlaybackRepeatMode.off,
          ),
        );
        addTearDown(emptyController.dispose);

        await tester.pumpWidget(
          MelodicaApp(playbackController: emptyController),
        );

        // MiniPlayer hides itself when no track is loaded.
        expect(
          find.byKey(const ValueKey<String>('mini_player_close_button')),
          findsNothing,
        );

        // Open NowPlayingSheet directly to verify its idle state.
        showNowPlayingSheet(
          context: tester.element(find.byType(MelodicaBottomNavBar)),
          controller: emptyController,
        );
        await tester.pumpAndSettle();

        final Finder sheetFinder = find.byType(NowPlayingSheet);
        expect(sheetFinder, findsOneWidget);
        expect(
          find.descendant(
            of: sheetFinder,
            matching: find.text('Nothing Playing'),
          ),
          findsOneWidget,
        );
        expect(find.text('Select a track from your library'), findsOneWidget);

        // Favorite and Add to Playlist are safely disabled when idle.
        await tester.tap(
          find.byKey(const ValueKey<String>('now_playing_favorite_button')),
        );
        await tester.tap(
          find.byKey(
            const ValueKey<String>('now_playing_add_to_playlist_button'),
          ),
        );
        await tester.pumpAndSettle();

        // Opening Up Next in idle state displays empty queue state.
        await tester.tap(
          find.byKey(const ValueKey<String>('now_playing_up_next_button')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Queue Is Empty'), findsOneWidget);
      },
    );

    testWidgets(
      'tapping close button on MiniPlayer stops playback and hides MiniPlayer',
      (WidgetTester tester) async {
        final MockPlaybackController controller = MockPlaybackController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(MelodicaApp(playbackController: controller));

        expect(controller.currentTrack, isNotNull);
        expect(
          find.byKey(const ValueKey<String>('mini_player_close_button')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('mini_player_close_button')),
        );
        await tester.pumpAndSettle();

        expect(controller.currentTrack, isNull);
        expect(controller.state.isPlaying, isFalse);
        expect(controller.state.queueTrackIds, isEmpty);
        expect(
          find.byKey(const ValueKey<String>('mini_player_close_button')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'tapping stop button on NowPlayingSheet stops playback, pops sheet, and hides MiniPlayer',
      (WidgetTester tester) async {
        final MockPlaybackController controller = MockPlaybackController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(MelodicaApp(playbackController: controller));

        await tester.tap(find.byType(MiniPlayer));
        await tester.pumpAndSettle();

        expect(find.byType(NowPlayingSheet), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('now_playing_stop_button')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('now_playing_stop_button')),
        );
        await tester.pumpAndSettle();

        expect(find.byType(NowPlayingSheet), findsNothing);
        expect(controller.currentTrack, isNull);
        expect(controller.state.isPlaying, isFalse);
        expect(
          find.byKey(const ValueKey<String>('mini_player_close_button')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'renders without overflow on compact scaled viewports and handles repeated drag snap-backs',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 420);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final MockPlaybackController controller = MockPlaybackController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark().copyWith(
              extensions: const <ThemeExtension<dynamic>>[MelodicaColors.dark],
            ),
            builder: (BuildContext context, Widget? child) {
              return MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(1.3),
                ),
                child: child!,
              );
            },
            home: NowPlayingSheet(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(NowPlayingSheet), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Perform repeated partial downward drags to exercise snap-back reuse.
        for (int i = 0; i < 3; i++) {
          await tester.drag(
            find.byKey(const ValueKey<String>('now_playing_drag_surface')),
            const Offset(0, 45),
          );
          await tester.pumpAndSettle();
          expect(find.byType(NowPlayingSheet), findsOneWidget);
        }

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'NowPlayingSeekBar renders safely when narrower than scrub preview pill',
      (WidgetTester tester) async {
        final NowPlayingAtmosphere atmosphere = NowPlayingAtmosphere.resolve(
          palette: MockFixtures.palettes.first,
          baseColors: MelodicaColors.dark,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 40,
                  child: NowPlayingSeekBar(
                    position: const Duration(seconds: 30),
                    duration: const Duration(minutes: 3),
                    atmosphere: atmosphere,
                    onSeek: (Duration _) {},
                  ),
                ),
              ),
            ),
          ),
        );

        expect(find.byType(NowPlayingSeekBar), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('UpNextQueueSheet', () {
    testWidgets(
      'tapping an upcoming track jumps playback to it and highlights it as current',
      (WidgetTester tester) async {
        final MockPlaybackController controller = MockPlaybackController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(MelodicaApp(playbackController: controller));

        await tester.tap(
          find.descendant(
            of: find.byType(MiniPlayer),
            matching: find.text('Glass Harbor'),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('now_playing_up_next_button')),
        );
        await tester.pumpAndSettle();

        expect(controller.currentTrack?.id, 'trk_01');

        // Tap 'Terracotta Sky' ('trk_05') in the upcoming list.
        await tester.tap(find.text('Terracotta Sky'));
        await tester.pumpAndSettle();

        expect(controller.currentTrack?.id, 'trk_05');
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('up_next_current_track')),
            matching: find.text('Terracotta Sky'),
          ),
          findsOneWidget,
        );
      },
    );
    testWidgets(
      'highlights current track, reorders live, removes by button and swipe, and shows empty state',
      (WidgetTester tester) async {
        final MockPlaybackController controller = MockPlaybackController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(MelodicaApp(playbackController: controller));

        // Open Now Playing -> Up Next queue sheet.
        await tester.tap(
          find.descendant(
            of: find.byType(MiniPlayer),
            matching: find.text('Glass Harbor'),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('now_playing_up_next_button')),
        );
        await tester.pumpAndSettle();

        expect(find.byType(UpNextQueueSheet), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('up_next_current_track')),
          findsOneWidget,
        );
        expect(find.text('4 tracks up next'), findsOneWidget);

        // Reorder first upcoming track ('trk_02' / Sodium Lights) downward.
        final Finder dragHandle = find.byKey(
          const ValueKey<String>('up_next_drag_handle_trk_02'),
        );
        await tester.drag(dragHandle, const Offset(0, 140));
        await tester.pumpAndSettle();

        expect(
          controller.upNextTracks.first.id,
          isNot(equals('trk_02')),
        );

        // Remove 'trk_03' via remove button.
        await tester.tap(
          find.byKey(const ValueKey<String>('up_next_remove_trk_03')),
        );
        await tester.pumpAndSettle();
        expect(
          controller.upNextTracks.any((Track t) => t.id == 'trk_03'),
          isFalse,
        );
        expect(find.text('3 tracks up next'), findsOneWidget);

        // Swipe 'trk_05' right-to-left to remove from queue.
        await tester.drag(
          find.byKey(const ValueKey<String>('up_next_item_trk_05')),
          const Offset(-400, 0),
        );
        await tester.pumpAndSettle();
        expect(
          controller.upNextTracks.any((Track t) => t.id == 'trk_05'),
          isFalse,
        );
        expect(find.text('2 tracks up next'), findsOneWidget);

        // Clear remaining upcoming tracks to verify empty queue state.
        await tester.tap(find.text('Clear'));
        await tester.pumpAndSettle();

        expect(controller.upNextTracks, isEmpty);
        expect(
          find.byKey(const ValueKey<String>('up_next_empty_state')),
          findsOneWidget,
        );
        expect(find.text('No Tracks Up Next'), findsOneWidget);
      },
    );
  });
}
