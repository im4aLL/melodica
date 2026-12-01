import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_radii.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../../core/fixtures/mock_fixtures.dart';
import '../../../core/metadata_lookup/musicbrainz_lookup_client.dart';
import '../../../core/metadata_lookup/widgets/metadata_lookup_section.dart';
import '../../../core/models/album_palette.dart';
import '../../../core/models/track.dart';
import '../../../core/widgets/artwork_frame.dart';
import '../../../core/widgets/melodica_bottom_sheet.dart';
import '../../../core/widgets/pressable_scale.dart';
import '../../downloads/download_title_formatter.dart';

/// Callback signature invoked when the user saves edited track metadata.
///
/// Returns `null` when saving succeeded, or a user-facing error message when
/// saving failed.
typedef SaveTrackInfoCallback = Future<String?> Function({
  required String title,
  required String artist,
  required String album,
  Uint8List? artworkBytes,
});

/// Opens the Edit Song Info bottom sheet for [track].
Future<void> showEditTrackInfoSheet({
  required BuildContext context,
  required Track track,
  required SaveTrackInfoCallback onSave,
  MusicBrainzLookupClient? lookupClient,
}) {
  return showMelodicaBottomSheet<void>(
    context: context,
    title: 'Edit Song Info',
    subtitle: 'Update track details in your library.',
    builder: (BuildContext sheetContext) {
      return _EditTrackInfoSheetBody(
        track: track,
        onSave: onSave,
        lookupClient: lookupClient,
      );
    },
  );
}

/// Stateful form body for editing a saved track's Title, Artist, and Album.
class _EditTrackInfoSheetBody extends StatefulWidget {
  /// Creates an [_EditTrackInfoSheetBody].
  const _EditTrackInfoSheetBody({
    required this.track,
    required this.onSave,
    this.lookupClient,
  });

  final Track track;
  final SaveTrackInfoCallback onSave;
  final MusicBrainzLookupClient? lookupClient;

  @override
  State<_EditTrackInfoSheetBody> createState() =>
      _EditTrackInfoSheetBodyState();
}

