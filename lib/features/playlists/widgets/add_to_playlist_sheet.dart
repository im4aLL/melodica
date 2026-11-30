import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_radii.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../../core/models/playlist.dart';
import '../../../core/models/track.dart';
import '../../../core/widgets/melodica_bottom_sheet.dart';
import '../../../core/widgets/pressable_scale.dart';
import '../../library/widgets/library_feedback.dart';
import '../../player/mock_playback_controller.dart';

/// Opens the multi-select Add to Playlist bottom sheet for [track], allowing
/// the user to toggle existing playlists or create a new playlist inline.
Future<void> showAddToPlaylistSheet({
  required BuildContext context,
  required Track track,
  required MockPlaybackController controller,
  ScaffoldMessengerState? messenger,
}) {
  final ScaffoldMessengerState? resolvedMessenger =
      messenger ?? ScaffoldMessenger.maybeOf(context);

  return showMelodicaBottomSheet<void>(
    context: context,
    title: 'Add to Playlist',
    subtitle: track.title,
    builder: (BuildContext sheetContext) {
      return _AddToPlaylistContent(
        track: track,
        controller: controller,
        messenger: resolvedMessenger,
      );
    },
  );
}

/// Stateful content for the multi-select Add to Playlist bottom sheet.
class _AddToPlaylistContent extends StatefulWidget {
  /// Creates an [_AddToPlaylistContent].
  const _AddToPlaylistContent({
    required this.track,
    required this.controller,
    this.messenger,
  });

  final Track track;
  final MockPlaybackController controller;
  final ScaffoldMessengerState? messenger;

  @override
  State<_AddToPlaylistContent> createState() => _AddToPlaylistContentState();
}

/// Manages multi-select playlist IDs and inline playlist creation state.
class _AddToPlaylistContentState extends State<_AddToPlaylistContent> {
  late final Set<String> _initialIds;
  late final Set<String> _selectedIds;
  final TextEditingController _newPlaylistController = TextEditingController();
  bool _isCreatingInline = false;
  String? _inlineError;

  @override
  void initState() {
    super.initState();
    _initialIds = widget.controller.catalog.userPlaylists
        .where((Playlist item) => item.trackIds.contains(widget.track.id))
        .map((Playlist item) => item.id)
        .toSet();
    _selectedIds = Set<String>.of(_initialIds);
  }

  @override
  void dispose() {
    _newPlaylistController.dispose();
    super.dispose();
  }

  /// Toggles membership selection for [playlistId].
  void _toggleSelection(String playlistId) {
    setState(() {
      if (_selectedIds.contains(playlistId)) {
        _selectedIds.remove(playlistId);
      } else {
        _selectedIds.add(playlistId);
      }
    });
  }

