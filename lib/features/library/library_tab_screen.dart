import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../app/shell/melodica_shell_scope.dart';
import '../../app/theme/melodica_colors.dart';
import '../../app/theme/melodica_radii.dart';
import '../../app/theme/melodica_spacing.dart';
import '../../app/theme/melodica_typography.dart';
import '../../core/models/track.dart';
import '../../core/platform/media_storage/media_storage_models.dart';
import '../../core/widgets/editorial_header.dart';
import '../../core/widgets/pressable_scale.dart';
import '../../core/widgets/translucent_surface.dart';
import '../player/mock_playback_controller.dart';
import '../settings/settings_screen.dart';
import 'album_detail_screen.dart';
import 'artist_detail_screen.dart';
import 'library_controller.dart';
import 'library_models.dart';
import 'library_sync_service.dart';
import 'widgets/library_browse_cards.dart';
import 'widgets/library_feedback.dart';
import 'widgets/library_segment_switcher.dart';
import 'widgets/library_state_views.dart';
import 'widgets/quick_access_strip.dart';
import 'widgets/track_list_tile.dart';
import 'widgets/track_overflow_sheet.dart';

/// Main Library tab screen with Artists, Albums, and Songs browsing,
/// quick-access strip, live song sorting, and Phase 1 state previews.
class LibraryTabScreen extends StatefulWidget {
  /// Creates a [LibraryTabScreen].
  const LibraryTabScreen({
    required this.controller,
    this.libraryController,
    this.onNavigateToDownloads,
    super.key,
  });

  /// Playback controller driving track playback, favorites, and mock library.
  final MockPlaybackController controller;

  /// Optional library controller managing permissions and MediaStore sync.
  final LibraryController? libraryController;

  /// Optional callback to switch to the Downloads tab from empty-state CTA.
  final VoidCallback? onNavigateToDownloads;

  @override
  State<LibraryTabScreen> createState() => _LibraryTabScreenState();
}

/// Manages segment selection, quick-access filter, sort order, and Phase 1
/// preview state for [LibraryTabScreen].
class _LibraryTabScreenState extends State<LibraryTabScreen> {
  LibrarySegment _activeSegment = LibrarySegment.artists;
  QuickAccessFilter _quickAccessFilter = QuickAccessFilter.recentlyAdded;
  SongSortOrder _sortOrder = SongSortOrder.titleAsc;
  LibraryViewState _viewState = LibraryViewState.populated;

  /// Triggers a real MediaStore rescan when [libraryController] is wired, or
  /// displays mock rescan feedback in Phase 1 standalone mode.
  Future<void> _handleRescan(
    int trackCount,
    LibraryController? libraryController,
  ) async {
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);

    if (libraryController == null) {
      final String trackWord = trackCount == 1 ? 'track' : 'tracks';
      showFloatingLibrarySnackBar(
        messenger,
        'Scanned Music/Melodica/ - $trackCount local $trackWord',
      );
      return;
    }

    final LibrarySyncResult? result = await libraryController.rescanLibrary();

    if (!mounted) {
      return;
    }

    if (result == null) {
      if (libraryController.permissionStatus != MediaPermissionStatus.granted) {
        showFloatingLibrarySnackBar(
          messenger,
          'Audio permission is required to scan Music/Melodica/',
        );
      } else if (libraryController.lastError != null) {
        showFloatingLibrarySnackBar(
          messenger,
          'Could not scan Music/Melodica/',
        );
      }
      return;
    }

