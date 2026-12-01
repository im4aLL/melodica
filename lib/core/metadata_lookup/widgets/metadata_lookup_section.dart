import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_radii.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../widgets/pressable_scale.dart';
import '../musicbrainz_lookup_client.dart';

/// Reusable inline "Lookup Info" button, loading/error feedback, and
/// MusicBrainz match picker for metadata editing sheets.
class MetadataLookupSection extends StatefulWidget {
  /// Creates a [MetadataLookupSection].
  const MetadataLookupSection({
    super.key,
    required this.titleController,
    required this.artistController,
    required this.onApplyMatch,
    required this.onArtworkFetched,
    this.lookupClient,
    this.enabled = true,
  });

  /// Controller providing the current song title query.
  final TextEditingController titleController;

  /// Controller providing the optional artist query.
  final TextEditingController artistController;

  /// Invoked when the user selects a [MusicBrainzMatch] from the results list.
  final ValueChanged<MusicBrainzMatch> onApplyMatch;

  /// Invoked when Cover Art Archive bytes are fetched for the selected match.
  final ValueChanged<Uint8List> onArtworkFetched;

  /// Optional [MusicBrainzLookupClient] override for testing.
  final MusicBrainzLookupClient? lookupClient;

  /// Whether lookup interactions are enabled.
  final bool enabled;

  @override
  State<MetadataLookupSection> createState() => _MetadataLookupSectionState();
}

/// Manages MusicBrainz search state, match selection, and cover art fetching
/// for [MetadataLookupSection].
class _MetadataLookupSectionState extends State<MetadataLookupSection> {
  late final MusicBrainzLookupClient _client;

  bool _isSearching = false;
  bool _isFetchingArtwork = false;
  bool _isExpanded = false;
  String? _statusMessage;
  bool _isError = false;
  List<MusicBrainzMatch> _matches = const <MusicBrainzMatch>[];
  int _searchEpoch = 0;
  int _artworkEpoch = 0;

  @override
  void initState() {
    super.initState();
    _client = widget.lookupClient ?? MusicBrainzLookupClient();
  }

  /// Queries MusicBrainz using the current Title and optional Artist fields.
  Future<void> _handleLookup() async {
    if (!widget.enabled || _isSearching) {
      return;
    }

    final String title = widget.titleController.text.trim();
    if (title.isEmpty) {
      setState(() {
        _statusMessage = 'Enter a song title first to look up info.';
        _isError = true;
        _matches = const <MusicBrainzMatch>[];
        _isExpanded = false;
      });
      return;
    }

    final int epoch = ++_searchEpoch;
    setState(() {
      _isSearching = true;
      _statusMessage = null;
      _isError = false;
      _matches = const <MusicBrainzMatch>[];
      _isExpanded = false;
    });

    try {
      final String rawArtist = widget.artistController.text.trim();
      final String lowerArtist = rawArtist.toLowerCase();
      final String? queryArtist =
          (rawArtist.isEmpty ||
              lowerArtist == 'unknown artist' ||
              lowerArtist == 'unknown')
          ? null
          : rawArtist;
      final List<MusicBrainzMatch> results = await _client.searchRecordings(
        title: title,
        artist: queryArtist,
      );

      if (!mounted || epoch != _searchEpoch) {
        return;
      }

      if (results.isEmpty) {
        setState(() {
          _isSearching = false;
          _statusMessage = 'No matching songs found.';
          _isError = false;
          _matches = const <MusicBrainzMatch>[];
          _isExpanded = false;
        });
        return;
      }

      setState(() {
        _isSearching = false;
        _statusMessage = null;
        _isError = false;
        _matches = results;
        _isExpanded = true;
      });
    } on MetadataLookupException catch (error) {
      if (!mounted || epoch != _searchEpoch) {
        return;
      }

      setState(() {
        _isSearching = false;
        _statusMessage = error.message;
        _isError = true;
        _matches = const <MusicBrainzMatch>[];
        _isExpanded = false;
      });
    }
  }

