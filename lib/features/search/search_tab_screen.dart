import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../app/shell/melodica_shell_scope.dart';
import '../../app/theme/melodica_colors.dart';
import '../../app/theme/melodica_spacing.dart';
import '../../app/theme/melodica_typography.dart';
import '../../core/fixtures/mock_fixtures.dart';
import '../../core/models/album_palette.dart';
import '../../core/models/track.dart';
import '../../core/widgets/artwork_frame.dart';
import '../../core/widgets/editorial_header.dart';
import '../../core/widgets/empty_error_state.dart';
import '../../core/widgets/pressable_scale.dart';
import '../library/widgets/track_overflow_sheet.dart';
import '../player/mock_playback_controller.dart';

/// Phase 1 Search tab screen with instant local filtering over mock tracks.
class SearchTabScreen extends StatefulWidget {
  /// Creates a [SearchTabScreen].
  const SearchTabScreen({
    required this.controller,
    super.key,
  });

  /// Playback controller updated when a search result track is tapped.
  final MockPlaybackController controller;

  @override
  State<SearchTabScreen> createState() => _SearchTabScreenState();
}

/// Manages the local search query state for [SearchTabScreen].
class _SearchTabScreenState extends State<SearchTabScreen> {
  final TextEditingController _queryController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  /// Filters [widget.controller.tracks] by title, artist, or album.
  List<Track> _filteredTracks() {
    final String normalized = _query.trim().toLowerCase();

    if (normalized.isEmpty) {
      return widget.controller.tracks;
    }

    return widget.controller.tracks.where((Track track) {
      return track.title.toLowerCase().contains(normalized) ||
          track.artist.toLowerCase().contains(normalized) ||
          track.album.toLowerCase().contains(normalized);
    }).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final List<Track> results = _filteredTracks();
    final double bottomInset = MelodicaShellScope.bottomInsetOf(context);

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
            MelodicaSpacing.md,
          ),
          child: TextField(
            controller: _queryController,
            onChanged: (String value) {
              setState(() {
                _query = value;
              });
            },
            decoration: const InputDecoration(
              hintText: 'Search tracks, artists, or albums',
              prefixIcon: Icon(Ionicons.search),
            ),
          ),
        ),
        Expanded(
          child: results.isEmpty
              ? Padding(
                  padding: EdgeInsets.only(bottom: bottomInset),
                  child: EmptyErrorState(
                    icon: Ionicons.searchOutline,
                    title: 'No Matches',
                    message: 'No local tracks match "$_query".',
                    actionLabel: 'Clear Search',
                    onAction: () {
                      _queryController.clear();
                      setState(() {
                        _query = '';
                      });
                    },
                  ),
                )
              : ListView.separated(
                  key: const PageStorageKey<String>('search_tab_scroll'),
                  padding: EdgeInsets.fromLTRB(
                    MelodicaSpacing.screenHorizontal,
                    0,
                    MelodicaSpacing.screenHorizontal,
                    bottomInset,
                  ),
                  itemCount: results.length,
                  separatorBuilder: (BuildContext context, int index) {
                    return Divider(
                      height: MelodicaSpacing.hairline,
                      color: colors.borderHairline,
                    );
                  },
                  itemBuilder: (BuildContext context, int index) {
                    final Track track = results[index];
                    final AlbumPalette palette =
                        MockFixtures.paletteById(track.paletteId);

                    return PressableScale(
                      onTap: () => widget.controller.playTrack(
                        track,
                        queue: results,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: MelodicaSpacing.sm,
                        ),
                        child: Row(
                          children: <Widget>[
                            ArtworkFrame(
                              size: 44,
                              placeholderTint: palette.primaryAccent,
                            ),
                            const SizedBox(width: MelodicaSpacing.sm),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    track.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: MelodicaTypography.titleMedium
                                        .copyWith(color: colors.textPrimary),
                                  ),
                                  Text(
                                    '${track.artist} - ${track.album}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: MelodicaTypography.bodySmall
                                        .copyWith(color: colors.textSecondary),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              track.formattedDuration,
                              style: MelodicaTypography.timestamp.copyWith(
                                color: colors.textMuted,
                              ),
                            ),
                            const SizedBox(width: MelodicaSpacing.xs),
                            PressableScale(
                              semanticLabel: 'More actions for ${track.title}',
                              onTap: () => showTrackOverflowSheet(
                                context: context,
                                track: track,
                                controller: widget.controller,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(MelodicaSpacing.xs),
                                child: Icon(
                                  Ionicons.ellipsisVertical,
                                  size: 18,
                                  color: colors.textMuted,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
