import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ionicons/ionicons.dart';

import '../../app/shell/melodica_shell_scope.dart';
import '../../app/theme/melodica_colors.dart';
import '../../app/theme/melodica_radii.dart';
import '../../app/theme/melodica_spacing.dart';
import '../../app/theme/melodica_typography.dart';
import '../../core/models/download_item.dart';
import '../../core/widgets/editorial_header.dart';
import '../../core/widgets/empty_error_state.dart';
import '../../core/widgets/pressable_scale.dart';
import '../library/library_controller.dart';
import '../library/widgets/library_feedback.dart';
import 'downloads_controller.dart';
import 'widgets/discard_download_dialog.dart';
import 'widgets/download_item_row.dart';
import 'widgets/download_url_input.dart';
import 'widgets/review_and_save_sheet.dart';

/// Callback returning plain text from the system clipboard.
typedef ClipboardTextReader = Future<String?> Function();

/// Downloads tab screen with direct-audio URL input, multi-status download
/// rows, and save-time metadata review workflow.
class DownloadsTabScreen extends StatefulWidget {
  /// Creates a [DownloadsTabScreen].
  const DownloadsTabScreen({
    super.key,
    this.controller,
    this.clipboardTextReader,
  });

  /// Optional external [DownloadsController] for testing or shared state.
  final DownloadsController? controller;

  /// Optional clipboard reader override for deterministic widget testing.
  final ClipboardTextReader? clipboardTextReader;

  @override
  State<DownloadsTabScreen> createState() => _DownloadsTabScreenState();
}

/// Manages URL input focus, inline validation state, and download controller
/// binding for [DownloadsTabScreen].
class _DownloadsTabScreenState extends State<DownloadsTabScreen> {
  late DownloadsController _controller;
  late bool _ownsController;
  final TextEditingController _urlController = TextEditingController();
  final FocusNode _urlFocusNode = FocusNode();

