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
import '../../../core/models/download_item.dart';
import '../../../core/platform/metadata/metadata_models.dart';
import '../../../core/widgets/artwork_frame.dart';
import '../../../core/widgets/melodica_bottom_sheet.dart';
import '../../../core/widgets/pressable_scale.dart';
import '../download_title_formatter.dart';
import '../downloads_controller.dart';

/// Callback signature invoked when the user confirms save-time metadata.
///
/// Returns `null` when saving succeeded, or a user-facing error message when
/// committing failed.
typedef SaveReviewedMetadataCallback = Future<String?> Function({
  required String title,
  required String artist,
  required String album,
  required String fileName,
  Uint8List? artworkBytes,
});

/// Optional callback for lazily loading embedded metadata from [stagingPath].
typedef StagingMetadataLoader = Future<ExtractedAudioMetadata?> Function(
  String? stagingPath,
);

/// Optional callback invoked when the user chooses to discard the staged
/// download from within the Review & Save sheet.
///
/// Returns `true` when the download was confirmed and discarded so the sheet
/// should close.
typedef DiscardDownloadCallback = Future<bool> Function();

/// Opens the Review & Save metadata editing bottom sheet for [item].
Future<void> showReviewAndSaveSheet({
  required BuildContext context,
  required DownloadItem item,
  required SaveReviewedMetadataCallback onSave,
  DiscardDownloadCallback? onDiscard,
  StagingMetadataLoader? loadStagingMetadata,
  MusicBrainzLookupClient? lookupClient,
}) {
  return showMelodicaBottomSheet<void>(
    context: context,
    title: 'Review & Save',
    subtitle: 'Confirm track details before saving to Music/Melodica/.',
    builder: (BuildContext sheetContext) {
      return _ReviewAndSaveSheetBody(
        item: item,
        onSave: onSave,
        onDiscard: onDiscard,
        loadStagingMetadata: loadStagingMetadata,
        lookupClient: lookupClient,
      );
    },
  );
}

/// Stateful form body for editing Title, Artist, Album, and Filename.
class _ReviewAndSaveSheetBody extends StatefulWidget {
  /// Creates a [_ReviewAndSaveSheetBody].
  const _ReviewAndSaveSheetBody({
    required this.item,
    required this.onSave,
    this.onDiscard,
    this.loadStagingMetadata,
    this.lookupClient,
  });

  final DownloadItem item;
  final SaveReviewedMetadataCallback onSave;
  final DiscardDownloadCallback? onDiscard;
  final StagingMetadataLoader? loadStagingMetadata;
  final MusicBrainzLookupClient? lookupClient;

  @override
  State<_ReviewAndSaveSheetBody> createState() =>
      _ReviewAndSaveSheetBodyState();
}

/// Manages text controllers, filename validation, and save submission for
/// [_ReviewAndSaveSheetBody].
class _ReviewAndSaveSheetBodyState extends State<_ReviewAndSaveSheetBody> {
  late final TextEditingController _titleController;
  late final TextEditingController _artistController;
  late final TextEditingController _albumController;
  late final TextEditingController _fileNameController;
  late final String _fileExtension;
  Uint8List? _artworkBytes;
  Uint8List? _lookupArtworkBytes;
  Duration? _duration;
  String? _fileNameError;
  String? _saveError;
  bool _isSaving = false;
  bool _isDiscarding = false;

  bool get _isBusy => _isSaving || _isDiscarding;

  @override
  void initState() {
    super.initState();
    final ({String baseName, String extension}) parts =
        DownloadsController.splitFileName(widget.item.suggestedFileName);
    _fileExtension = parts.extension;
    _artworkBytes = widget.item.artworkBytes;
    _duration = widget.item.duration;

    _titleController = TextEditingController(
      text: widget.item.title ??
          DownloadsController.deriveTitleFromFileName(
            widget.item.suggestedFileName,
          ),
    );
    _artistController = TextEditingController(
      text: widget.item.artist ?? '',
    );
    _albumController = TextEditingController(
      text: widget.item.album ?? '',
    );
    _fileNameController = TextEditingController(
      text: parts.baseName,
    );

    if (_artworkBytes == null &&
        widget.item.stagingPath != null &&
        widget.loadStagingMetadata != null) {
      unawaited(_loadMissingMetadata());
    }
  }