/// Manages text controllers, title validation, and save submission for
/// [_EditTrackInfoSheetBody].
class _EditTrackInfoSheetBodyState extends State<_EditTrackInfoSheetBody> {
  late final TextEditingController _titleController;
  late final TextEditingController _artistController;
  late final TextEditingController _albumController;
  Uint8List? _lookupArtworkBytes;
  String? _titleError;
  String? _saveError;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.track.title);
    _artistController = TextEditingController(text: widget.track.artist);
    _albumController = TextEditingController(text: widget.track.album);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _artistController.dispose();
    _albumController.dispose();
    super.dispose();
  }

  /// Validates the edited title and commits metadata via [widget.onSave].
  Future<void> _handleSave() async {
    if (_isSaving) {
      return;
    }

    final String title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() {
        _titleError = 'Title cannot be empty.';
      });
      return;
    }

    setState(() {
      _isSaving = true;
      _titleError = null;
      _saveError = null;
    });

    final String? error = await widget.onSave(
      title: title,
      artist: _artistController.text.trim(),
      album: _albumController.text.trim(),
      artworkBytes: _lookupArtworkBytes,
    );

    if (!mounted) {
      return;
    }

    if (error != null) {
      setState(() {
        _isSaving = false;
        _saveError = error;
      });
      return;
    }

    Navigator.of(context).pop();
  }

  /// Builds the track artwork preview and file metadata summary row.
  Widget _buildPreviewHeader(MelodicaColors colors) {
    final AlbumPalette palette = MockFixtures.paletteById(widget.track.paletteId);
    final int dotIndex = widget.track.fileName.lastIndexOf('.');
    final String extensionLabel =
        (dotIndex > 0 && dotIndex < widget.track.fileName.length - 1)
            ? widget.track.fileName.substring(dotIndex + 1).toUpperCase()
            : 'AUDIO';
    final List<String> detailParts = <String>[extensionLabel];

    if (widget.track.fileSizeBytes > 0) {
      detailParts.add(formatDownloadBytes(widget.track.fileSizeBytes));
    }
    if (widget.track.duration > Duration.zero) {
      detailParts.add(Track.formatDuration(widget.track.duration));
    }

    final ImageProvider<Object>? lookupImageProvider =
        (_lookupArtworkBytes != null && _lookupArtworkBytes!.isNotEmpty)
        ? MemoryImage(_lookupArtworkBytes!)
        : null;

    return Row(
      children: <Widget>[
        ArtworkFrame(
          size: 56,
          borderRadius: MelodicaRadii.card,
          imageProvider: lookupImageProvider,
          artworkCachePath: widget.track.artworkCachePath,
          placeholderTint: palette.primaryAccent,
          placeholderIcon: Ionicons.musicalNotes,
        ),
        const SizedBox(width: MelodicaSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                widget.track.fileName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MelodicaTypography.titleMedium.copyWith(
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: MelodicaSpacing.xxs),
              Text(
                detailParts.join(' - '),
                style: MelodicaTypography.bodySmall.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Builds the editable Title, Artist, and Album form fields.
  Widget _buildMetadataFields() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _TrackInfoField(
          label: 'Title',
          hintText: 'Track title',
          controller: _titleController,
          textInputAction: TextInputAction.next,
          errorText: _titleError,
          onChanged: (_) {
            if (_titleError != null) {
              setState(() {
                _titleError = null;
              });
            }
          },
        ),
        const SizedBox(height: MelodicaSpacing.md),
        _TrackInfoField(
          label: 'Artist',
          hintText: 'Artist name',
          controller: _artistController,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: MelodicaSpacing.md),
        _TrackInfoField(
          label: 'Album',
          hintText: 'Album name',
          controller: _albumController,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => unawaited(_handleSave()),
        ),
      ],
    );
  }

  /// Builds the pinned Cancel and Save action buttons.
  Widget _buildActionButtons(MelodicaColors colors) {
    return Row(
      children: <Widget>[
        Expanded(
          child: PressableScale(
            semanticLabel: 'Cancel',
            onTap: _isSaving ? null : () => Navigator.of(context).pop(),
            child: Container(
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: MelodicaRadii.pillRadius,
                border: Border.all(
                  color: colors.borderHairline,
                  width: MelodicaSpacing.hairline,
                ),
              ),
              child: Text(
                'Cancel',
                style: MelodicaTypography.labelMedium.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: MelodicaSpacing.sm),
        Expanded(
          child: PressableScale(
            semanticLabel: 'Save',
            onTap: _isSaving ? null : () => unawaited(_handleSave()),
            child: Container(
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _isSaving
                    ? colors.accent.withValues(alpha: 0.65)
                    : colors.accent,
                borderRadius: MelodicaRadii.pillRadius,
              ),
              child: Text(
                _isSaving ? 'Saving...' : 'Save',
                style: MelodicaTypography.labelMedium.copyWith(
                  color: colors.onAccent,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return PopScope(
      canPop: !_isSaving,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Flexible(
            child: Scrollbar(
              thumbVisibility: true,
              child: SingleChildScrollView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _buildPreviewHeader(colors),
                    const SizedBox(height: MelodicaSpacing.md),
                    MetadataLookupSection(
                      titleController: _titleController,
                      artistController: _artistController,
                      lookupClient: widget.lookupClient,
                      enabled: !_isSaving,
                      onApplyMatch: (MusicBrainzMatch match) {
                        setState(() {
                          _titleController.text = match.title;
                          _titleError = null;
                          _artistController.text = match.artist;
                          if (match.album.isNotEmpty) {
                            _albumController.text = match.album;
                          }
                        });
                      },
                      onArtworkFetched: (Uint8List bytes) {
                        setState(() {
                          _lookupArtworkBytes = bytes;
                        });
                      },
                    ),
                    const SizedBox(height: MelodicaSpacing.md),
                    _buildMetadataFields(),
                  ],
                ),
              ),
            ),
          ),
          if (_saveError != null) ...<Widget>[
            const SizedBox(height: MelodicaSpacing.sm),
            Text(
              _saveError!,
              style: MelodicaTypography.bodySmall.copyWith(
                color: colors.error,
              ),
            ),
          ],
          const SizedBox(height: MelodicaSpacing.md),
          _buildActionButtons(colors),
        ],
      ),
    );
  }
}

/// Custom-styled labeled text field used inside [_EditTrackInfoSheetBody].
class _TrackInfoField extends StatelessWidget {
  /// Creates a [_TrackInfoField].
  const _TrackInfoField({
    required this.label,
    required this.hintText,
    required this.controller,
    required this.textInputAction,
    this.errorText,
    this.onChanged,
    this.onSubmitted,
  });

  final String label;
  final String hintText;
  final TextEditingController controller;
  final TextInputAction textInputAction;
  final String? errorText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final bool hasError = errorText != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: MelodicaTypography.labelMedium.copyWith(
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(height: MelodicaSpacing.xs),
        Container(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: MelodicaRadii.card,
            border: Border.all(
              color: hasError ? colors.error : colors.borderHairline,
              width: MelodicaSpacing.hairline,
            ),
          ),
          child: TextField(
            controller: controller,
            textInputAction: textInputAction,
            onChanged: onChanged,
            onSubmitted: onSubmitted,
            style: MelodicaTypography.bodyLarge.copyWith(
              color: colors.textPrimary,
            ),
            cursorColor: colors.accent,
            decoration: InputDecoration(
              filled: false,
              hintText: hintText,
              hintStyle: MelodicaTypography.bodyLarge.copyWith(
                color: colors.textMuted,
              ),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: MelodicaSpacing.md,
                vertical: MelodicaSpacing.sm,
              ),
            ),
          ),
        ),
        if (hasError) ...<Widget>[
          const SizedBox(height: MelodicaSpacing.xxs),
          Text(
            errorText!,
            style: MelodicaTypography.bodySmall.copyWith(
              color: colors.error,
            ),
          ),
        ],
      ],
    );
  }
}