  /// Creates a new user playlist from the inline input, immediately inserts
  /// [widget.track], and selects the new playlist once persisted.
  Future<void> _submitInlinePlaylist() async {
    final String trimmed = _newPlaylistController.text.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _inlineError = 'Enter a playlist name';
      });
      return;
    }

    final Playlist? created = await widget.controller.catalog.createPlaylist(
      trimmed,
      initialTrackIds: <String>[widget.track.id],
    );

    if (!mounted) {
      return;
    }

    if (created == null) {
      setState(() {
        _inlineError =
            widget.controller.catalog.lastError?.message ??
            'Could not create playlist';
      });
      return;
    }

    setState(() {
      _selectedIds.add(created.id);
      _newPlaylistController.clear();
      _isCreatingInline = false;
      _inlineError = null;
    });
  }

  /// Commits playlist membership changes, waits for SQLite persistence, and
  /// closes the sheet.
  Future<void> _handleSave() async {
    final Set<String> addedIds = _selectedIds.difference(_initialIds);
    final NavigatorState navigator = Navigator.of(context);
    final bool saved = await widget.controller.catalog.setTrackPlaylists(
      widget.track.id,
      _selectedIds,
    );

    if (!mounted) {
      return;
    }

    if (!saved) {
      return;
    }

    navigator.pop();

    final String message = _buildConfirmationMessage(addedIds);
    if (message.isNotEmpty) {
      showFloatingLibrarySnackBar(widget.messenger, message);
    }
  }

  /// Builds a concise snackbar message describing the membership update.
  String _buildConfirmationMessage(Set<String> addedIds) {
    if (addedIds.length == 1) {
      final Playlist? target = widget.controller.catalog.findPlaylistById(
        addedIds.first,
      );
      if (target != null) {
        return 'Added "${widget.track.title}" to ${target.name}';
      }
    }

    if (addedIds.length > 1) {
      return 'Added "${widget.track.title}" to ${addedIds.length} playlists';
    }

    if (_selectedIds.length != _initialIds.length ||
        !_selectedIds.containsAll(_initialIds)) {
      return 'Updated playlists for "${widget.track.title}"';
    }

    return '';
  }

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final List<Playlist> userPlaylists =
        widget.controller.catalog.userPlaylists;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (_isCreatingInline)
          _InlineCreatePlaylistRow(
            controller: _newPlaylistController,
            errorText: _inlineError,
            onChanged: () {
              if (_inlineError != null) {
                setState(() {
                  _inlineError = null;
                });
              }
            },
            onSubmit: _submitInlinePlaylist,
            onCancel: () {
              setState(() {
                _isCreatingInline = false;
                _inlineError = null;
                _newPlaylistController.clear();
              });
            },
          )
        else
          PressableScale(
            semanticLabel: 'Create New Playlist',
            onTap: () {
              setState(() {
                _isCreatingInline = true;
              });
            },
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: MelodicaSpacing.md,
                vertical: MelodicaSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: MelodicaRadii.card,
                border: Border.all(
                  color: colors.accent.withValues(alpha: 0.4),
                  width: MelodicaSpacing.hairline,
                ),
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    Ionicons.addCircleOutline,
                    size: 20,
                    color: colors.accent,
                  ),
                  const SizedBox(width: MelodicaSpacing.sm),
                  Text(
                    'Create New Playlist',
                    style: MelodicaTypography.titleMedium.copyWith(
                      color: colors.accent,
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: MelodicaSpacing.sm),
        if (userPlaylists.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: MelodicaSpacing.md),
            child: Text(
              'No custom playlists yet. Create one above to add this track.',
              textAlign: TextAlign.center,
              style: MelodicaTypography.bodySmall.copyWith(
                color: colors.textSecondary,
              ),
            ),
          )
        else
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 260),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: userPlaylists.length,
              separatorBuilder: (BuildContext context, int index) {
                return const SizedBox(height: MelodicaSpacing.xs);
              },
              itemBuilder: (BuildContext context, int index) {
                final Playlist playlist = userPlaylists[index];
                final bool isSelected = _selectedIds.contains(playlist.id);
                final int count = playlist.trackIds.length;
                final String trackWord = count == 1 ? 'track' : 'tracks';

                return PressableScale(
                  semanticLabel: 'Toggle ${playlist.name}',
                  onTap: () => _toggleSelection(playlist.id),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: MelodicaSpacing.md,
                      vertical: MelodicaSpacing.sm,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: MelodicaRadii.card,
                      border: Border.all(
                        color: isSelected
                            ? colors.accent
                            : colors.borderHairline,
                        width: MelodicaSpacing.hairline,
                      ),
                    ),
                    child: Row(
                      children: <Widget>[
                        _SelectionCheckbox(isSelected: isSelected),
                        const SizedBox(width: MelodicaSpacing.sm),
                        Expanded(
                          child: Text(
                            playlist.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: MelodicaTypography.titleMedium.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: MelodicaSpacing.xs),
                        Text(
                          '$count $trackWord',
                          style: MelodicaTypography.bodySmall.copyWith(
                            color: colors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        const SizedBox(height: MelodicaSpacing.md),
        PressableScale(
          semanticLabel: 'Save playlist selection',
          onTap: _handleSave,
          child: Container(
            key: const ValueKey<String>('add_to_playlist_save_button'),
            padding: const EdgeInsets.symmetric(vertical: MelodicaSpacing.sm),
            decoration: BoxDecoration(
              color: colors.accent,
              borderRadius: MelodicaRadii.pillRadius,
            ),
            alignment: Alignment.center,
            child: Text(
              'Save',
              style: MelodicaTypography.labelMedium.copyWith(
                color: colors.onAccent,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Custom selection checkbox indicator for playlist multi-select rows.
class _SelectionCheckbox extends StatelessWidget {
  /// Creates a [_SelectionCheckbox].
  const _SelectionCheckbox({
    required this.isSelected,
  });

  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        color: isSelected ? colors.accent : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: isSelected ? colors.accent : colors.borderStrong,
          width: 1.5,
        ),
      ),
      child: isSelected
          ? Icon(
              Ionicons.checkmark,
              size: 14,
              color: colors.onAccent,
            )
          : null,
    );
  }
}

/// Inline input row for creating a new playlist directly inside the picker.
class _InlineCreatePlaylistRow extends StatelessWidget {
  /// Creates an [_InlineCreatePlaylistRow].
  const _InlineCreatePlaylistRow({
    required this.controller,
    required this.errorText,
    required this.onChanged,
    required this.onSubmit,
    required this.onCancel,
  });

  final TextEditingController controller;
  final String? errorText;
  final VoidCallback onChanged;
  final VoidCallback onSubmit;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return Container(
      padding: const EdgeInsets.all(MelodicaSpacing.sm),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: MelodicaRadii.card,
        border: Border.all(
          color: colors.borderHairline,
          width: MelodicaSpacing.hairline,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: TextField(
              controller: controller,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              onChanged: (_) => onChanged(),
              onSubmitted: (_) => onSubmit(),
              decoration: InputDecoration(
                hintText: 'New playlist name',
                errorText: errorText,
                isDense: true,
              ),
            ),
          ),
          const SizedBox(width: MelodicaSpacing.xs),
          PressableScale(
            semanticLabel: 'Create inline playlist',
            onTap: onSubmit,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: MelodicaSpacing.sm,
                vertical: MelodicaSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: colors.accent,
                borderRadius: MelodicaRadii.pillRadius,
              ),
              child: Text(
                'Add',
                style: MelodicaTypography.labelMedium.copyWith(
                  color: colors.onAccent,
                ),
              ),
            ),
          ),
          const SizedBox(width: MelodicaSpacing.xxs),
          PressableScale(
            semanticLabel: 'Cancel inline playlist',
            onTap: onCancel,
            child: Padding(
              padding: const EdgeInsets.all(MelodicaSpacing.xs),
              child: Icon(
                Ionicons.close,
                size: 20,
                color: colors.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