  bool _isUrlFocused = false;
  bool _hasUrlText = false;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? DownloadsController();
    _initializeControllerIfNeeded();
    _urlFocusNode.addListener(_handleFocusChanged);
  }

  @override
  void didUpdateWidget(covariant DownloadsTabScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      if (_ownsController) {
        _controller.dispose();
      }
      _ownsController = widget.controller == null;
      _controller = widget.controller ?? DownloadsController();
      _initializeControllerIfNeeded();
    }
  }

  /// Hydrates persisted downloads when [_controller] is backed by SQLite.
  void _initializeControllerIfNeeded() {
    if (!_controller.hasInitialized) {
      unawaited(_controller.initialize());
    }
  }

  @override
  void dispose() {
    _urlFocusNode
      ..removeListener(_handleFocusChanged)
      ..dispose();
    _urlController.dispose();
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  /// Syncs [_isUrlFocused] with [_urlFocusNode].
  void _handleFocusChanged() {
    if (_isUrlFocused != _urlFocusNode.hasFocus) {
      setState(() {
        _isUrlFocused = _urlFocusNode.hasFocus;
      });
    }
  }

  /// Reads clipboard text via injected reader or [Clipboard.getData].
  Future<String?> _readClipboardText() async {
    if (widget.clipboardTextReader != null) {
      return widget.clipboardTextReader!();
    }
    final ClipboardData? data = await Clipboard.getData(Clipboard.kTextPlain);
    return data?.text;
  }

  /// Pastes a URL from clipboard into the URL input field.
  Future<void> _handlePaste() async {
    final String? pasted = await _readClipboardText();
    if (!mounted) {
      return;
    }

    final String trimmed = pasted?.trim() ?? '';
    if (trimmed.isEmpty) {
      showFloatingLibrarySnackBar(
        ScaffoldMessenger.maybeOf(context),
        'Clipboard is empty.',
      );
      return;
    }

    setState(() {
      _urlController.value = TextEditingValue(
        text: trimmed,
        selection: TextSelection.collapsed(offset: trimmed.length),
      );
      _hasUrlText = true;
      _validationError = null;
    });
  }

  /// Clears the URL input field and any active inline validation error.
  void _handleClearUrl() {
    setState(() {
      _urlController.clear();
      _hasUrlText = false;
      _validationError = null;
    });
  }

  /// Updates [_hasUrlText] and clears [_validationError] only when needed.
  void _handleUrlChanged(String value) {
    final bool hasText = value.isNotEmpty;
    if (_validationError != null || hasText != _hasUrlText) {
      setState(() {
        _hasUrlText = hasText;
        _validationError = null;
      });
    }
  }

  /// Validates and submits the entered URL(s) to [_controller].
  void _handleSubmitUrl() {
    final String? error = _controller.submitUrls(_urlController.text);
    if (error != null) {
      setState(() {
        _validationError = error;
      });
      return;
    }

    setState(() {
      _urlController.clear();
      _hasUrlText = false;
      _validationError = null;
    });
    _urlFocusNode.unfocus();
  }

  /// Prompts for confirmation and discards a staged [item] when confirmed.
  Future<bool> _handleDiscardDownload(DownloadItem item) async {
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
    final bool confirmed = await showDiscardDownloadDialog(
      context: context,
      item: item,
    );

    if (!confirmed || !mounted) {
      return false;
    }

    _controller.dismissDownload(item.id);
    showFloatingLibrarySnackBar(
      messenger,
      'Discarded "${item.title ?? item.suggestedFileName}".',
    );
    return true;
  }

  /// Opens the Review & Save bottom sheet for [item].
  Future<void> _handleOpenReviewSheet(DownloadItem item) {
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
    final LibraryController? libraryController =
        MelodicaShellScope.maybeOf(context)?.libraryController;

    return showReviewAndSaveSheet(
      context: context,
      item: item,
      loadStagingMetadata: _controller.readStagingMetadata,
      onDiscard: () => _handleDiscardDownload(item),
      onSave: ({
        required String title,
        required String artist,
        required String album,
        required String fileName,
        Uint8List? artworkBytes,
      }) async {
        final String? error = await _controller.saveReviewedMetadata(
          id: item.id,
          title: title,
          artist: artist,
          album: album,
          fileName: fileName,
          artworkBytes: artworkBytes,
        );

        if (error != null) {
          return error;
        }

        await libraryController?.loadTracks();

        final String displayTitle = title.trim().isEmpty
            ? DownloadsController.deriveTitleFromFileName(fileName)
            : title.trim();
        showFloatingLibrarySnackBar(
          messenger,
          'Saved "$displayTitle" to Music/Melodica/.',
        );
        return null;
      },
    );
  }

  /// Formats the header subtitle for [count] download items.
  String _subtitleForCount(int count) {
    if (count == 0) {
      return 'No active or recent transfers';
    }
    return count == 1 ? '1 recent transfer' : '$count recent transfers';
  }

  /// Builds the Clear All header pill action when downloads exist.
  Widget _buildClearAllAction(MelodicaColors colors) {
    return PressableScale(
      semanticLabel: 'Clear all downloads',
      onTap: _controller.clearAll,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: MelodicaSpacing.sm + 2,
          vertical: MelodicaSpacing.xs + 2,
        ),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: MelodicaRadii.pillRadius,
          border: Border.all(
            color: colors.borderHairline,
            width: MelodicaSpacing.hairline,
          ),
        ),
        child: Text(
          'Clear All',
          style: MelodicaTypography.labelMedium.copyWith(
            color: colors.textSecondary,
          ),
        ),
      ),
    );
  }

  /// Builds the error, empty, or scrollable downloads list view.
  Widget _buildDownloadsBody(
    MelodicaColors colors,
    List<DownloadItem> items,
    double bottomInset,
  ) {
    if (items.isEmpty && _controller.initializationError != null) {
      return SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(
          MelodicaSpacing.screenHorizontal,
          MelodicaSpacing.lg,
          MelodicaSpacing.screenHorizontal,
          bottomInset,
        ),
        child: EmptyErrorState(
          icon: Ionicons.alertCircleOutline,
          title: 'Could not load downloads',
          message:
              'Melodica could not open your saved download history. Tap Retry to try again.',
          actionLabel: 'Retry',
          onAction: () => unawaited(_controller.initialize()),
          isError: true,
        ),
      );
    }

    if (items.isEmpty) {
      return SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(
          MelodicaSpacing.screenHorizontal,
          MelodicaSpacing.lg,
          MelodicaSpacing.screenHorizontal,
          bottomInset,
        ),
        child: const EmptyErrorState(
          icon: Ionicons.cloudDownloadOutline,
          title: 'No downloads yet',
          message:
              'Paste one or more direct audio URLs above to download tracks into Music/Melodica/.',
        ),
      );
    }

    return ListView.separated(
      key: const PageStorageKey<String>('downloads_tab_scroll'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(
        MelodicaSpacing.screenHorizontal,
        MelodicaSpacing.xs,
        MelodicaSpacing.screenHorizontal,
        bottomInset,
      ),
      itemCount: items.length,
      separatorBuilder: (BuildContext context, int index) {
        return Divider(
          height: MelodicaSpacing.hairline,
          color: colors.borderHairline,
        );
      },
      itemBuilder: (BuildContext context, int index) {
        final DownloadItem item = items[index];
        return DownloadItemRow(
          item: item,
          onCancel: () => _controller.cancelDownload(item.id),
          onReviewAndSave: () => _handleOpenReviewSheet(item),
          onRetry: () => _controller.retryDownload(item.id),
          onDismiss: () {
            if (item.status == DownloadStatus.readyToSave) {
              unawaited(_handleDiscardDownload(item));
            } else {
              _controller.dismissDownload(item.id);
            }
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final double bottomInset = MelodicaShellScope.bottomInsetOf(context);

    return ListenableBuilder(
      listenable: _controller,
      builder: (BuildContext context, Widget? child) {
        final List<DownloadItem> items = _controller.items;

        return Column(
          children: <Widget>[
            EditorialHeader(
              title: 'Downloads',
              subtitle: _subtitleForCount(items.length),
              actions: items.isEmpty
                  ? const <Widget>[]
                  : <Widget>[_buildClearAllAction(colors)],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                MelodicaSpacing.screenHorizontal,
                0,
                MelodicaSpacing.screenHorizontal,
                MelodicaSpacing.md,
              ),
              child: DownloadUrlInput(
                controller: _urlController,
                focusNode: _urlFocusNode,
                isFocused: _isUrlFocused,
                hasText: _hasUrlText,
                errorText: _validationError,
                onChanged: _handleUrlChanged,
                onPaste: _handlePaste,
                onClear: _handleClearUrl,
                onSubmit: _handleSubmitUrl,
              ),
            ),
            Divider(
              height: MelodicaSpacing.hairline,
              color: colors.borderHairline,
            ),
            Expanded(
              child: _buildDownloadsBody(colors, items, bottomInset),
            ),
          ],
        );
      },
    );
  }
}
