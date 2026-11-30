import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../app/shell/melodica_shell_scope.dart';
import '../../app/theme/melodica_colors.dart';
import '../../app/theme/melodica_spacing.dart';
import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import '../../core/widgets/editorial_header.dart';
import '../../core/widgets/empty_error_state.dart';
import '../library/album_detail_screen.dart';
import '../library/artist_detail_screen.dart';
import '../library/library_models.dart';
import '../library/widgets/library_browse_cards.dart';
import '../library/widgets/track_list_tile.dart';
import '../library/widgets/track_overflow_sheet.dart';
import '../player/mock_playback_controller.dart';
import '../playlists/playlist_detail_screen.dart';
import 'search_catalog.dart';
import 'widgets/search_input_bar.dart';
import 'widgets/search_result_widgets.dart';

/// Phase 1 Search tab screen with custom search bar, instant live filtering,
/// and grouped results across Songs, Artists, Albums, and Playlists.
class SearchTabScreen extends StatefulWidget {
  /// Creates a [SearchTabScreen].
  const SearchTabScreen({
    required this.controller,
    super.key,
  });

  /// Shared playback and library controller powering search results and actions.
  final MockPlaybackController controller;

  @override
  State<SearchTabScreen> createState() => _SearchTabScreenState();
}

/// Manages local search query, input focus state, and detail navigation.
class _SearchTabScreenState extends State<SearchTabScreen> {
  final TextEditingController _queryController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  String _query = '';
  bool _isFocused = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_handleFocusChange);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_handleFocusChange);
    _focusNode.dispose();
    _queryController.dispose();
    super.dispose();
  }

  /// Updates [_isFocused] when the search input gains or loses focus.
  void _handleFocusChange() {
    if (_isFocused != _focusNode.hasFocus) {
      setState(() {
        _isFocused = _focusNode.hasFocus;
      });
    }
  }

  /// Clears the search input and restores the idle prompt state.
  void _clearQuery() {
    _queryController.clear();
    setState(() {
      _query = '';
    });
  }

  /// Pushes [ArtistDetailScreen] onto the Search tab's nested navigator.
  void _openArtist(BuildContext context, ArtistSummary artist) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext routeContext) => ArtistDetailScreen(
          artist: artist,
          controller: widget.controller,
        ),
      ),
    );
  }

  /// Pushes [AlbumDetailScreen] onto the Search tab's nested navigator.
  void _openAlbum(BuildContext context, AlbumSummary album) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext routeContext) => AlbumDetailScreen(
          album: album,
          controller: widget.controller,
        ),
      ),
    );
  }

  /// Pushes [PlaylistDetailScreen] onto the Search tab's nested navigator.
  void _openPlaylist(BuildContext context, Playlist playlist) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext routeContext) => PlaylistDetailScreen(
          playlistId: playlist.id,
          controller: widget.controller,
        ),
      ),
    );
  }

  /// Wraps an empty or idle state view in a scrollable container so it never
  /// overflows when the soft keyboard shrinks the available viewport.
  Widget _buildScrollableState({
    required double bottomInset,
    required Widget child,
  }) {
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: <Widget>[
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: EdgeInsets.only(bottom: bottomInset),
            child: child,
          ),
        ),
      ],
    );
  }

  /// Builds a hairline-separated sliver list for a non-empty result section.
  Widget _buildSectionSliver<T>({
    required MelodicaColors colors,
    required String title,
    required List<T> items,
    required Widget Function(BuildContext context, T item) itemBuilder,
  }) {
    final int childCount = items.isEmpty ? 0 : items.length * 2 - 1;

    return SliverPadding(
      padding: const EdgeInsets.symmetric(
        horizontal: MelodicaSpacing.screenHorizontal,
      ),
      sliver: SliverMainAxisGroup(
        slivers: <Widget>[
          SliverToBoxAdapter(
            child: SearchSectionHeader(
              title: title,
              count: items.length,
            ),
          ),
          SliverList(
            delegate: SliverChildBuilderDelegate(
              (BuildContext context, int index) {
                if (index.isOdd) {
                  return Divider(
                    height: MelodicaSpacing.hairline,
                    color: colors.borderHairline,
                  );
                }

                return itemBuilder(context, items[index ~/ 2]);
              },
              childCount: childCount,
            ),
          ),
        ],
      ),
    );
  }

  /// Builds the idle prompt, zero-results state, or grouped search results.
  Widget _buildResultsBody({
    required BuildContext context,
    required MelodicaColors colors,
    required double bottomInset,
    required String trimmedQuery,
  }) {
    if (trimmedQuery.isEmpty) {
      return _buildScrollableState(
        bottomInset: bottomInset,
        child: const EmptyErrorState(
          icon: Ionicons.searchOutline,
          title: 'Search Your Library',
          message:
              'Find songs, artists, albums, and playlists stored locally.',
        ),
      );
    }

    final SearchResults results = SearchCatalog.search(
      query: _query,
      tracks: widget.controller.tracks,
      playlists: widget.controller.playlists,
    );

    if (results.isEmpty) {
      return _buildScrollableState(
        bottomInset: bottomInset,
        child: EmptyErrorState(
          icon: Ionicons.searchOutline,
          title: 'No Results',
          message:
              'No songs, artists, albums, or playlists match "$trimmedQuery".',
          actionLabel: 'Clear Search',
          onAction: _clearQuery,
        ),
      );
    }

    final String? activeTrackId = widget.controller.currentTrack?.id;

    return CustomScrollView(
      key: const PageStorageKey<String>('search_tab_scroll'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: <Widget>[
        if (results.songs.isNotEmpty)
          _buildSectionSliver<Track>(
            colors: colors,
            title: 'Songs',
            items: results.songs,
            itemBuilder: (BuildContext context, Track track) {
              return TrackListTile(
                track: track,
                isCurrent: track.id == activeTrackId,
                onTap: () => widget.controller.playTrack(
                  track,
                  queue: results.songs,
                ),
                onMorePressed: () => showTrackOverflowSheet(
                  context: context,
                  track: track,
                  controller: widget.controller,
                ),
              );
            },
          ),
        if (results.artists.isNotEmpty)
          _buildSectionSliver<ArtistSummary>(
            colors: colors,
            title: 'Artists',
            items: results.artists,
            itemBuilder: (BuildContext context, ArtistSummary artist) {
              return ArtistRowCard(
                artist: artist,
                onTap: () => _openArtist(context, artist),
              );
            },
          ),
        if (results.albums.isNotEmpty)
          _buildSectionSliver<AlbumSummary>(
            colors: colors,
            title: 'Albums',
            items: results.albums,
            itemBuilder: (BuildContext context, AlbumSummary album) {
              return SearchAlbumTile(
                album: album,
                onTap: () => _openAlbum(context, album),
              );
            },
          ),
        if (results.playlists.isNotEmpty)
          _buildSectionSliver<Playlist>(
            colors: colors,
            title: 'Playlists',
            items: results.playlists,
            itemBuilder: (BuildContext context, Playlist playlist) {
              return SearchPlaylistTile(
                playlist: playlist,
                tracks: widget.controller.tracksForPlaylist(playlist),
                onTap: () => _openPlaylist(context, playlist),
              );
            },
          ),
        SliverPadding(
          padding: EdgeInsets.only(bottom: bottomInset),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final double bottomInset = MelodicaShellScope.bottomInsetOf(context);
    final String trimmedQuery = _query.trim();

    return Column(
      children: <Widget>[
        const EditorialHeader(
          title: 'Search',
          subtitle: 'Instant local library lookup',
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            MelodicaSpacing.screenHorizontal,
            0,
            MelodicaSpacing.screenHorizontal,
            MelodicaSpacing.sm,
          ),
          child: SearchInputBar(
            controller: _queryController,
            focusNode: _focusNode,
            isFocused: _isFocused,
            hasQuery: _query.isNotEmpty,
            onChanged: (String value) {
              setState(() {
                _query = value;
              });
            },
            onClear: _clearQuery,
          ),
        ),
        Expanded(
          child: ListenableBuilder(
            listenable: widget.controller,
            builder: (BuildContext context, Widget? child) {
              return _buildResultsBody(
                context: context,
                colors: colors,
                bottomInset: bottomInset,
                trimmedQuery: trimmedQuery,
              );
            },
          ),
        ),
      ],
    );
  }
}
