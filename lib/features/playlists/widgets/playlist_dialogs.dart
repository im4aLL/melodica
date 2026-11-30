import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_radii.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../../core/models/playlist.dart';
import '../../../core/widgets/pressable_scale.dart';

/// Displays a custom dialog to create a new user playlist.
///
/// Invokes [onCreate] with the trimmed non-empty playlist name.
Future<void> showCreatePlaylistDialog({
  required BuildContext context,
  required ValueChanged<String> onCreate,
}) {
  return showDialog<void>(
    context: context,
    builder: (BuildContext dialogContext) {
      return _PlaylistNameDialog(
        title: 'New Playlist',
        subtitle: 'Give your custom playlist a name.',
        confirmLabel: 'Create',
        hintText: 'e.g. Sunday Morning',
        onSubmit: onCreate,
      );
    },
  );
}

/// Displays a custom dialog to rename an existing user [playlist].
///
/// Invokes [onRename] with the trimmed non-empty new name.
Future<void> showRenamePlaylistDialog({
  required BuildContext context,
  required Playlist playlist,
  required ValueChanged<String> onRename,
}) {
  return showDialog<void>(
    context: context,
    builder: (BuildContext dialogContext) {
      return _PlaylistNameDialog(
        title: 'Rename Playlist',
        subtitle: 'Update the name for "${playlist.name}".',
        confirmLabel: 'Save',
        hintText: 'Playlist name',
        initialValue: playlist.name,
        onSubmit: onRename,
      );
    },
  );
}

/// Displays a confirmation dialog before deleting [playlist].
///
/// Explicitly informs the user that audio files on the device are not deleted.
Future<void> showDeletePlaylistDialog({
  required BuildContext context,
  required Playlist playlist,
  required VoidCallback onConfirmDelete,
}) {
  return showDialog<void>(
    context: context,
    builder: (BuildContext dialogContext) {
      final MelodicaColors colors = dialogContext.melodicaColors;

      return Dialog(
        backgroundColor: colors.surfaceElevated,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: MelodicaRadii.artworkLarge,
        ),
        child: Padding(
          padding: const EdgeInsets.all(MelodicaSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: colors.error.withValues(alpha: 0.14),
                  borderRadius: MelodicaRadii.card,
                ),
                child: Icon(
                  Ionicons.trashOutline,
                  color: colors.error,
                ),
              ),
              const SizedBox(height: MelodicaSpacing.md),
              Text(
                'Delete Playlist?',
                style: MelodicaTypography.headline.copyWith(
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: MelodicaSpacing.xs),
              Text(
                'Deleting "${playlist.name}" only removes this playlist. Audio files on your device are not deleted.',
                style: MelodicaTypography.bodyMedium.copyWith(
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: MelodicaSpacing.lg),
              Row(
                children: <Widget>[
                  Expanded(
                    child: PressableScale(
                      semanticLabel: 'Cancel delete playlist',
                      onTap: () => Navigator.of(dialogContext).pop(),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          vertical: MelodicaSpacing.sm,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: MelodicaRadii.pillRadius,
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
                      semanticLabel: 'Confirm delete playlist',
                      onTap: () {
                        Navigator.of(dialogContext).pop();
                        onConfirmDelete();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          vertical: MelodicaSpacing.sm,
                        ),
                        decoration: BoxDecoration(
                          color: colors.error,
                          borderRadius: MelodicaRadii.pillRadius,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          'Delete',
                          style: MelodicaTypography.labelMedium.copyWith(
                            color: colors.onError,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Shared modal dialog for entering or editing a playlist name.
class _PlaylistNameDialog extends StatefulWidget {
  /// Creates a [_PlaylistNameDialog].
  const _PlaylistNameDialog({
    required this.title,
    required this.subtitle,
    required this.confirmLabel,
    required this.hintText,
    required this.onSubmit,
    this.initialValue = '',
  });

  final String title;
  final String subtitle;
  final String confirmLabel;
  final String hintText;
  final String initialValue;
  final ValueChanged<String> onSubmit;

  @override
  State<_PlaylistNameDialog> createState() => _PlaylistNameDialogState();
}

/// Manages text input and validation state for [_PlaylistNameDialog].
class _PlaylistNameDialogState extends State<_PlaylistNameDialog> {
  late final TextEditingController _nameController;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialValue);
    if (widget.initialValue.isNotEmpty) {
      _nameController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: widget.initialValue.length,
      );
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  /// Validates and submits the trimmed playlist name.
  void _handleSubmit() {
    final String trimmed = _nameController.text.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _errorText = 'Please enter a playlist name';
      });
      return;
    }

    Navigator.of(context).pop();
    widget.onSubmit(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return Dialog(
      backgroundColor: colors.surfaceElevated,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: MelodicaRadii.artworkLarge,
      ),
      child: Padding(
        padding: const EdgeInsets.all(MelodicaSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              widget.title,
              style: MelodicaTypography.headline.copyWith(
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: MelodicaSpacing.xs),
            Text(
              widget.subtitle,
              style: MelodicaTypography.bodyMedium.copyWith(
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: MelodicaSpacing.md),
            TextField(
              controller: _nameController,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              onChanged: (_) {
                if (_errorText != null) {
                  setState(() {
                    _errorText = null;
                  });
                }
              },
              onSubmitted: (_) => _handleSubmit(),
              decoration: InputDecoration(
                hintText: widget.hintText,
                errorText: _errorText,
              ),
            ),
            const SizedBox(height: MelodicaSpacing.lg),
            Row(
              children: <Widget>[
                Expanded(
                  child: PressableScale(
                    semanticLabel: 'Cancel',
                    onTap: () => Navigator.of(context).pop(),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: MelodicaSpacing.sm,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surface,
                        borderRadius: MelodicaRadii.pillRadius,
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
                    semanticLabel: widget.confirmLabel,
                    onTap: _handleSubmit,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: MelodicaSpacing.sm,
                      ),
                      decoration: BoxDecoration(
                        color: colors.accent,
                        borderRadius: MelodicaRadii.pillRadius,
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        widget.confirmLabel,
                        style: MelodicaTypography.labelMedium.copyWith(
                          color: colors.onAccent,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
