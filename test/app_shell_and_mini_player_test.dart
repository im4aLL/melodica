import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ionicons/ionicons.dart';
import 'package:melodica/app/melodica_app.dart';
import 'package:melodica/app/shell/melodica_bottom_nav_bar.dart';
import 'package:melodica/app/theme/melodica_colors.dart';
import 'package:melodica/core/fixtures/mock_fixtures.dart';
import 'package:melodica/core/models/playback_state.dart';
import 'package:melodica/core/models/track.dart';
import 'package:melodica/core/widgets/empty_error_state.dart';
import 'package:melodica/core/widgets/translucent_surface.dart';
import 'package:melodica/features/player/mock_playback_controller.dart';
import 'package:melodica/features/player/widgets/mini_player.dart';
import 'package:melodica/features/player/widgets/now_playing_sheet.dart';

void main() {
  group('MockPlaybackController', () {
    test('initializes from MockFixtures and computes normalized progress', () {
      final MockPlaybackController controller = MockPlaybackController();
      addTearDown(controller.dispose);

      expect(controller.currentTrack?.id, 'trk_01');
      expect(controller.state.isPlaying, isTrue);
      expect(controller.currentPalette.id, 'indigo_nocturne');
      expect(controller.progress, greaterThan(0.0));
      expect(controller.progress, lessThan(1.0));
    });

    test('togglePlayPause flips isPlaying and notifies listeners', () {
      final MockPlaybackController controller = MockPlaybackController();
      addTearDown(controller.dispose);
      int notifications = 0;
      controller.addListener(() => notifications++);

      controller.togglePlayPause();
      expect(controller.state.isPlaying, isFalse);
      expect(notifications, 1);

      controller.togglePlayPause();
      expect(controller.state.isPlaying, isTrue);
      expect(notifications, 2);
    });

    test('nextTrack and previousTrack respect 3-second restart and wrap around', () {
      final MockPlaybackController controller = MockPlaybackController();
      addTearDown(controller.dispose);
      final List<String> queue = controller.state.queueTrackIds;

      // Initial fixture position exceeds 3 seconds, so first previous restarts.
      controller.previousTrack();
      expect(controller.currentTrack?.id, queue.first);
      expect(controller.state.position, Duration.zero);

      // Second previous at 0:00 wraps to the last track.
      controller.previousTrack();
      expect(controller.currentTrack?.id, queue.last);
      expect(controller.state.position, Duration.zero);

      controller.nextTrack();
      expect(controller.currentTrack?.id, queue.first);
      expect(controller.state.position, Duration.zero);

      controller.nextTrack();
      expect(controller.currentTrack?.id, queue[1]);
      expect(controller.state.position, Duration.zero);
    });

    test(
      'playTrack switches active track, resets position, and updates palette',
      () {
        final MockPlaybackController controller = MockPlaybackController();
        addTearDown(controller.dispose);
        final Track amberTrack = MockFixtures.tracks.firstWhere(
          (Track track) => track.paletteId == 'amber_dusk',
        );

        controller.playTrack(amberTrack);

        expect(controller.currentTrack?.id, amberTrack.id);
        expect(controller.state.position, Duration.zero);
        expect(controller.state.isPlaying, isTrue);
        expect(controller.currentPalette.id, 'amber_dusk');
      },
    );

    test('seekTo clamps position between zero and track duration', () {
      final MockPlaybackController controller = MockPlaybackController();
      addTearDown(controller.dispose);
      final Duration duration = controller.currentTrack!.duration;

      controller.seekTo(const Duration(seconds: -10));
      expect(controller.state.position, Duration.zero);

      controller.seekTo(duration + const Duration(minutes: 5));
      expect(controller.state.position, duration);
    });

    test('handles empty track list without throwing or notifying', () {
      final MockPlaybackController controller = MockPlaybackController(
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
      addTearDown(controller.dispose);
      int notifications = 0;
      controller.addListener(() => notifications++);

      controller.togglePlayPause();
      controller.nextTrack();
      controller.previousTrack();

      expect(controller.currentTrack, isNull);
      expect(controller.progress, 0.0);
      expect(notifications, 0);
    });
  });

  group('MelodicaShell & MiniPlayer', () {
    testWidgets(
      'renders custom 4-tab bar without stock Material NavigationBar',
      (WidgetTester tester) async {
        await tester.pumpWidget(const MelodicaApp());

        expect(find.byType(MelodicaBottomNavBar), findsOneWidget);
        expect(find.byType(NavigationBar), findsNothing);
        expect(find.byType(BottomNavigationBar), findsNothing);

        expect(find.text('Library'), findsWidgets);
        expect(find.text('Playlists'), findsOneWidget);
        expect(find.text('Search'), findsOneWidget);
        expect(find.text('Downloads'), findsOneWidget);
      },
    );

    testWidgets(
      'switches theme mode via Settings screen and updates brightness',
      (WidgetTester tester) async {
        await tester.pumpWidget(const MelodicaApp());

        expect(
          Theme.of(tester.element(find.byType(MelodicaBottomNavBar)))
              .brightness,
          Brightness.dark,
        );

        await tester.tap(find.byIcon(Ionicons.settingsOutline));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('theme_mode_light')),
        );
        await tester.pumpAndSettle();

        expect(
          Theme.of(tester.element(find.byType(MelodicaBottomNavBar)))
              .brightness,
          Brightness.light,
        );
      },
    );

    testWidgets(
      'switches tabs smoothly and preserves independent navigation stacks',
      (WidgetTester tester) async {
        await tester.pumpWidget(const MelodicaApp());

        final Finder navBar = find.byType(MelodicaBottomNavBar);

        // Push nested artist -> album route in Library tab.
        await tester.tap(find.text('Klara Lindqvist').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Northern Echoes').first);
        await tester.pumpAndSettle();
        expect(find.text('01'), findsOneWidget);

        // Switch to Playlists tab and push nested playlist route.
        await tester.tap(
          find.descendant(of: navBar, matching: find.text('Playlists')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Favorites'), findsOneWidget);

        await tester.tap(find.text('Favorites'));
        await tester.pumpAndSettle();
        expect(find.text('5 tracks'), findsOneWidget);

        // Switch back to Library: nested album route is preserved.
        await tester.tap(
          find.descendant(of: navBar, matching: find.text('Library')),
        );
        await tester.pumpAndSettle();
        expect(find.text('01'), findsOneWidget);

        // Tapping active Library tab pops its stack back to root.
        await tester.tap(
          find.descendant(of: navBar, matching: find.text('Library')),
        );
        await tester.pumpAndSettle();
        expect(find.text('10 local tracks'), findsOneWidget);
      },
    );

    testWidgets(
      'system back pops nested tab route and allows root pop at tab root',
      (WidgetTester tester) async {
        await tester.pumpWidget(const MelodicaApp());

        final Finder popScopeFinder = find.byWidgetPredicate(
          (Widget widget) => widget is PopScope,
        );

        // At tab root, PopScope allows system back to exit/pop root.
        PopScope<Object?> popScope = tester.widget<PopScope<Object?>>(
          popScopeFinder.first,
        );
        expect(popScope.canPop, isTrue);

        // Push nested route on Library tab; PopScope intercepts back.
        await tester.tap(find.text('Klara Lindqvist').first);
        await tester.pumpAndSettle();
        expect(find.text('All Songs'), findsOneWidget);

        popScope = tester.widget<PopScope<Object?>>(popScopeFinder.first);
        expect(popScope.canPop, isFalse);

        // Dispatch system back; nested route pops back to Library root.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        expect(find.text('10 local tracks'), findsOneWidget);
        popScope = tester.widget<PopScope<Object?>>(popScopeFinder.first);
        expect(popScope.canPop, isTrue);
      },
    );

    testWidgets('preserves scroll position independently across tab switches', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(const MelodicaApp());

      final Finder navBar = find.byType(MelodicaBottomNavBar);
      final Finder libraryList = find.byKey(
        const PageStorageKey<String>('library_tab_scroll'),
      );
      final ScrollableState initialScrollable = tester.state<ScrollableState>(
        find
            .descendant(of: libraryList, matching: find.byType(Scrollable))
            .first,
      );
      expect(initialScrollable.position.pixels, 0);

      await tester.drag(libraryList, const Offset(0, -250));
      await tester.pumpAndSettle();
      final double scrolledOffset = initialScrollable.position.pixels;
      expect(scrolledOffset, greaterThan(100));

      // Switch to Search and Downloads, then back to Library.
      await tester.tap(
        find.descendant(of: navBar, matching: find.text('Search')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Instant local library lookup'), findsOneWidget);

      await tester.tap(
        find.descendant(of: navBar, matching: find.text('Downloads')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Aurora Station'), findsOneWidget);

      await tester.tap(
        find.descendant(of: navBar, matching: find.text('Library')),
      );
      await tester.pumpAndSettle();

      final ScrollableState restoredScrollable = tester.state<ScrollableState>(
        find
            .descendant(of: libraryList, matching: find.byType(Scrollable))
            .first,
      );
      expect(restoredScrollable.position.pixels, closeTo(scrolledOffset, 1.0));
    });

    testWidgets(
      'mini-player updates track, palette tint, and app accent across all tabs',
      (WidgetTester tester) async {
        final MockPlaybackController controller = MockPlaybackController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(MelodicaApp(playbackController: controller));

        final Finder navBar = find.byType(MelodicaBottomNavBar);
        final Finder miniPlayerFinder = find.byType(MiniPlayer);
        expect(miniPlayerFinder, findsOneWidget);
        expect(
          find.descendant(
            of: miniPlayerFinder,
            matching: find.text('Glass Harbor'),
          ),
          findsOneWidget,
        );

        final TranslucentSurface initialSurface = tester
            .widget<TranslucentSurface>(
              find.descendant(
                of: miniPlayerFinder,
                matching: find.byType(TranslucentSurface),
              ),
            );
        expect(
          initialSurface.tintColor,
          MockFixtures.paletteById('indigo_nocturne').primaryAccent,
        );

        // Toggle pause via mini-player button without opening sheet.
        await tester.tap(
          find.descendant(
            of: miniPlayerFinder,
            matching: find.byIcon(Ionicons.pause),
          ),
        );
        await tester.pumpAndSettle();
        expect(controller.state.isPlaying, isFalse);
        expect(find.byType(NowPlayingSheet), findsNothing);

        // Advance to next track via mini-player button.
        await tester.tap(
          find.descendant(
            of: miniPlayerFinder,
            matching: find.byIcon(Ionicons.playSkipForward),
          ),
        );
        await tester.pumpAndSettle();
        expect(controller.currentTrack?.title, 'Sodium Lights');
        expect(
          find.descendant(
            of: miniPlayerFinder,
            matching: find.text('Sodium Lights'),
          ),
          findsOneWidget,
        );

        // Tap a track in Search tab and verify mini-player tint & accent update.
        await tester.tap(
          find.descendant(of: navBar, matching: find.text('Search')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'Terracotta');
        await tester.pumpAndSettle();

        await tester.tap(find.text('Terracotta Sky').first);
        await tester.pumpAndSettle();
        expect(controller.currentTrack?.title, 'Terracotta Sky');
        expect(controller.currentPalette.id, 'amber_dusk');

        final TranslucentSurface updatedSurface = tester
            .widget<TranslucentSurface>(
              find.descendant(
                of: miniPlayerFinder,
                matching: find.byType(TranslucentSurface),
              ),
            );
        final Color expectedAmber = MockFixtures.paletteById('amber_dusk')
            .primaryAccent;
        expect(updatedSurface.tintColor, expectedAmber);
        expect(
          tester.element(miniPlayerFinder).melodicaColors.accent,
          MelodicaColors.dark.accent,
        );

        await tester.tap(
          find.descendant(of: navBar, matching: find.text('Downloads')),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: miniPlayerFinder,
            matching: find.text('Terracotta Sky'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'tapping or swiping up opens Now Playing sheet with working controls',
      (WidgetTester tester) async {
        final MockPlaybackController controller = MockPlaybackController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(MelodicaApp(playbackController: controller));

        final Finder miniPlayerFinder = find.byType(MiniPlayer);

        // Tap mini-player body to open sheet.
        await tester.tap(
          find.descendant(
            of: miniPlayerFinder,
            matching: find.text('Glass Harbor'),
          ),
        );
        await tester.pumpAndSettle();
        final Finder sheetFinder = find.byType(NowPlayingSheet);
        expect(sheetFinder, findsOneWidget);
        expect(find.text('NOW PLAYING'), findsOneWidget);

        // Exercise transport controls inside the Now Playing placeholder sheet.
        await tester.tap(
          find.descendant(
            of: sheetFinder,
            matching: find.byIcon(Ionicons.playSkipForward),
          ),
        );
        await tester.pumpAndSettle();
        expect(controller.currentTrack?.title, 'Sodium Lights');

        await tester.tap(
          find.descendant(
            of: sheetFinder,
            matching: find.byIcon(Ionicons.playSkipBack),
          ),
        );
        await tester.pumpAndSettle();
        expect(controller.currentTrack?.title, 'Glass Harbor');

        await tester.tap(
          find.descendant(
            of: sheetFinder,
            matching: find.byIcon(Ionicons.pause),
          ),
        );
        await tester.pumpAndSettle();
        expect(controller.state.isPlaying, isFalse);

        // Close sheet.
        await tester.tap(find.byIcon(Ionicons.chevronDown));
        await tester.pumpAndSettle();
        expect(sheetFinder, findsNothing);

        // Swipe up on mini-player to open sheet.
        await tester.drag(miniPlayerFinder, const Offset(0, -100));
        await tester.pumpAndSettle();
        expect(sheetFinder, findsOneWidget);
      },
    );

    testWidgets('LibraryTabScreen renders empty state when tracks are empty', (
      WidgetTester tester,
    ) async {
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

      await tester.pumpWidget(MelodicaApp(playbackController: emptyController));

      expect(find.byType(EmptyErrorState), findsOneWidget);
      expect(find.text('No Local Tracks'), findsOneWidget);
    });

    testWidgets(
      'scrollable content clears mini-player at bottom so last item is never obscured',
      (WidgetTester tester) async {
        await tester.pumpWidget(const MelodicaApp());

        await tester.tap(find.text('Songs'));
        await tester.pumpAndSettle();

        final Track lastTrack = MockFixtures.tracks.last;
        final Finder libraryList = find.byKey(
          const PageStorageKey<String>('library_tab_scroll'),
        );

        await tester.scrollUntilVisible(
          find.text(lastTrack.title),
          300,
          scrollable: find
              .descendant(of: libraryList, matching: find.byType(Scrollable))
              .first,
        );
        await tester.pumpAndSettle();

        final Rect lastItemRect = tester.getRect(find.text(lastTrack.title));
        final Rect miniPlayerRect = tester.getRect(find.byType(MiniPlayer));

        expect(lastItemRect.bottom, lessThanOrEqualTo(miniPlayerRect.top));
      },
    );
  });
}
