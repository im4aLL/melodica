import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_radii.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../../core/platform/media_storage/media_storage_models.dart';
import '../../../core/widgets/melodica_bottom_sheet.dart';
import '../../../core/widgets/pressable_scale.dart';
import '../../../core/widgets/translucent_surface.dart';

/// User confirmation returned by [showImportLocalAudioSheet].
@immutable
class ImportLocalAudioConfirmation {
  /// Creates an [ImportLocalAudioConfirmation].
  const ImportLocalAudioConfirmation({
    required this.deleteSourcesAfterImport,
  });

  /// Whether original source files should be deleted after each copy succeeds.
  final bool deleteSourcesAfterImport;
}

/// Shows the post-picker confirmation bottom sheet for copying selected local
/// audio [files] into `Music/Melodica/`.
Future<ImportLocalAudioConfirmation?> showImportLocalAudioSheet({
  required BuildContext context,
  required List<PickedLocalAudioFile> files,
}) {
  return showMelodicaBottomSheet<ImportLocalAudioConfirmation>(
    context: context,
    title: 'Import Local Audio',
    subtitle: 'Copies selected audio into Music/Melodica/.',
    builder: (BuildContext sheetContext) {
      return ImportLocalAudioSheetBody(files: files);
    },
  );
}

/// Confirmation sheet body summarizing picked local audio files and offering an
/// opt-in checkbox to delete original source files after a verified copy.
class ImportLocalAudioSheetBody extends StatefulWidget {
  /// Creates an [ImportLocalAudioSheetBody].
  const ImportLocalAudioSheetBody({
    required this.files,
    super.key,
  });

  /// Files returned by the platform multi-file picker.
  final List<PickedLocalAudioFile> files;

  @override
  State<ImportLocalAudioSheetBody> createState() =>
      _ImportLocalAudioSheetBodyState();
}

class _ImportLocalAudioSheetBodyState extends State<ImportLocalAudioSheetBody> {
  static const int _maxPreviewFiles = 3;

  bool _deleteSourcesAfterImport = false;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final List<PickedLocalAudioFile> supportedFiles = widget.files
        .where((PickedLocalAudioFile file) => file.isSupported)
        .toList(growable: false);
    final int supportedCount = supportedFiles.length;
    final int unsupportedCount = widget.files.length - supportedCount;
    final bool anyDeletable = supportedFiles.any(
      (PickedLocalAudioFile file) => file.canDeleteSource,
    );
    final List<PickedLocalAudioFile> previewFiles =
        supportedFiles.take(_maxPreviewFiles).toList(growable: false);
    final int remainingCount = supportedCount - previewFiles.length;

    final String readySummary = supportedCount == 0
        ? 'No supported audio files selected'
        : supportedCount == 1
            ? '1 song ready to import'
            : '$supportedCount songs ready to import';

    final String importLabel = supportedCount == 1
        ? 'Import 1 Song'
        : 'Import $supportedCount Songs';

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          TranslucentSurface(
            padding: const EdgeInsets.all(MelodicaSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(
                      Ionicons.musicalNotesOutline,
                      size: 18,
                      color: colors.accent,
                    ),
                    const SizedBox(width: MelodicaSpacing.xs),
                    Expanded(
                      child: Text(
                        readySummary,
                        style: MelodicaTypography.titleMedium.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                if (unsupportedCount > 0) ...<Widget>[
                  const SizedBox(height: MelodicaSpacing.xxs),
                  Text(
                    unsupportedCount == 1
                        ? '1 unsupported file will be skipped.'
                        : '$unsupportedCount unsupported files will be skipped.',
                    style: MelodicaTypography.bodySmall.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                ],
                if (previewFiles.isNotEmpty) ...<Widget>[
                  const SizedBox(height: MelodicaSpacing.sm),
                  for (final PickedLocalAudioFile file in previewFiles)
                    Padding(
                      padding: const EdgeInsets.only(bottom: MelodicaSpacing.xxs),
                      child: Text(
                        file.fileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: MelodicaTypography.bodySmall.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  if (remainingCount > 0)
                    Text(
                      remainingCount == 1
                          ? 'and 1 more file'
                          : 'and $remainingCount more files',
                      style: MelodicaTypography.labelSmall.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: MelodicaSpacing.md),
          Material(
            color: Colors.transparent,
            child: CheckboxListTile(
              key: const ValueKey<String>('import_delete_sources_checkbox'),
              value: anyDeletable && _deleteSourcesAfterImport,
              onChanged: anyDeletable
                  ? (bool? checked) {
                      setState(() {
                        _deleteSourcesAfterImport = checked ?? false;
                      });
                    }
                  : null,
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              activeColor: colors.accent,
              checkColor: colors.onAccent,
              title: Text(
                'Delete original files after importing',
                style: MelodicaTypography.bodyMedium.copyWith(
                  color: anyDeletable ? colors.textPrimary : colors.textMuted,
                ),
              ),
              subtitle: Text(
                anyDeletable
                    ? 'Originals are removed only after each copy succeeds.'
                    : 'Original files from this source cannot be deleted.',
                style: MelodicaTypography.bodySmall.copyWith(
                  color: colors.textMuted,
                ),
              ),
            ),
          ),
          const SizedBox(height: MelodicaSpacing.md),
          Row(
            children: <Widget>[
              Expanded(
                child: PressableScale(
                  semanticLabel: 'Cancel import',
                  onTap: () => Navigator.of(context).pop(),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: MelodicaSpacing.sm,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: MelodicaRadii.pillRadius,
                      border: Border.all(color: colors.borderHairline),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'Cancel',
                      style: MelodicaTypography.labelMedium.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: MelodicaSpacing.sm),
              Expanded(
                child: PressableScale(
                  semanticLabel: importLabel,
                  onTap: supportedCount > 0
                      ? () => Navigator.of(context).pop(
                            ImportLocalAudioConfirmation(
                              deleteSourcesAfterImport:
                                  anyDeletable && _deleteSourcesAfterImport,
                            ),
                          )
                      : null,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: MelodicaSpacing.sm,
                    ),
                    decoration: BoxDecoration(
                      color: supportedCount > 0
                          ? colors.accent
                          : colors.surface,
                      borderRadius: MelodicaRadii.pillRadius,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      importLabel,
                      style: MelodicaTypography.labelMedium.copyWith(
                        color: supportedCount > 0
                            ? colors.onAccent
                            : colors.textMuted,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