    final String trackWord = result.totalCount == 1 ? 'track' : 'tracks';
    showFloatingLibrarySnackBar(
      messenger,
      'Scanned Music/Melodica/ - ${result.totalCount} local $trackWord',
    );
  }

  /// Resolves the active [LibraryViewState] from preview overrides,
  /// [libraryController] permission state, and current track count.
  LibraryViewState _resolveEffectiveState({
    required List<Track> tracks,
    required LibraryController? libraryController,
  }) {
    if (_viewState != LibraryViewState.populated) {
      return _viewState;
    }

    if (libraryController != null) {
      if (!libraryController.hasInitialized) {
        return tracks.isEmpty
            ? LibraryViewState.emptyFolder
            : LibraryViewState.populated;
      }

      switch (libraryController.permissionStatus) {
        case MediaPermissionStatus.denied:
          return LibraryViewState.permissionNeeded;
        case MediaPermissionStatus.permanentlyDenied:
          return LibraryViewState.permissionPermanentlyDenied;
        case MediaPermissionStatus.granted:
          break;
      }
    }

    return tracks.isEmpty
        ? LibraryViewState.emptyFolder
        : LibraryViewState.populated;
  }

  /// Pushes [ArtistDetailScreen] inside the Library tab's nested navigator.
  void _openArtistDetail(ArtistSummary artist) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext routeContext) => ArtistDetailScreen(
          artist: artist,
          controller: widget.controller,
        ),
      ),
    );
  }

  /// Pushes [AlbumDetailScreen] inside the Library tab's nested navigator.
  void _openAlbumDetail(AlbumSummary album) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext routeContext) => AlbumDetailScreen(
          album: album,
          controller: widget.controller,
        ),
      ),
    );
  }

  /// Pushes [SettingsScreen] inside the Library tab's nested navigator.
  void _openSettingsScreen() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext routeContext) => SettingsScreen(
          controller: widget.controller,
          currentLibraryViewState: _viewState,
          onSelectLibraryViewState: (LibraryViewState next) {
            setState(() {
              _viewState = next;
            });
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final double bottomInset = MelodicaShellScope.bottomInsetOf(context);
    final LibraryController? libraryController = widget.libraryController ??
        MelodicaShellScope.maybeOf(context)?.libraryController;
    final Listenable listenable = libraryController == null
        ? widget.controller
        : Listenable.merge(<Listenable>[widget.controller, libraryController]);

    return ListenableBuilder(
      listenable: listenable,
      builder: (BuildContext context, Widget? child) {
        final List<Track> tracks = widget.controller.tracks;
        final bool isInitializing = _viewState == LibraryViewState.populated &&
            libraryController != null &&
            !libraryController.hasInitialized &&
            tracks.isEmpty;
        final LibraryViewState effectiveState = _resolveEffectiveState(
          tracks: tracks,
          libraryController: libraryController,
        );

        final String trackWord = tracks.length == 1 ? 'track' : 'tracks';
        final String subtitle = isInitializing
            ? 'Checking library...'
            : switch (effectiveState) {
                LibraryViewState.populated => '${tracks.length} local $trackWord',
                LibraryViewState.emptyFolder => 'Music/Melodica/ is empty',
                LibraryViewState.permissionNeeded => 'Permission required',
                LibraryViewState.permissionPermanentlyDenied => 'Access denied',
              };

        return Column(
          children: <Widget>[
            EditorialHeader(
              title: 'Library',
              subtitle: subtitle,
              actions: <Widget>[
                _HeaderIconPill(
                  icon: Ionicons.refresh,
                  semanticLabel: 'Rescan Music/Melodica folder',
                  onTap: () => _handleRescan(tracks.length, libraryController),
                ),
                const SizedBox(width: MelodicaSpacing.xs),
                _HeaderIconPill(
                  icon: Ionicons.settingsOutline,
                  semanticLabel: 'Open Settings',
                  onTap: _openSettingsScreen,
                ),
              ],
            ),
            if (_viewState != LibraryViewState.populated)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  MelodicaSpacing.screenHorizontal,
                  0,
                  MelodicaSpacing.screenHorizontal,
                  MelodicaSpacing.sm,
                ),
                child: _PreviewStateBanner(
                  viewState: _viewState,
                  onReset: () {
                    setState(() {
                      _viewState = LibraryViewState.populated;
                    });
                  },
                ),
              ),
            Expanded(
              child: isInitializing
                  ? const SizedBox.shrink()
                  : _buildBody(
                      effectiveState: effectiveState,
                      tracks: tracks,
                      bottomInset: bottomInset,
                      libraryController: libraryController,
                    ),
            ),
          ],
        );
      },
    );
  }

  /// Builds the active state view (empty, permission, or populated library).
  Widget _buildBody({
    required LibraryViewState effectiveState,
    required List<Track> tracks,
    required double bottomInset,
    required LibraryController? libraryController,
  }) {
    return switch (effectiveState) {
      LibraryViewState.emptyFolder => LibraryEmptyFolderView(
          bottomInset: bottomInset,
          onDownloadFromUrl: () {
            if (widget.onNavigateToDownloads != null) {
              widget.onNavigateToDownloads!();
            } else {
              showFloatingLibrarySnackBar(
                ScaffoldMessenger.maybeOf(context),
                'Open the Downloads tab to download audio from a URL',
              );
            }
          },
          onRescan: () {
            setState(() {
              _viewState = LibraryViewState.populated;
            });
            _handleRescan(tracks.length, libraryController);
          },
        ),
      LibraryViewState.permissionNeeded => LibraryPermissionView(
          isPermanentlyDenied: false,
          bottomInset: bottomInset,
          onPrimaryAction: () {
            if (libraryController != null) {
              libraryController.requestPermission();
            } else {
              setState(() {
                _viewState = LibraryViewState.populated;
              });
            }
          },
        ),
      LibraryViewState.permissionPermanentlyDenied => LibraryPermissionView(
          isPermanentlyDenied: true,
          bottomInset: bottomInset,
          onPrimaryAction: () {
            if (libraryController != null) {
              libraryController.openAppSettings();
            } else {
              showFloatingLibrarySnackBar(
                ScaffoldMessenger.maybeOf(context),
                'Android App Settings shortcut (mocked in Phase 1)',
              );
            }
          },
        ),
      LibraryViewState.populated => _buildPopulatedScrollView(
          tracks: tracks,
          bottomInset: bottomInset,
        ),
    };
  }

  /// Builds the scrollable populated Library content with quick-access strip,
  /// segment switcher, and the active Artists/Albums/Songs view.
  Widget _buildPopulatedScrollView({
    required List<Track> tracks,
    required double bottomInset,
  }) {
    final List<Track> quickAccessTracks =
        _quickAccessFilter == QuickAccessFilter.recentlyAdded
            ? LibraryCatalog.recentlyAdded(tracks)
            : LibraryCatalog.recentlyPlayed(tracks);
    final List<ArtistSummary> artists = LibraryCatalog.groupArtists(tracks);
    final List<AlbumSummary> albums = LibraryCatalog.groupAlbums(tracks);
    final List<Track> sortedSongs =
        LibraryCatalog.sortSongs(tracks, _sortOrder);
    final String? activeTrackId = widget.controller.currentTrack?.id;

    return CustomScrollView(
      key: const PageStorageKey<String>('library_tab_scroll'),
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: QuickAccessStrip(
            activeFilter: _quickAccessFilter,
            tracks: quickAccessTracks,
            activeTrackId: activeTrackId,
            onSelectFilter: (QuickAccessFilter filter) {
              setState(() {
                _quickAccessFilter = filter;
              });
            },
            onTapTrack: (Track track) {
              widget.controller.playTrack(track, queue: quickAccessTracks);
            },
          ),
        ),
        const SliverToBoxAdapter(
          child: SizedBox(height: MelodicaSpacing.md),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(
            horizontal: MelodicaSpacing.screenHorizontal,
          ),
          sliver: SliverToBoxAdapter(
            child: LibrarySegmentSwitcher(
              activeSegment: _activeSegment,
              onSelectSegment: (LibrarySegment segment) {
                setState(() {
                  _activeSegment = segment;
                });
              },
            ),
          ),
        ),
        const SliverToBoxAdapter(
          child: SizedBox(height: MelodicaSpacing.md),
        ),
        if (_activeSegment == LibrarySegment.artists)
          _buildArtistsSliver(artists: artists, bottomInset: bottomInset)
        else if (_activeSegment == LibrarySegment.albums)
          _buildAlbumsSliver(albums: albums, bottomInset: bottomInset)
        else ..._buildSongsSlivers(
          sortedSongs: sortedSongs,
          activeTrackId: activeTrackId,
          bottomInset: bottomInset,
        ),
      ],
    );
  }

  /// Builds the Artists sliver list.
  Widget _buildArtistsSliver({
    required List<ArtistSummary> artists,
    required double bottomInset,
  }) {
    final MelodicaColors colors = context.melodicaColors;

    return SliverPadding(
      padding: EdgeInsets.fromLTRB(
        MelodicaSpacing.screenHorizontal,
        0,
        MelodicaSpacing.screenHorizontal,
        bottomInset,
      ),
      sliver: SliverList.separated(
        itemCount: artists.length,
        separatorBuilder: (BuildContext context, int index) {
          return Divider(
            height: MelodicaSpacing.hairline,
            color: colors.borderHairline,
          );
        },
        itemBuilder: (BuildContext context, int index) {
          final ArtistSummary artist = artists[index];
          return ArtistRowCard(
            artist: artist,
            onTap: () => _openArtistDetail(artist),
          );
        },
      ),
    );
  }

  /// Builds the Albums sliver grid or an empty hint when only singles exist.
  Widget _buildAlbumsSliver({
    required List<AlbumSummary> albums,
    required double bottomInset,
  }) {
    if (albums.isEmpty) {
      final MelodicaColors colors = context.melodicaColors;
      return SliverPadding(
        padding: EdgeInsets.fromLTRB(
          MelodicaSpacing.screenHorizontal,
          MelodicaSpacing.md,
          MelodicaSpacing.screenHorizontal,
          bottomInset,
        ),
        sliver: SliverToBoxAdapter(
          child: TranslucentSurface(
            padding: const EdgeInsets.all(MelodicaSpacing.md),
            child: Text(
              'No named albums found. Loose singles appear under Artists and Songs.',
              style: MelodicaTypography.bodyMedium.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ),
        ),
      );
    }

    return SliverPadding(
      padding: EdgeInsets.fromLTRB(
        MelodicaSpacing.screenHorizontal,
        0,
        MelodicaSpacing.screenHorizontal,
        bottomInset,
      ),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: MelodicaSpacing.md,
          crossAxisSpacing: MelodicaSpacing.md,
          childAspectRatio: 0.76,
        ),
        delegate: SliverChildBuilderDelegate(
          (BuildContext context, int index) {
            final AlbumSummary album = albums[index];
            return AlbumGridCard(
              album: album,
              onTap: () => _openAlbumDetail(album),
            );
          },
          childCount: albums.length,
        ),
      ),
    );
  }

  /// Builds the Songs sort bar and track list slivers.
  List<Widget> _buildSongsSlivers({
    required List<Track> sortedSongs,
    required String? activeTrackId,
    required double bottomInset,
  }) {
    final MelodicaColors colors = context.melodicaColors;

    return <Widget>[
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(
          MelodicaSpacing.screenHorizontal,
          0,
          MelodicaSpacing.screenHorizontal,
          MelodicaSpacing.sm,
        ),
        sliver: SliverToBoxAdapter(
          child: SongSortBar(
            activeOrder: _sortOrder,
            onSelectOrder: (SongSortOrder order) {
              setState(() {
                _sortOrder = order;
              });
              (widget.libraryController ??
                      MelodicaShellScope.maybeOf(context)?.libraryController)
                  ?.loadTracks(sortOrder: order);
            },
          ),
        ),
      ),
      SliverPadding(
        padding: EdgeInsets.fromLTRB(
          MelodicaSpacing.screenHorizontal,
          0,
          MelodicaSpacing.screenHorizontal,
          bottomInset,
        ),
        sliver: SliverList.separated(
          itemCount: sortedSongs.length,
          separatorBuilder: (BuildContext context, int index) {
            return Divider(
              height: MelodicaSpacing.hairline,
              color: colors.borderHairline,
            );
          },
          itemBuilder: (BuildContext context, int index) {
            final Track track = sortedSongs[index];
            return TrackListTile(
              track: track,
              isCurrent: track.id == activeTrackId,
              onTap: () => widget.controller.playTrack(
                track,
                queue: sortedSongs,
              ),
              onMorePressed: () => showTrackOverflowSheet(
                context: context,
                track: track,
                controller: widget.controller,
              ),
            );
          },
        ),
      ),
    ];
  }
}