  /// Lazily loads embedded artwork and duration from the staging file when not
  /// already present on [widget.item] (for example after an app restart).
  Future<void> _loadMissingMetadata() async {
    final ExtractedAudioMetadata? metadata = await widget.loadStagingMetadata!(
      widget.item.stagingPath,
    );
    if (!mounted || metadata == null) {
      return;
    }

    setState(() {
      if (metadata.hasArtwork) {
        _artworkBytes = metadata.artworkBytes;
      }
      if (metadata.duration != null) {
        _duration = metadata.duration;
      }
      if (_artistController.text.isEmpty &&
          metadata.artist != null &&
          metadata.artist!.isNotEmpty) {
        _artistController.text = metadata.artist!;
      }
      if (_albumController.text.isEmpty &&
          metadata.album != null &&
          metadata.album!.isNotEmpty) {
        _albumController.text = metadata.album!;
      }
    });
  }

  @override
  void dispose() {
    _titleController.dispose();
    _artistController.dispose();
    _albumController.dispose();
    _fileNameController.dispose();
    super.dispose();
  }

  /// Validates [baseName] for empty values, dot-only values, path separators,
  /// or dot segments.
  String? _validateFileBaseName(String baseName) {
    if (baseName.isEmpty) {
      return 'Filename cannot be empty.';
    }
    if (baseName.contains('/') ||
        baseName.contains('\\') ||
        baseName == '.' ||
        baseName == '..') {
      return 'Filename cannot contain / or \\ or be "." / "..".';
    }
    if (baseName.replaceAll(RegExp(r'^[.\s]+|[.\s]+$'), '').isEmpty) {
      return 'Filename cannot consist only of dots.';
    }
    return null;
  }

