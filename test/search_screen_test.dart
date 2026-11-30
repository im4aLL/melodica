import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ionicons/ionicons.dart';
import 'package:melodica/app/shell/melodica_shell_scope.dart';
import 'package:melodica/app/theme/melodica_theme.dart';
import 'package:melodica/core/fixtures/mock_fixtures.dart';
import 'package:melodica/core/models/playlist.dart';
import 'package:melodica/features/library/album_detail_screen.dart';
import 'package:melodica/features/library/artist_detail_screen.dart';
import 'package:melodica/features/library/widgets/library_browse_cards.dart';
import 'package:melodica/features/library/widgets/track_list_tile.dart';
import 'package:melodica/features/player/mock_playback_controller.dart';
import 'package:melodica/features/playlists/playlist_detail_screen.dart';
import 'package:melodica/features/search/search_catalog.dart';
import 'package:melodica/features/search/search_tab_screen.dart';
import 'package:melodica/features/search/widgets/search_input_bar.dart';
import 'package:melodica/features/search/widgets/search_result_widgets.dart';

/// Wraps [child] in Melodica dark theme, [Scaffold], and [MelodicaShellScope].
Widget _wrapScreen(Widget child) {
  return MaterialApp(
    theme: MelodicaTheme.dark(),
    home: MelodicaShellScope(
      bottomInset: 140,
      child: Scaffold(body: child),
    ),
  );
}

