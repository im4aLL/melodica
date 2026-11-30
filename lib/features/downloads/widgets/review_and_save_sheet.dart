import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_radii.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../../core/fixtures/mock_fixtures.dart';
import '../../../core/models/download_item.dart';
import '../../../core/widgets/artwork_frame.dart';
import '../../../core/widgets/melodica_bottom_sheet.dart';
import '../../../core/widgets/pressable_scale.dart';
import '../downloads_controller.dart';

/// Callback signature invoked when the user confirms save-time metadata.
typedef SaveReviewedMetadataCallback = void Function({
  required String title,
  required String artist,
  required String album,
  required String fileName,
});

/// Opens the Review & Save metadata editing bottom sheet for [item].
Future<void> showReviewAndSaveSheet({
  required BuildContext context,
  required DownloadItem item,
  required SaveReviewedMetadataCallback onSave,
}) {
  return showMelodicaBottomSheet<void>(
    context: context,
    title: 'Review & Save',
    subtitle: 'Confirm track details before saving to Music/Melodica/.',
    builder: (BuildContext sheetContext) {
      return _ReviewAndSaveSheetBody(
        item: item,
        onSave: onSave,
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
  });

  final DownloadItem item;
  final SaveReviewedMetadataCallback onSave;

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
  String? _fileNameError;

  @override
  void initState() {
    super.initState();
    final ({String baseName, String extension}) parts =
        DownloadsController.splitFileName(widget.item.suggestedFileName);
    _fileExtension = parts.extension;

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
  }

  @override
  void dispose() {
    _titleController.dispose();
    _artistController.dispose();
    _albumController.dispose();
    _fileNameController.dispose();
    super.dispose();
  }

  /// Validates [baseName] for empty values, path separators, or dot segments.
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
    return null;
  }

  /// Validates the edited filename and commits metadata via [widget.onSave].
  void _handleSave() {
    final String baseName = _fileNameController.text.trim();
    final String? validationError = _validateFileBaseName(baseName);
    if (validationError != null) {
      setState(() {
        _fileNameError = validationError;
      });
      return;
    }

    final String finalFileName = '$baseName$_fileExtension';
    widget.onSave(
      title: _titleController.text.trim(),
      artist: _artistController.text.trim(),
      album: _albumController.text.trim(),
      fileName: finalFileName,
    );
    Navigator.of(context).pop();
  }

  /// Builds the staged audio artwork preview and destination summary row.
  Widget _buildPreviewHeader(MelodicaColors colors) {
    final int sizeBytes = widget.item.totalBytes ?? widget.item.bytesReceived;
    final String extensionLabel = _fileExtension.isEmpty
        ? 'AUDIO'
        : _fileExtension.replaceFirst('.', '').toUpperCase();

    return Row(
      children: <Widget>[
        ArtworkFrame(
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
                sizeBytes > 0
                    ? '$extensionLabel - ${DownloadsController.formatBytes(sizeBytes)}'
                    : extensionLabel,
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

  /// Builds the pinned Cancel and Save action buttons.
  Widget _buildActionButtons(MelodicaColors colors) {
    return Row(
      children: <Widget>[
        Expanded(
          child: PressableScale(
            semanticLabel: 'Cancel',
            onTap: () => Navigator.of(context).pop(),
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
            onTap: _handleSave,
            child: Container(
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.accent,
                borderRadius: MelodicaRadii.pillRadius,
              ),
              child: Text(
                'Save',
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
    final MediaQueryData mediaQuery = MediaQuery.of(context);
    final double availableHeight = mediaQuery.size.height -
        mediaQuery.viewInsets.bottom -
        mediaQuery.padding.vertical;
    final double maxBodyHeight = math.max(120.0, availableHeight * 0.68);

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxBodyHeight),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _buildPreviewHeader(colors),
                  const SizedBox(height: MelodicaSpacing.lg),
                  _buildMetadataFields(),
                ],
              ),
            ),
          ),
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