  /// Applies [match] to the parent form and fetches cover art if available.
  Future<void> _handleSelectMatch(MusicBrainzMatch match) async {
    setState(() {
      _isExpanded = false;
      _statusMessage = null;
      _isError = false;
    });

    widget.onApplyMatch(match);

    if (!match.hasCoverArtCandidate) {
      return;
    }

    final int epoch = ++_artworkEpoch;
    setState(() {
      _isFetchingArtwork = true;
    });

    final Uint8List? artworkBytes = await _client.fetchCoverArt(
      releaseId: match.releaseId,
      releaseGroupId: match.releaseGroupId,
      artworkUrl: match.artworkUrl,
    );

    if (!mounted || epoch != _artworkEpoch) {
      return;
    }

    setState(() {
      _isFetchingArtwork = false;
    });

    if (artworkBytes != null && artworkBytes.isNotEmpty) {
      widget.onArtworkFetched(artworkBytes);
    }
  }

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            PressableScale(
              semanticLabel: 'Lookup Info',
              onTap: (widget.enabled && !_isSearching)
                  ? () => unawaited(_handleLookup())
                  : null,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: MelodicaSpacing.md,
                  vertical: MelodicaSpacing.xs,
                ),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: MelodicaRadii.pillRadius,
                  border: Border.all(
                    color: colors.borderHairline,
                    width: MelodicaSpacing.hairline,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (_isSearching)
                      SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colors.accent,
                        ),
                      )
                    else
                      Icon(
                        Ionicons.sparklesOutline,
                        size: 15,
                        color: colors.accent,
                      ),
                    const SizedBox(width: MelodicaSpacing.xs),
                    Text(
                      _isSearching ? 'Searching...' : 'Lookup Info',
                      style: MelodicaTypography.labelMedium.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_isFetchingArtwork) ...<Widget>[
              const SizedBox(width: MelodicaSpacing.sm),
              SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(
                  strokeWidth: 1.8,
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(width: MelodicaSpacing.xs),
              Text(
                'Fetching artwork...',
                style: MelodicaTypography.bodySmall.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ],
          ],
        ),
        if (_statusMessage != null) ...<Widget>[
          const SizedBox(height: MelodicaSpacing.xs),
          Text(
            _statusMessage!,
            style: MelodicaTypography.bodySmall.copyWith(
              color: _isError ? colors.error : colors.textSecondary,
            ),
          ),
        ],
        if (_isExpanded && _matches.isNotEmpty) ...<Widget>[
          const SizedBox(height: MelodicaSpacing.sm),
          _buildResultsCard(colors),
        ],
      ],
    );
  }

  /// Builds the inline expandable list of MusicBrainz matches.
  Widget _buildResultsCard(MelodicaColors colors) {
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: MelodicaRadii.card,
        border: Border.all(
          color: colors.borderHairline,
          width: MelodicaSpacing.hairline,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(
              left: MelodicaSpacing.md,
              right: MelodicaSpacing.xs,
              top: MelodicaSpacing.xs,
              bottom: MelodicaSpacing.xs,
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'Select a match',
                    style: MelodicaTypography.labelMedium.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Dismiss matches',
                  icon: Icon(
                    Ionicons.closeOutline,
                    size: 18,
                    color: colors.textSecondary,
                  ),
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    setState(() {
                      _isExpanded = false;
                    });
                  },
                ),
              ],
            ),
          ),
          Divider(
            height: MelodicaSpacing.hairline,
            color: colors.borderHairline,
          ),
          for (int i = 0; i < _matches.length; i++) ...<Widget>[
            _buildMatchRow(_matches[i], colors),
            if (i < _matches.length - 1)
              Divider(
                height: MelodicaSpacing.hairline,
                color: colors.borderHairline,
              ),
          ],
        ],
      ),
    );
  }

  /// Builds a single tappable [MusicBrainzMatch] row.
  Widget _buildMatchRow(MusicBrainzMatch match, MelodicaColors colors) {
    final List<String> details = <String>[match.artist];
    if (match.album.isNotEmpty) {
      details.add(match.album);
    }
    final String? year = match.releaseYear;
    if (year != null) {
      details.add(year);
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => unawaited(_handleSelectMatch(match)),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: MelodicaSpacing.md,
            vertical: MelodicaSpacing.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                match.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MelodicaTypography.titleMedium.copyWith(
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: MelodicaSpacing.xxs),
              Text(
                details.join(' - '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: MelodicaTypography.bodySmall.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