  /// Validates the edited filename and commits metadata via [widget.onSave].
  Future<void> _handleSave() async {
    if (_isBusy) {
      return;
    }

    final String baseName = _fileNameController.text.trim();
    final String? validationError = _validateFileBaseName(baseName);
    if (validationError != null) {
      setState(() {
        _fileNameError = validationError;
      });
      return;
    }

    final String finalFileName = sanitizeDownloadFileName(
      '$baseName$_fileExtension',
      fallback: widget.item.suggestedFileName,
    );

    setState(() {
      _isSaving = true;
      _saveError = null;
    });

    final String? error = await widget.onSave(
      title: _titleController.text.trim(),
      artist: _artistController.text.trim(),
      album: _albumController.text.trim(),
      fileName: finalFileName,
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

  /// Builds the staged audio artwork preview and destination summary row.
  Widget _buildPreviewHeader(MelodicaColors colors) {
    final int sizeBytes = widget.item.totalBytes ?? widget.item.bytesReceived;
    final String extensionLabel = _fileExtension.isEmpty
        ? 'AUDIO'
        : _fileExtension.replaceFirst('.', '').toUpperCase();
    final List<String> detailParts = <String>[extensionLabel];
    if (sizeBytes > 0) {
      detailParts.add(DownloadsController.formatBytes(sizeBytes));
    }
    if (_duration != null && _duration! > Duration.zero) {
      detailParts.add(formatDownloadDuration(_duration!));
    }

    final ImageProvider<Object>? artworkProvider =
        (_artworkBytes != null && _artworkBytes!.isNotEmpty)
        ? MemoryImage(_artworkBytes!)
        : null;

    return Row(
      children: <Widget>[
        ArtworkFrame(
          imageProvider: artworkProvider,
          size: 64,
          borderRadius: MelodicaRadii.card,
          placeholderTint: MockFixtures.palettes.first.primaryAccent,
          placeholderIcon: Ionicons.musicalNotes,
        ),
        const SizedBox(width: MelodicaSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Staged Audio Ready',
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
              const SizedBox(height: MelodicaSpacing.xxs),
              Text(
                'Destination: Music/Melodica/',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MelodicaTypography.bodySmall.copyWith(
                  color: colors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Builds the editable Title, Artist, Album, and Filename form fields.
  Widget _buildMetadataFields() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _MetadataField(
          label: 'Title',
          hintText: 'Track title',
          controller: _titleController,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: MelodicaSpacing.md),
        _MetadataField(
          label: 'Artist',
          hintText: 'Artist name',
          controller: _artistController,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: MelodicaSpacing.md),
        _MetadataField(
          label: 'Album',
          hintText: 'Album name',
          controller: _albumController,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: MelodicaSpacing.md),
        _MetadataField(
          label: 'Filename',
          hintText: 'track_name',
          controller: _fileNameController,
          textInputAction: TextInputAction.done,
          errorText: _fileNameError,
          onChanged: (_) {
            if (_fileNameError != null) {
              setState(() {
                _fileNameError = null;
              });
            }
          },
          onSubmitted: (_) => _handleSave(),
          trailingBadge: _fileExtension.isEmpty ? null : _fileExtension,
        ),
      ],
    );
  }

  /// Invokes [widget.onDiscard] and closes the sheet when the user confirms.
  Future<void> _handleDiscard() async {
    final DiscardDownloadCallback? onDiscard = widget.onDiscard;
    if (onDiscard == null || _isBusy) {
      return;
    }

    setState(() {
      _isDiscarding = true;
    });

    final bool discarded = await onDiscard();
    if (!mounted) {
      return;
    }

    if (discarded) {
      Navigator.of(context).pop();
      return;
    }

    setState(() {
      _isDiscarding = false;
    });
  }

  /// Builds the pinned Discard (when supported), Cancel, and Save buttons.
  Widget _buildActionButtons(MelodicaColors colors) {
    return Row(
      children: <Widget>[
        if (widget.onDiscard != null) ...<Widget>[
          Tooltip(
            message: 'Discard download',
            child: PressableScale(
              semanticLabel: 'Discard download',
              onTap: _isBusy ? null : () => unawaited(_handleDiscard()),
              child: Container(
                width: 46,
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.error.withValues(alpha: 0.12),
                  borderRadius: MelodicaRadii.pillRadius,
                  border: Border.all(
                    color: colors.error.withValues(alpha: 0.3),
                    width: MelodicaSpacing.hairline,
                  ),
                ),
                child: Icon(
                  Ionicons.trashOutline,
                  size: 18,
                  color: colors.error,
                ),
              ),
            ),
          ),
          const SizedBox(width: MelodicaSpacing.sm),
        ],
        Expanded(
          child: PressableScale(
            semanticLabel: 'Cancel',
            onTap: _isBusy ? null : () => Navigator.of(context).pop(),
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
            onTap: _isBusy ? null : () => unawaited(_handleSave()),
            child: Container(
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _isBusy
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
      canPop: !_isBusy,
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
                      enabled: !_isBusy,
                      onApplyMatch: (MusicBrainzMatch match) {
                        setState(() {
                          _titleController.text = match.title;
                          _artistController.text = match.artist;
                          if (match.album.isNotEmpty) {
                            _albumController.text = match.album;
                          }
                        });
                      },
                      onArtworkFetched: (Uint8List bytes) {
                        setState(() {
                          _artworkBytes = bytes;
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

/// Custom-styled labeled text field used inside the Review & Save sheet.
class _MetadataField extends StatelessWidget {
  /// Creates a [_MetadataField].
  const _MetadataField({
    required this.label,
    required this.hintText,
    required this.controller,
    required this.textInputAction,
    this.trailingBadge,
    this.errorText,
    this.onChanged,
    this.onSubmitted,
  });

  final String label;
  final String hintText;
  final TextEditingController controller;
  final TextInputAction textInputAction;
  final String? trailingBadge;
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
          child: Row(
            children: <Widget>[
              Expanded(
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
              if (trailingBadge != null)
                Container(
                  margin: const EdgeInsets.only(right: MelodicaSpacing.sm),
                  padding: const EdgeInsets.symmetric(
                    horizontal: MelodicaSpacing.sm,
                    vertical: MelodicaSpacing.xxs,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surfaceElevated,
                    borderRadius: MelodicaRadii.artwork,
                    border: Border.all(
                      color: colors.borderHairline,
                      width: MelodicaSpacing.hairline,
                    ),
                  ),
                  child: Text(
                    trailingBadge!,
                    style: MelodicaTypography.labelSmall.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ),
            ],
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