void main() {
  group('SearchCatalog unit tests', () {
    test('returns empty results for blank or whitespace-only queries', () {
      final MockPlaybackController controller = MockPlaybackController();

      expect(
        SearchCatalog.search(
          query: '',
          tracks: controller.tracks,
          playlists: controller.catalog.playlists,
        ).isEmpty,
        isTrue,
      );
      expect(
        SearchCatalog.search(
          query: '   ',
          tracks: controller.tracks,
          playlists: controller.catalog.playlists,
        ).isEmpty,
        isTrue,
      );
    });

    test('performs case-insensitive substring matching across all categories', () {
      final MockPlaybackController controller = MockPlaybackController();

      final SearchResults results = SearchCatalog.search(
        query: 'nOrThErN',
        tracks: controller.tracks,
        playlists: controller.catalog.playlists,
      );

      expect(results.songs, isNotEmpty);
      expect(
        results.songs.every((track) => track.album == 'Northern Echoes'),
        isTrue,
      );
      expect(results.albums.map((album) => album.title), <String>['Northern Echoes']);
      expect(results.artists, isEmpty);
      expect(results.playlists, isEmpty);
    });

    test('matches playlists across both smart lists and user playlists', () {
      final MockPlaybackController controller = MockPlaybackController();

      final SearchResults recentResults = SearchCatalog.search(
        query: 'recent',
        tracks: controller.tracks,
        playlists: controller.catalog.playlists,
      );
      expect(
        recentResults.playlists.map((Playlist p) => p.name),
        containsAll(<String>['Recently Added', 'Recently Played']),
      );

      final SearchResults userResults = SearchCatalog.search(
        query: 'late night',
        tracks: controller.tracks,
        playlists: controller.catalog.playlists,
      );
      expect(
        userResults.playlists.map((Playlist p) => p.name),
        <String>['Late Night Drive'],
      );
    });

    test(
      'matches track by artist when albumArtist differs without matching artists',
      () {
        final MockPlaybackController controller = MockPlaybackController();

        final SearchResults results = SearchCatalog.search(
          query: 'Soren Vale',
          tracks: controller.tracks,
          playlists: controller.catalog.playlists,
        );

        expect(results.songs.map((track) => track.id), <String>['trk_03']);
        expect(results.artists, isEmpty);
      },
    );

    test('matches album by album.artist', () {
      final MockPlaybackController controller = MockPlaybackController();

      final SearchResults results = SearchCatalog.search(
        query: 'Mateo',
        tracks: controller.tracks,
        playlists: controller.catalog.playlists,
      );

      expect(
        results.albums.map((album) => album.title),
        contains('Desert Telemetry'),
      );
    });

    test('excludes loose singles (Unknown Album) from albums while keeping them in songs', () {
      final MockPlaybackController controller = MockPlaybackController();

      final SearchResults results = SearchCatalog.search(
        query: 'Unknown Album',
        tracks: controller.tracks,
        playlists: controller.catalog.playlists,
      );

      expect(results.songs, isNotEmpty);
      expect(
        results.songs.any((track) => track.title == 'Midnight Ferry'),
        isTrue,
      );
      expect(results.albums, isEmpty);
    });
  });

  group('SearchTabScreen UI', () {
    testWidgets('shows idle prompt state initially and hides clear button', (
      WidgetTester tester,
    ) async {
      final MockPlaybackController controller = MockPlaybackController();

      await tester.pumpWidget(
        _wrapScreen(SearchTabScreen(controller: controller)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Search Your Library'), findsOneWidget);
      expect(find.byType(SearchSectionHeader), findsNothing);
      expect(find.bySemanticsLabel('Clear search'), findsNothing);
    });

    testWidgets('focuses input, shows clear button, and restores idle on clear', (
      WidgetTester tester,
    ) async {
      final MockPlaybackController controller = MockPlaybackController();

      await tester.pumpWidget(
        _wrapScreen(SearchTabScreen(controller: controller)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();

      final SearchInputBar focusedBar =
          tester.widget<SearchInputBar>(find.byType(SearchInputBar));
      expect(focusedBar.isFocused, isTrue);

      await tester.enterText(find.byType(TextField), 'klara');
      await tester.pumpAndSettle();

      expect(find.bySemanticsLabel('Clear search'), findsOneWidget);
      expect(find.text('Search Your Library'), findsNothing);

      await tester.tap(find.bySemanticsLabel('Clear search'));
      await tester.pumpAndSettle();

      expect(find.text('Search Your Library'), findsOneWidget);
      expect(find.bySemanticsLabel('Clear search'), findsNothing);
    });

    testWidgets(
      'displays grouped sections and hides sections with zero matches',
      (WidgetTester tester) async {
        final MockPlaybackController controller = MockPlaybackController();

        await tester.pumpWidget(
          _wrapScreen(SearchTabScreen(controller: controller)),
        );
        await tester.pumpAndSettle();

        // "klara" matches Songs and Artists, but not Albums or Playlists.
        await tester.enterText(find.byType(TextField), 'klara');
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byType(SearchSectionHeader),
            matching: find.text('Songs'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(SearchSectionHeader),
            matching: find.text('Artists'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(SearchSectionHeader),
            matching: find.text('Albums'),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byType(SearchSectionHeader),
            matching: find.text('Playlists'),
          ),
          findsNothing,
        );

        // "n" matches across all four categories. Scroll to inspect each section.
        await tester.enterText(find.byType(TextField), 'n');
        await tester.pumpAndSettle();

        final Finder scrollable = find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        );
        final Finder songsHeader = find.descendant(
          of: find.byType(SearchSectionHeader),
          matching: find.text('Songs'),
        );
        final Finder artistsHeader = find.descendant(
          of: find.byType(SearchSectionHeader),
          matching: find.text('Artists'),
        );
        final Finder albumsHeader = find.descendant(
          of: find.byType(SearchSectionHeader),
          matching: find.text('Albums'),
        );
        final Finder playlistsHeader = find.descendant(
          of: find.byType(SearchSectionHeader),
          matching: find.text('Playlists'),
        );

        expect(songsHeader, findsOneWidget);

        await tester.scrollUntilVisible(
          artistsHeader,
          200,
          scrollable: scrollable,
        );
        expect(artistsHeader, findsOneWidget);

        await tester.scrollUntilVisible(
          albumsHeader,
          200,
          scrollable: scrollable,
        );
        expect(albumsHeader, findsOneWidget);

        await tester.scrollUntilVisible(
          playlistsHeader,
          200,
          scrollable: scrollable,
        );
        expect(playlistsHeader, findsOneWidget);
      },
    );

    testWidgets('shows zero-results state and clears back to idle', (
      WidgetTester tester,
    ) async {
      final MockPlaybackController controller = MockPlaybackController();

      await tester.pumpWidget(
        _wrapScreen(SearchTabScreen(controller: controller)),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'zzzz_nonexistent');
      await tester.pumpAndSettle();

      expect(find.text('No Results'), findsOneWidget);
      expect(find.text('Clear Search'), findsOneWidget);

      await tester.tap(find.text('Clear Search'));
      await tester.pumpAndSettle();

      expect(find.text('Search Your Library'), findsOneWidget);
      expect(find.text('No Results'), findsNothing);
    });

    testWidgets(
      'keeps idle prompt visible on whitespace-only input while showing clear button',
      (WidgetTester tester) async {
        final MockPlaybackController controller = MockPlaybackController();

        await tester.pumpWidget(
          _wrapScreen(SearchTabScreen(controller: controller)),
        );
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), '   ');
        await tester.pumpAndSettle();

        expect(find.text('Search Your Library'), findsOneWidget);
        expect(find.bySemanticsLabel('Clear search'), findsOneWidget);

        await tester.tap(find.bySemanticsLabel('Clear search'));
        await tester.pumpAndSettle();

        final TextField field =
            tester.widget<TextField>(find.byType(TextField));
        expect(field.controller?.text, isEmpty);
        expect(find.bySemanticsLabel('Clear search'), findsNothing);
      },
    );

    testWidgets(
      'renders idle and zero-results states without overflow in compact viewport',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 460);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final MockPlaybackController controller = MockPlaybackController();

        await tester.pumpWidget(
          _wrapScreen(SearchTabScreen(controller: controller)),
        );
        await tester.pumpAndSettle();

        expect(find.text('Search Your Library'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.enterText(find.byType(TextField), 'zzzz_nonexistent');
        await tester.pumpAndSettle();

        expect(find.text('No Results'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'tapping Song updates playback and overflow menu triggers Play Next, Add to Queue, and Favorite',
      (WidgetTester tester) async {
        final MockPlaybackController controller = MockPlaybackController();

        await tester.pumpWidget(
          _wrapScreen(SearchTabScreen(controller: controller)),
        );
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), 'Terracotta');
        await tester.pumpAndSettle();

        // Tap song row to play.
        await tester.tap(find.byType(TrackListTile).first);
        await tester.pumpAndSettle();
        expect(controller.currentTrack?.title, 'Terracotta Sky');

        // Open overflow menu for Sodium Lights.
        await tester.enterText(find.byType(TextField), 'Sodium Lights');
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Ionicons.ellipsisVertical).first);
        await tester.pumpAndSettle();

        expect(find.text('Play Next'), findsOneWidget);
        expect(find.text('Add to Queue'), findsOneWidget);
        expect(find.text('Add to Playlist'), findsOneWidget);
        expect(find.text('Favorite'), findsOneWidget);

        // Toggle Favorite.
        await tester.tap(find.text('Favorite'));
        await tester.pumpAndSettle();
        expect(
          controller.tracks
              .firstWhere((track) => track.id == 'trk_02')
              .isFavorite,
          isTrue,
        );

        // Re-open overflow and tap Play Next.
        final int currentIndexBefore = controller.currentQueueIndex;
        await tester.tap(find.byIcon(Ionicons.ellipsisVertical).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Play Next'));
        await tester.pumpAndSettle();
        expect(
          controller.state.queueTrackIds[currentIndexBefore + 1],
          'trk_02',
        );

        // Re-open overflow and tap Add to Queue.
        await tester.tap(find.byIcon(Ionicons.ellipsisVertical).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add to Queue'));
        await tester.pumpAndSettle();
        expect(controller.state.queueTrackIds.last, 'trk_02');
      },
    );

    testWidgets('tapping Artist navigates to ArtistDetailScreen', (
      WidgetTester tester,
    ) async {
      final MockPlaybackController controller = MockPlaybackController();

      await tester.pumpWidget(
        _wrapScreen(SearchTabScreen(controller: controller)),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Mateo Alvarez');
      await tester.pumpAndSettle();

      final Finder artistCard = find.byType(ArtistRowCard).first;
      await tester.scrollUntilVisible(
        artistCard,
        200,
        scrollable: find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(artistCard);
      await tester.pumpAndSettle();

      expect(find.byType(ArtistDetailScreen), findsOneWidget);
      expect(find.text(MockFixtures.tracks[4].album), findsOneWidget);
    });

    testWidgets('tapping Album navigates to AlbumDetailScreen', (
      WidgetTester tester,
    ) async {
      final MockPlaybackController controller = MockPlaybackController();

      await tester.pumpWidget(
        _wrapScreen(SearchTabScreen(controller: controller)),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Desert Telemetry');
      await tester.pumpAndSettle();

      final Finder albumTile = find.byType(SearchAlbumTile).first;
      await tester.scrollUntilVisible(
        albumTile,
        200,
        scrollable: find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(albumTile);
      await tester.pumpAndSettle();

      expect(find.byType(AlbumDetailScreen), findsOneWidget);
    });

    testWidgets('tapping Playlist navigates to PlaylistDetailScreen', (
      WidgetTester tester,
    ) async {
      final MockPlaybackController controller = MockPlaybackController();

      await tester.pumpWidget(
        _wrapScreen(SearchTabScreen(controller: controller)),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Late Night Drive');
      await tester.pumpAndSettle();

      await tester.tap(find.byType(SearchPlaylistTile).first);
      await tester.pumpAndSettle();

      expect(find.byType(PlaylistDetailScreen), findsOneWidget);
    });
  });
}
