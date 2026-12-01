import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ionicons/ionicons.dart';
import 'package:melodica/app/melodica_app.dart';
import 'package:melodica/app/shell/melodica_bottom_nav_bar.dart';
import 'package:melodica/core/models/download_item.dart';
import 'package:melodica/features/downloads/downloads_controller.dart';
import 'package:melodica/features/downloads/widgets/download_url_input.dart';
import 'package:melodica/features/library/album_detail_screen.dart';
import 'package:melodica/features/library/artist_detail_screen.dart';
import 'package:melodica/features/player/mock_playback_controller.dart';
import 'package:melodica/features/player/widgets/mini_player.dart';
import 'package:melodica/features/player/widgets/now_playing_sheet.dart';
import 'package:melodica/features/player/widgets/up_next_queue_sheet.dart';
import 'package:melodica/features/playlists/playlist_detail_screen.dart';
import 'package:melodica/features/search/widgets/search_result_widgets.dart';

void main() {
  testWidgets(
    'end-to-end cross-tab user journey: Library -> Playback -> Up Next -> '
    'Search -> Playlists -> Downloads Review & Save',
    (WidgetTester tester) async {
      final MockPlaybackController playbackController =
          MockPlaybackController();
      final DownloadsController downloadsController = DownloadsController(
        initialItems: const <DownloadItem>[],
        simulationTickDuration: const Duration(milliseconds: 20),
      );
      addTearDown(playbackController.dispose);
      addTearDown(downloadsController.dispose);

      await tester.pumpWidget(
        MelodicaApp(
          playbackController: playbackController,
          downloadsController: downloadsController,
        ),
      );
      await tester.pumpAndSettle();

      final Finder navBar = find.byType(MelodicaBottomNavBar);

      // 1. Library -> Artist Detail -> Album Detail -> Play track.
      expect(find.text('Klara Lindqvist'), findsWidgets);
      await tester.tap(find.text('1 album - 4 songs'));
      await tester.pumpAndSettle();
      expect(find.byType(ArtistDetailScreen), findsOneWidget);

      await tester.tap(find.text('Northern Echoes'));
      await tester.pumpAndSettle();
      expect(find.byType(AlbumDetailScreen), findsOneWidget);

      await tester.tap(find.text('Sodium Lights'));
      await tester.pumpAndSettle();
      expect(playbackController.currentTrack?.title, 'Sodium Lights');
      expect(
        find.descendant(
          of: find.byType(MiniPlayer),
          matching: find.text('Sodium Lights'),
        ),
        findsOneWidget,
      );

      // 2. MiniPlayer -> Now Playing sheet -> Up Next queue sheet -> Remove upcoming.
      await tester.tap(
        find.descendant(
          of: find.byType(MiniPlayer),
          matching: find.text('Sodium Lights'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(NowPlayingSheet), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('now_playing_up_next_button')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(UpNextQueueSheet), findsOneWidget);

      final String firstUpNextId = playbackController.upNextTracks.first.id;
      await tester.tap(
        find.byKey(ValueKey<String>('up_next_remove_$firstUpNextId')),
      );
      await tester.pumpAndSettle();
      expect(
        playbackController.state.queueTrackIds,
        isNot(contains(firstUpNextId)),
      );

      // Dismiss Up Next and Now Playing sheets.
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(find.byType(UpNextQueueSheet), findsNothing);

      await tester.tap(find.byIcon(Ionicons.chevronDown));
      await tester.pumpAndSettle();
      expect(find.byType(NowPlayingSheet), findsNothing);

      // 3. Search tab -> instant grouped filter -> Play Next & Add to new Playlist -> zero results.
      await tester.tap(
        find.descendant(of: navBar, matching: find.text('Search')),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Terracotta');
      await tester.pumpAndSettle();
      expect(find.byType(SearchSectionHeader), findsWidgets);

      await tester.tap(find.byIcon(Ionicons.ellipsisVertical).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Play Next'));
      await tester.pumpAndSettle();
      expect(
        playbackController
            .state
            .queueTrackIds[playbackController.currentQueueIndex + 1],
        'trk_05',
      );

      // Add Terracotta Sky to a brand-new playlist created inline.
      await tester.tap(find.byIcon(Ionicons.ellipsisVertical).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to Playlist'));
      await tester.pumpAndSettle();
      expect(find.text('Create New Playlist'), findsOneWidget);

      await tester.tap(find.text('Create New Playlist'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Evening Journey');
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      expect(find.text('Evening Journey'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('add_to_playlist_save_button')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('add_to_playlist_save_button')),
        findsNothing,
      );

      // Verify zero-results state and clear back to idle.
      await tester.enterText(find.byType(TextField), 'no_matching_track_xyz');
      await tester.pumpAndSettle();
      expect(find.text('No Results'), findsOneWidget);

      await tester.tap(find.text('Clear Search'));
      await tester.pumpAndSettle();
      expect(find.text('Search Your Library'), findsOneWidget);

      // Allow any confirmation SnackBar to dismiss before tapping the bottom nav.
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();

      // 4. Playlists tab -> open newly created playlist and verify saved track.
      await tester.tap(
        find.descendant(of: navBar, matching: find.text('Playlists')),
      );
      await tester.pumpAndSettle();

      final Finder playlistList = find.byKey(
        const PageStorageKey<String>('playlists_tab_scroll'),
      );
      await tester.drag(playlistList, const Offset(0, -240));
      await tester.pumpAndSettle();
      expect(find.text('Evening Journey'), findsOneWidget);

      await tester.tap(find.text('Evening Journey'));
      await tester.pumpAndSettle();
      expect(find.byType(PlaylistDetailScreen), findsOneWidget);
      expect(find.text('Terracotta Sky'), findsOneWidget);

      // 5. Downloads tab -> URL validation -> Download -> Review & Save validation + Save.
      await tester.tap(
        find.descendant(of: navBar, matching: find.text('Downloads')),
      );
      await tester.pumpAndSettle();

      final Finder urlField = find.descendant(
        of: find.byType(DownloadUrlInput),
        matching: find.byType(TextField),
      );
      await tester.enterText(urlField, 'https://example.com/index.html');
      await tester.tap(find.text('Download'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Only direct audio file URLs'),
        findsOneWidget,
      );

      await tester.enterText(
        urlField,
        'https://cdn.example.org/audio/twilight_drive.flac',
      );
      await tester.tap(find.text('Download'));
      await tester.pump();
      expect(find.text('Downloading'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 25));
      await tester.pump(const Duration(milliseconds: 25));
      await tester.pump(const Duration(milliseconds: 25));
      await tester.pumpAndSettle();
      expect(find.text('Ready to Save'), findsOneWidget);

      await tester.tap(find.text('Review & Save'));
      await tester.pumpAndSettle();

      final Finder sheetFields = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(TextField),
      );
      await tester.enterText(sheetFields.at(3), '   ');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Filename cannot be empty.'), findsOneWidget);

      await tester.enterText(sheetFields.at(0), 'Twilight Drive');
      await tester.enterText(sheetFields.at(1), 'Aria Solis');
      await tester.enterText(sheetFields.at(2), 'Night Tapes');
      await tester.enterText(sheetFields.at(3), 'twilight_drive');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.text('Saved'), findsOneWidget);
      expect(find.text('Twilight Drive'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