/// Flat icon button used in the Library [EditorialHeader] actions.
class _HeaderIconPill extends StatelessWidget {
  /// Creates a [_HeaderIconPill].
  const _HeaderIconPill({
    required this.icon,
    required this.semanticLabel,
    required this.onTap,
  });

  final IconData icon;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return PressableScale(
      semanticLabel: semanticLabel,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(MelodicaSpacing.xs),
        child: Icon(
          icon,
          size: 22,
          color: colors.textPrimary,
        ),
      ),
    );
  }
}

/// Inline banner shown when a Phase 1 dev preview state is active.
class _PreviewStateBanner extends StatelessWidget {
  /// Creates a [_PreviewStateBanner].
  const _PreviewStateBanner({
    required this.viewState,
    required this.onReset,
  });

  final LibraryViewState viewState;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: MelodicaSpacing.md,
        vertical: MelodicaSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: MelodicaRadii.card,
      ),
      child: Row(
        children: <Widget>[
          Icon(
            Ionicons.eyeOutline,
            size: 16,
            color: colors.textSecondary,
          ),
          const SizedBox(width: MelodicaSpacing.xs),
          Expanded(
            child: Text(
              'Dev preview: ${viewState.label}',
              style: MelodicaTypography.labelMedium.copyWith(
                color: colors.textPrimary,
              ),
            ),
          ),
          PressableScale(
            semanticLabel: 'Reset preview state',
            onTap: onReset,
            child: Text(
              'Reset',
              style: MelodicaTypography.labelMedium.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
