import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ionicons/ionicons.dart';
import 'package:melodica/app/melodica_app.dart';
import 'package:melodica/core/fixtures/mock_fixtures.dart';
import 'package:melodica/core/models/playback_state.dart';
import 'package:melodica/core/models/track.dart';
import 'package:melodica/features/library/artist_detail_screen.dart';
import 'package:melodica/features/library/library_models.dart';
import 'package:melodica/features/library/widgets/quick_access_strip.dart';
import 'package:melodica/features/library/widgets/track_list_tile.dart';
import 'package:melodica/features/player/mock_playback_controller.dart';
import 'package:melodica/features/player/widgets/mini_player.dart';

void main() {
  group('LibraryCatalog', () {
    test('groups artists by albumArtist with artist fallback and loose singles',
        () {
      final List<ArtistSummary> artists =
          LibraryCatalog.groupArtists(MockFixtures.tracks);

      final ArtistSummary klara = artists.firstWhere(
        (ArtistSummary item) => item.name == 'Klara Lindqvist',
      );
      expect(klara.albums.length, 1);
      expect(klara.albums.first.title, 'Northern Echoes');
      expect(klara.albums.first.tracks.length, 3);
      expect(klara.looseSongs.length, 1);
      expect(klara.looseSongs.first.title, 'Midnight Ferry');
      expect(klara.allSongs.length, 4);
      expect(klara.metadataSummary, '1 album - 4 songs');
      expect(artists.last.name, 'Unknown Artist');
    });

    test('normalizes artist casing and whitespace consistently across grouping',
        () {
      final List<Track> mixedCaseTracks = <Track>[
        Track(
          id: 't1',
          fileName: 'a.mp3',
          title: 'Track One',
          artist: 'Klara Lindqvist',
          albumArtist: 'Klara Lindqvist',
          album: 'Shared Album',
          trackNumber: 1,
          duration: const Duration(minutes: 3),
          dateAdded: DateTime(2026, 11, 20),
        ),
        Track(
          id: 't2',
          fileName: 'b.mp3',
          title: 'Track Two',
          artist: '  klara lindqvist ',
          albumArtist: '  klara lindqvist  ',
          album: 'Shared Album',
          trackNumber: 2,
          duration: const Duration(minutes: 4),
          dateAdded: DateTime(2026, 11, 21),
        ),
        Track(
          id: 't3',
          fileName: 'c.mp3',
          title: 'Blank Artist Track',
          artist: '   ',
          album: 'Orphan Album',
          duration: const Duration(minutes: 2),
          dateAdded: DateTime(2026, 11, 22),
        ),
      ];

      final List<ArtistSummary> artists =
          LibraryCatalog.groupArtists(mixedCaseTracks);
      expect(artists.length, 2);
      expect(artists.first.name, 'Klara Lindqvist');
      expect(artists.first.albums.length, 1);
      expect(artists.first.albums.first.tracks.length, 2);
      expect(artists.last.name, 'Unknown Artist');
      expect(artists.last.albums.first.artist, 'Unknown Artist');
    });

    test('groups albums in trackNumber order and excludes Unknown Album', () {
      final List<AlbumSummary> albums =
          LibraryCatalog.groupAlbums(MockFixtures.tracks);

      expect(
        albums.any((AlbumSummary a) => a.title == 'Unknown Album'),
        isFalse,
      );
      final AlbumSummary northern = albums.firstWhere(
        (AlbumSummary a) => a.title == 'Northern Echoes',
      );
      expect(
        northern.tracks.map((Track t) => t.trackNumber).toList(),
        <int?>[1, 2, 3],
      );
      expect(northern.formattedDuration, '13:04');
    });

    test('sorts songs by titleAsc, recentlyAdded, and artist', () {
      final List<Track> byTitle = LibraryCatalog.sortSongs(
        MockFixtures.tracks,
        SongSortOrder.titleAsc,
      );
      expect(byTitle.first.title, 'Canopy Drift');

      final List<Track> byRecent = LibraryCatalog.sortSongs(
        MockFixtures.tracks,
        SongSortOrder.recentlyAdded,
      );
      expect(byRecent.first.id, 'trk_10');

      final List<Track> byArtist = LibraryCatalog.sortSongs(
        MockFixtures.tracks,
        SongSortOrder.artist,
      );
      expect(byArtist.first.artist, 'Aoi Takahashi');
      expect(byArtist.last.artist, 'Unknown Artist');
    });
  });

  group('MockPlaybackController library actions', () {
    test('playNext, addToQueue, toggleFavorite, playShuffled, and removeTrack',
        () async {
      final MockPlaybackController controller = MockPlaybackController();
      addTearDown(controller.dispose);

      final Track current = controller.currentTrack!;
      final List<String> initialQueue =
          List<String>.of(controller.state.queueTrackIds);

      // playNext on the active track is a no-op and preserves queue order.
      controller.playNext(current);
      expect(controller.state.queueTrackIds, initialQueue);

      final Track terracotta = MockFixtures.tracks
          .firstWhere((Track item) => item.id == 'trk_05');
      final Track canopy = MockFixtures.tracks
          .firstWhere((Track item) => item.id == 'trk_07');

      controller.playNext(canopy);
      expect(controller.state.queueTrackIds[1], 'trk_07');

      controller.addToQueue(terracotta);
      expect(controller.state.queueTrackIds.contains('trk_05'), isTrue);

      final bool? toggled = await controller.catalog.toggleFavorite('trk_02');
      expect(toggled, isTrue);
      expect(
        controller.tracks
            .firstWhere((Track item) => item.id == 'trk_02')
            .isFavorite,
        isTrue,
      );

      controller.playShuffled(
        MockFixtures.tracks.take(3).toList(),
        random: math.Random(42),
      );
      expect(controller.state.isShuffleEnabled, isTrue);
      expect(controller.state.isPlaying, isTrue);

      final int initialCount = controller.tracks.length;
      controller.removeTrack('trk_04');
      expect(controller.tracks.length, initialCount - 1);
    });

    test('removeTrack advances to following track when deleting active track',
        () {
      final MockPlaybackController controller = MockPlaybackController(
        initialState: const PlaybackQueueState(
          currentTrackId: 'trk_02',
          queueTrackIds: <String>['trk_01', 'trk_02', 'trk_03', 'trk_05'],
          position: Duration(seconds: 30),
          isPlaying: true,
          isShuffleEnabled: false,
          repeatMode: PlaybackRepeatMode.off,
        ),
      );
      addTearDown(controller.dispose);

      // Deleting trk_02 (index 1) should advance to trk_03, not jump to trk_01.
      controller.removeTrack('trk_02');
      expect(controller.state.currentTrackId, 'trk_03');
      expect(controller.state.position, Duration.zero);

      // Deleting the last item in queue (trk_05) should wrap to index 0 (trk_01).
      controller.playTrack(
        MockFixtures.tracks.firstWhere((Track t) => t.id == 'trk_05'),
      );
      controller.removeTrack('trk_05');
      expect(controller.state.currentTrackId, 'trk_01');
    });
  });

  group('Library Screens UI', () {
    testWidgets(
        'navigates Library -> Artists -> Artist Detail -> Album Detail and updates mini-player',
        (WidgetTester tester) async {
      await tester.pumpWidget(const MelodicaApp());

      expect(find.text('Klara Lindqvist'), findsWidgets);
      await tester.tap(find.text('1 album - 4 songs'));
      await tester.pumpAndSettle();

      // Artist Detail shows Albums section and All Songs including loose single.
      expect(find.text('Albums'), findsOneWidget);
      expect(find.text('All Songs'), findsOneWidget);
      expect(find.text('Northern Echoes'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Midnight Ferry'),
        200,
        scrollable: find
            .descendant(
              of: find.byType(ArtistDetailScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('Midnight Ferry'), findsOneWidget);

      // Scroll back up to Northern Echoes and navigate into Album Detail.
      await tester.ensureVisible(find.text('Northern Echoes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Northern Echoes'));
      await tester.pumpAndSettle();

      expect(find.text('3 tracks - 13:04'), findsOneWidget);
      expect(find.text('Play'), findsOneWidget);
      expect(find.text('Shuffle'), findsOneWidget);
      expect(find.text('01'), findsOneWidget);

      // Tap a song to update MiniPlayer.
      await tester.tap(find.text('Sodium Lights'));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(MiniPlayer),
          matching: find.text('Sodium Lights'),
        ),
        findsOneWidget,
      );
    });

    testWidgets(
        'Songs segment live sort selector reorders tracks and Quick Access switches',
        (WidgetTester tester) async {
      await tester.pumpWidget(const MelodicaApp());

      // Recently Added Quick Access includes untitled_tape_demo (never played).
      final Finder quickAccess = find.byType(QuickAccessStrip);
      expect(
        find.descendant(
          of: quickAccess,
          matching: find.text('untitled_tape_demo'),
        ),
        findsOneWidget,
      );

      // Toggle Quick Access strip to Recently Played: untitled_tape_demo
      // disappears and Glass Harbor (most recently played) is shown.
      await tester.tap(find.text('Recently Played'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: quickAccess,
          matching: find.text('untitled_tape_demo'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: quickAccess,
          matching: find.text('Glass Harbor'),
        ),
        findsOneWidget,
      );

      // Switch to Songs segment.
      await tester.tap(find.text('Songs'));
      await tester.pumpAndSettle();

      // Title A-Z: Canopy Drift is the first TrackListTile, above Frost on Rail.
      final Finder songTiles = find.byType(TrackListTile);
      final double canopyInitialY = tester
          .getTopLeft(
            find.descendant(
              of: songTiles,
              matching: find.text('Canopy Drift'),
            ),
          )
          .dy;
      final double frostInitialY = tester
          .getTopLeft(
            find.descendant(
              of: songTiles,
              matching: find.text('Frost on Rail (feat. Soren Vale)'),
            ),
          )
          .dy;
      expect(canopyInitialY, lessThan(frostInitialY));

      // Sort by Recently Added: untitled_tape_demo (trk_10) moves above Canopy Drift.
      await tester.tap(find.text('Recently Added').last);
      await tester.pumpAndSettle();

      final double untitledRecentY = tester
          .getTopLeft(
            find.descendant(
              of: songTiles,
              matching: find.text('untitled_tape_demo'),
            ),
          )
          .dy;
      final double canopyRecentY = tester
          .getTopLeft(
            find.descendant(
              of: songTiles,
              matching: find.text('Canopy Drift'),
            ),
          )
          .dy;
      expect(untitledRecentY, lessThan(canopyRecentY));

      // Sort by Artist: Aoi Takahashi's Canopy Drift is above Klara Lindqvist's Glass Harbor.
      await tester.tap(find.text('Artist'));
      await tester.pumpAndSettle();

      final double canopyArtistY = tester
          .getTopLeft(
            find.descendant(
              of: songTiles,
              matching: find.text('Canopy Drift'),
            ),
          )
          .dy;
      final double glassArtistY = tester
          .getTopLeft(
            find.descendant(
              of: songTiles,
              matching: find.text('Glass Harbor'),
            ),
          )
          .dy;
      expect(canopyArtistY, lessThan(glassArtistY));
    });

    testWidgets(
        'Albums segment displays grid and Album Detail Play/Shuffle update playback',
        (WidgetTester tester) async {
      final MockPlaybackController controller = MockPlaybackController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(MelodicaApp(playbackController: controller));

      await tester.tap(find.text('Albums'));
      await tester.pumpAndSettle();

      expect(find.text('Desert Telemetry'), findsOneWidget);
      await tester.ensureVisible(find.text('Desert Telemetry'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Desert Telemetry'));
      await tester.pumpAndSettle();

      expect(find.text('Terracotta Sky'), findsOneWidget);
      expect(find.text('Canyon Relay'), findsOneWidget);

      // Tap Play button -> starts Terracotta Sky in MiniPlayer.
      await tester.tap(find.text('Play'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(MiniPlayer),
          matching: find.text('Terracotta Sky'),
        ),
        findsOneWidget,
      );

      // Tap Shuffle button -> enables shuffle in controller.
      await tester.tap(find.text('Shuffle'));
      await tester.pumpAndSettle();
      expect(controller.state.isShuffleEnabled, isTrue);
      expect(controller.state.isPlaying, isTrue);
    });

    testWidgets(
        'track overflow menu toggles favorite, opens playlist picker, and delete dialog supports cancel and confirm',
        (WidgetTester tester) async {
      final MockPlaybackController controller = MockPlaybackController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(MelodicaApp(playbackController: controller));

      await tester.tap(find.text('Songs'));
      await tester.pumpAndSettle();

      // First track in Title A-Z is Canopy Drift (currently favorited -> shows Unfavorite).
      await tester.tap(find.byIcon(Ionicons.ellipsisVertical).first);
      await tester.pumpAndSettle();

      expect(find.text('Play Next'), findsOneWidget);
      expect(find.text('Add to Queue'), findsOneWidget);
      expect(find.text('Add to Playlist'), findsOneWidget);
      expect(find.text('Unfavorite'), findsOneWidget);
      expect(find.text('Edit Song Info'), findsOneWidget);
      expect(find.text('Delete from Device'), findsOneWidget);

      // Toggle Unfavorite -> verifies controller state flips to false.
      await tester.tap(find.text('Unfavorite'));
      await tester.pumpAndSettle();
      expect(
        controller.tracks
            .firstWhere((Track item) => item.id == 'trk_07')
            .isFavorite,
        isFalse,
      );

      // Re-open overflow sheet: label now reads Favorite, and test Add to Playlist.
      await tester.tap(find.byIcon(Ionicons.ellipsisVertical).first);
      await tester.pumpAndSettle();
      expect(find.text('Favorite'), findsOneWidget);

      await tester.tap(find.text('Add to Playlist'));
      await tester.pumpAndSettle();
      expect(find.text('Late Night Drive'), findsOneWidget);
      expect(find.text('Create New Playlist'), findsOneWidget);
      await tester.tap(find.text('Focus & Ambient'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('add_to_playlist_save_button')),
      );
      await tester.pumpAndSettle();

      // Re-open overflow sheet and open Delete dialog -> Cancel keeps 10 tracks.
      await tester.tap(find.byIcon(Ionicons.ellipsisVertical).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete from Device'));
      await tester.pumpAndSettle();

      expect(find.text('Delete from Device?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('10 local tracks'), findsOneWidget);

      // Re-open Delete dialog and confirm -> removes track and updates count to 9.
      await tester.tap(find.byIcon(Ionicons.ellipsisVertical).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete from Device'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(find.text('9 local tracks'), findsOneWidget);
    });

    testWidgets(
        'empty library state navigates to Downloads tab and Settings omits Phase 1 previews',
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

      await tester.pumpWidget(MelodicaApp(playbackController: emptyController));
      await tester.pumpAndSettle();

      expect(find.text('No Local Tracks'), findsOneWidget);
      expect(find.text('Download from URL'), findsOneWidget);
      expect(find.text('Internal Storage / Music / Melodica'), findsOneWidget);

      await tester.tap(find.byIcon(Ionicons.settingsOutline));
      await tester.pumpAndSettle();

      expect(find.text('PHASE 1 PREVIEW'), findsNothing);
      expect(find.text('Library State Preview'), findsNothing);

      await tester.tap(find.byIcon(Ionicons.arrowBack));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Download from URL'));
      await tester.pumpAndSettle();
      expect(find.text('Downloads'), findsWidgets);
    });

    testWidgets(
        'renders empty hints for Recently Played and Albums when tracks have no plays or named albums',
        (WidgetTester tester) async {
      final MockPlaybackController singlesOnlyController =
          MockPlaybackController(
        tracks: <Track>[
          Track(
            id: 'single_1',
            fileName: 'loose_demo.mp3',
            title: 'Loose Demo',
            artist: 'Solo Artist',
            album: 'Unknown Album',
            duration: const Duration(minutes: 3),
            dateAdded: DateTime(2026, 11, 29),
          ),
        ],
        initialState: const PlaybackQueueState(
          currentTrackId: 'single_1',
          queueTrackIds: <String>['single_1'],
          position: Duration.zero,
          isPlaying: false,
          isShuffleEnabled: false,
          repeatMode: PlaybackRepeatMode.off,
        ),
      );
      addTearDown(singlesOnlyController.dispose);

      await tester.pumpWidget(
        MelodicaApp(playbackController: singlesOnlyController),
      );

      await tester.tap(find.text('Recently Played'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'No recently played tracks yet. Tap any song to start listening.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Albums'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'No named albums found. Loose singles appear under Artists and Songs.',
        ),
        findsOneWidget,
      );
    });

    testWidgets(
        'track overflow menu opens Edit Song Info, validates title, and saves updated metadata',
        (WidgetTester tester) async {
      final MockPlaybackController controller = MockPlaybackController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(MelodicaApp(playbackController: controller));

      await tester.tap(find.text('Songs'));
      await tester.pumpAndSettle();

      // Open overflow sheet for first track (Canopy Drift).
      await tester.tap(find.byIcon(Ionicons.ellipsisVertical).first);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Edit Song Info'));
      await tester.pumpAndSettle();

      expect(find.text('Edit Song Info'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(TextField),
          matching: find.text('Canopy Drift'),
        ),
        findsOneWidget,
      );

      // Clearing the title and tapping Save shows inline validation.
      final Finder textFields = find.byType(TextField);
      await tester.enterText(textFields.at(0), '   ');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Title cannot be empty.'), findsOneWidget);

      // Enter updated metadata and save.
      await tester.enterText(textFields.at(0), 'Canopy Drift (Remastered)');
      await tester.enterText(textFields.at(1), 'Hadi Ensemble');
      await tester.enterText(textFields.at(2), 'Midnight Sessions');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final Track updated = controller.tracks
          .firstWhere((Track item) => item.id == 'trk_07');
      expect(updated.title, 'Canopy Drift (Remastered)');
      expect(updated.artist, 'Hadi Ensemble');
      expect(updated.album, 'Midnight Sessions');
      expect(updated.hasCustomMetadata, isTrue);

      expect(find.text('Canopy Drift (Remastered)'), findsAtLeastNWidgets(1));
      expect(find.text('Updated "Canopy Drift (Remastered)"'), findsOneWidget);
    });
  });
}
