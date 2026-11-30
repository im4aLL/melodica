import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ionicons/ionicons.dart';
import 'package:melodica/app/shell/melodica_shell_scope.dart';
import 'package:melodica/app/theme/melodica_theme.dart';
import 'package:melodica/core/fixtures/mock_fixtures.dart';
import 'package:melodica/core/models/playlist.dart';
import 'package:melodica/core/models/track.dart';
import 'package:melodica/features/player/mock_playback_controller.dart';
import 'package:melodica/features/playlists/playlist_detail_screen.dart';
import 'package:melodica/features/playlists/playlists_tab_screen.dart';
import 'package:melodica/features/playlists/widgets/add_to_playlist_sheet.dart';
import 'package:melodica/features/search/search_tab_screen.dart';

Widget _wrapScreen(Widget child, {Brightness brightness = Brightness.dark}) {
  return MaterialApp(
    theme: brightness == Brightness.dark
        ? MelodicaTheme.dark()
        : MelodicaTheme.light(),
    home: MelodicaShellScope(
      bottomInset: 140,
      child: Scaffold(body: child),
    ),
  );
}

void main() {
  group('PlaylistStore & MockPlaybackController playlist management', () {
    test('smartLists derive Favorites, Recently Added, and Recently Played', () async {
      final MockPlaybackController controller = MockPlaybackController();
      final List<Playlist> smartLists = controller.catalog.smartLists;

      expect(smartLists.length, 3);
      expect(
        smartLists.map((Playlist p) => p.kind).toList(),
        <PlaylistKind>[
          PlaylistKind.favorites,
          PlaylistKind.recentlyAdded,
          PlaylistKind.recentlyPlayed,
        ],
      );

      final Playlist favorites = smartLists[0];
      expect(favorites.trackIds, <String>[
        'trk_07',
        'trk_03',
        'trk_01',
        'trk_05',
        'trk_09',
      ]);

      // Toggling favorite updates Favorites smart list live.
      await controller.catalog.toggleFavorite('trk_02');
      expect(
        controller.catalog.smartLists[0].trackIds.contains('trk_02'),
        isTrue,
      );

      final Playlist recentlyAdded = smartLists[1];
      expect(recentlyAdded.trackIds.first, 'trk_10');

      final Playlist recentlyPlayed = smartLists[2];
      expect(recentlyPlayed.trackIds.first, 'trk_01');
    });

    test('CRUD, reorder, remove track, and multi-select membership updates', () async {
      final MockPlaybackController controller = MockPlaybackController();
      final int initialCount = controller.catalog.userPlaylists.length;

      final Playlist created = (await controller.catalog.createPlaylist(
        'Road Trip',
      ))!;
      expect(controller.catalog.userPlaylists.length, initialCount + 1);
      expect(created.name, 'Road Trip');

      await controller.catalog.renamePlaylist(created.id, 'Coastal Drive');
      expect(
        controller.catalog.findPlaylistById(created.id)?.name,
        'Coastal Drive',
      );

      await controller.catalog.setTrackPlaylists('trk_01', <String>{created.id});
      await controller.catalog.setTrackPlaylists('trk_02', <String>{created.id});
      await controller.catalog.setTrackPlaylists('trk_03', <String>{created.id});
      expect(
        controller.catalog.findPlaylistById(created.id)?.trackIds,
        <String>['trk_01', 'trk_02', 'trk_03'],
      );

      // Move index 0 to index 2.
      await controller.catalog.reorderPlaylistTracks(created.id, 0, 2);
      expect(
        controller.catalog.findPlaylistById(created.id)?.trackIds,
        <String>['trk_02', 'trk_03', 'trk_01'],
      );

      // Removing from playlist keeps track in library.
      await controller.catalog.removeTrackFromPlaylist(created.id, 'trk_03');
      expect(
        controller.catalog.findPlaylistById(created.id)?.trackIds,
        <String>['trk_02', 'trk_01'],
      );
      expect(
        controller.tracks.any((Track item) => item.id == 'trk_03'),
        isTrue,
      );

      // Deleting track from library cleans up user playlists.
      await controller.removeTrack('trk_02');
      expect(
        controller.catalog.findPlaylistById(created.id)?.trackIds,
        <String>['trk_01'],
      );

      // Smart lists cannot be deleted or reordered.
      await controller.catalog.deletePlaylist('pl_favorites');
      expect(controller.catalog.findPlaylistById('pl_favorites'), isNotNull);

      await controller.catalog.deletePlaylist(created.id);
      expect(controller.catalog.findPlaylistById(created.id), isNull);
    });
  });

  group('PlaylistsTabScreen UI', () {
    testWidgets(
      'displays pinned smart lists above user playlists, no FAB, and creates playlist via header action',
      (WidgetTester tester) async {
        final MockPlaybackController controller = MockPlaybackController();

        await tester.pumpWidget(
          _wrapScreen(PlaylistsTabScreen(controller: controller)),
        );
        await tester.pumpAndSettle();

        expect(find.byType(FloatingActionButton), findsNothing);
        expect(find.text('SMART LISTS'), findsOneWidget);
        expect(find.text('Favorites'), findsOneWidget);
        expect(find.text('Recently Added'), findsOneWidget);
        expect(find.text('Recently Played'), findsOneWidget);
        expect(find.text('YOUR PLAYLISTS'), findsOneWidget);
        expect(find.text('Late Night Drive'), findsOneWidget);
        expect(find.text('Focus & Ambient'), findsOneWidget);

        // Open Create Playlist dialog from header action.
        await tester.tap(
          find.byKey(const ValueKey<String>('new_playlist_header_button')),
        );
        await tester.pumpAndSettle();

        expect(find.text('New Playlist'), findsNWidgets(2));
        // Empty submission shows validation error.
        await tester.tap(find.text('Create'));
        await tester.pumpAndSettle();
        expect(find.text('Please enter a playlist name'), findsOneWidget);

        await tester.enterText(find.byType(TextField), 'Sunday Vinyl');
        await tester.tap(find.text('Create'));
        await tester.pumpAndSettle();

        expect(find.text('Sunday Vinyl'), findsOneWidget);
      },
    );

    testWidgets(
      'renders empty state when user has zero playlists and supports rename/delete with audio-safe notice',
      (WidgetTester tester) async {
        final MockPlaybackController controller = MockPlaybackController(
          playlists: const <Playlist>[],
        );

        await tester.pumpWidget(
          _wrapScreen(PlaylistsTabScreen(controller: controller)),
        );
        await tester.pumpAndSettle();

        expect(find.text('Favorites'), findsOneWidget);
        expect(find.text('No Playlists Yet'), findsOneWidget);

        // Create from empty-state CTA.
        final Finder emptyCta =
            find.widgetWithText(Container, 'New Playlist').last;
        await tester.ensureVisible(emptyCta);
        await tester.pumpAndSettle();
        await tester.tap(emptyCta);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'Ambient Sketches');
        await tester.tap(find.text('Create'));
        await tester.pumpAndSettle();

        expect(find.text('Ambient Sketches'), findsOneWidget);
        expect(find.text('No Playlists Yet'), findsNothing);

        // Rename via playlist row overflow.
        await tester.tap(find.byIcon(Ionicons.ellipsisVertical).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Rename Playlist'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), 'Morning Mist');
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(find.text('Morning Mist'), findsOneWidget);

        // Delete via playlist row overflow and verify audio-safe explanation.
        await tester.tap(find.byIcon(Ionicons.ellipsisVertical).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete Playlist'));
        await tester.pumpAndSettle();

        expect(find.text('Delete Playlist?'), findsOneWidget);
        expect(
          find.textContaining('Audio files on your device are not deleted'),
          findsOneWidget,
        );
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();

        expect(find.text('Morning Mist'), findsNothing);
        expect(find.text('No Playlists Yet'), findsOneWidget);
      },
    );
  });

  group('PlaylistDetailScreen UI', () {
    testWidgets(
      'user playlist supports Play/Shuffle, drag handles, track removal, and empty state',
      (WidgetTester tester) async {
        final MockPlaybackController controller = MockPlaybackController();

        await tester.pumpWidget(
          _wrapScreen(
            PlaylistDetailScreen(
              playlistId: 'pl_late_night',
              controller: controller,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Late Night Drive'), findsNWidgets(2));
        expect(find.text('4 tracks'), findsOneWidget);
        expect(find.text('Play'), findsOneWidget);
        expect(find.text('Shuffle'), findsOneWidget);
        expect(find.byIcon(Ionicons.reorderTwoOutline), findsNWidgets(4));

        // Tap Play starts playlist playback.
        await tester.tap(find.text('Play'));
        await tester.pumpAndSettle();
        expect(controller.currentTrack?.id, 'trk_01');
        expect(controller.state.isPlaying, isTrue);

        // Remove all 4 tracks one by one and verify empty state appears.
        for (int i = 0; i < 4; i++) {
          await tester.tap(find.byIcon(Ionicons.closeCircleOutline).first);
          await tester.pumpAndSettle();
        }

        expect(find.text('0 tracks'), findsOneWidget);
        expect(find.text('Empty Playlist'), findsOneWidget);
      },
    );

    testWidgets(
      'smart list disables drag-to-reorder and remove actions and shows empty state when no favorites',
      (WidgetTester tester) async {
        final List<Track> nonFavoriteTracks = MockFixtures.tracks
            .map((Track item) => item.copyWith(isFavorite: false))
            .toList(growable: false);
        final MockPlaybackController controller = MockPlaybackController(
          tracks: nonFavoriteTracks,
        );

        await tester.pumpWidget(
          _wrapScreen(
            PlaylistDetailScreen(
              playlistId: 'pl_favorites',
              controller: controller,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byIcon(Ionicons.reorderTwoOutline), findsNothing);
        expect(find.byIcon(Ionicons.closeCircleOutline), findsNothing);
        expect(find.text('No Favorite Tracks'), findsOneWidget);
      },
    );
  });

  group('Add to Playlist bottom sheet', () {
    testWidgets(
      'supports multi-select and inline Create New Playlist from Search track menu',
      (WidgetTester tester) async {
        final MockPlaybackController controller = MockPlaybackController();

        await tester.pumpWidget(
          _wrapScreen(SearchTabScreen(controller: controller)),
        );
        await tester.pumpAndSettle();

        // Search for "Frost on Rail" (trk_03, not in Late Night Drive or Focus & Ambient).
        await tester.enterText(find.byType(TextField), 'Frost on Rail');
        await tester.pumpAndSettle();

        expect(find.text('Frost on Rail (feat. Soren Vale)'), findsOneWidget);

        // Open track overflow menu from Search result.
        await tester.tap(find.byIcon(Ionicons.ellipsisVertical).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add to Playlist'));
        await tester.pumpAndSettle();

        // Multi-select an existing playlist.
        await tester.tap(find.text('Late Night Drive'));
        await tester.pumpAndSettle();

        // Create a new playlist inline (automatically selected).
        await tester.tap(find.text('Create New Playlist'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).last, 'Study Beats');
        await tester.tap(find.text('Add'));
        await tester.pumpAndSettle();

        expect(find.text('Study Beats'), findsOneWidget);

        // Save selection.
        await tester.tap(
          find.byKey(const ValueKey<String>('add_to_playlist_save_button')),
        );
        await tester.pumpAndSettle();

        expect(
          controller.catalog
              .findPlaylistById('pl_late_night')
              ?.trackIds
              .contains('trk_03'),
          isTrue,
        );
        final Playlist studyBeats = controller.catalog.userPlaylists.firstWhere(
          (Playlist item) => item.name == 'Study Beats',
        );
        expect(studyBeats.trackIds.contains('trk_03'), isTrue);
      },
    );

    testWidgets(
      'showAddToPlaylistSheet handles zero user playlists gracefully',
      (WidgetTester tester) async {
        final MockPlaybackController controller = MockPlaybackController(
          playlists: const <Playlist>[],
        );
        final Track track = controller.tracks.first;

        await tester.pumpWidget(
          _wrapScreen(
            Builder(
              builder: (BuildContext context) {
                return Center(
                  child: ElevatedButton(
                    onPressed: () {
                      showAddToPlaylistSheet(
                        context: context,
                        track: track,
                        controller: controller,
                      );
                    },
                    child: const Text('Open Picker'),
                  ),
                );
              },
            ),
          ),
        );

        await tester.tap(find.text('Open Picker'));
        await tester.pumpAndSettle();

        expect(
          find.text(
            'No custom playlists yet. Create one above to add this track.',
          ),
          findsOneWidget,
        );
        expect(find.text('Create New Playlist'), findsOneWidget);
      },
    );
  });
}
