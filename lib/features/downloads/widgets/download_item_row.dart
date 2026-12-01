import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_radii.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../../core/models/download_item.dart';
import '../../../core/widgets/pressable_scale.dart';
import '../download_title_formatter.dart';

/// Displays a single download task row tailored to its [DownloadStatus].
class DownloadItemRow extends StatelessWidget {
  /// Creates a [DownloadItemRow].
  const DownloadItemRow({
    required this.item,
    required this.onCancel,
    required this.onReviewAndSave,
    required this.onRetry,
    required this.onDismiss,
    super.key,
  });

  /// Download item rendered by this row.
  final DownloadItem item;

  /// Callback invoked when Cancel is tapped on an active download.
  final VoidCallback onCancel;

  /// Callback invoked when Review & Save is tapped on a completed staging item.
  final VoidCallback onReviewAndSave;

  /// Callback invoked when Retry is tapped on a cancelled or failed download.
  final VoidCallback onRetry;

  /// Callback invoked when Dismiss or Discard is tapped on a download item.
  final VoidCallback onDismiss;

  /// Maps [status] to a readable label and semantic badge color.
  ({String label, Color color}) _statusPresentation(
    DownloadStatus status,
    MelodicaColors colors,
  ) {
    return switch (status) {
      DownloadStatus.downloading => (
          label: 'Downloading',
          color: colors.accent,
        ),
      DownloadStatus.readyToSave => (
          label: 'Ready to Save',
          color: colors.warning,
        ),
      DownloadStatus.saved => (label: 'Saved', color: colors.success),
      DownloadStatus.cancelled => (
          label: 'Cancelled',
          color: colors.textMuted,
        ),
      DownloadStatus.failed => (label: 'Failed', color: colors.error),
    };
  }

  /// Builds the secondary subtitle line for [item].
  String _subtitleText() {
    if (item.status == DownloadStatus.saved) {
      final String artist = item.artist?.trim() ?? '';
      if (artist.isNotEmpty) {
        return '$artist - ${item.suggestedFileName}';
      }
      return item.suggestedFileName;
    }

    if (item.artist != null && item.artist!.trim().isNotEmpty) {
      if (item.album != null && item.album!.trim().isNotEmpty) {
        return '${item.artist} - ${item.album}';
      }
      return item.artist!;
    }

    return _displayUrl(item.url);
  }

  /// Strips credentials, query-string, and fragment parameters from [rawUrl]
  /// before display so user credentials and signed tokens are not exposed in
  /// the UI subtitle.
  String _displayUrl(String rawUrl) {
    final Uri? parsed = Uri.tryParse(rawUrl);

    if (parsed != null && parsed.hasScheme && parsed.host.isNotEmpty) {
      return Uri(
        scheme: parsed.scheme,
        host: parsed.host,
        port: parsed.hasPort ? parsed.port : null,
        path: parsed.path,
      ).toString();
    }

    return rawUrl.split('?').first.split('#').first;
  }

  /// Formats the byte progress label for an active download.
  String _byteProgressLabel() {
    final String received = formatDownloadBytes(item.bytesReceived);
    if (item.totalBytes != null && item.totalBytes! > 0) {
      final String total = formatDownloadBytes(item.totalBytes!);
      return '$received / $total';
    }
    return received;
  }

  /// Builds the top title and status badge row.
  Widget _buildHeaderRow(MelodicaColors colors, bool isMuted) {
    final ({String label, Color color}) badge =
        _statusPresentation(item.status, colors);

    return Row(
      children: <Widget>[
        if (item.status == DownloadStatus.saved) ...<Widget>[
          Icon(
            Ionicons.checkmarkCircle,
            size: 16,
            color: colors.success,
          ),
          const SizedBox(width: MelodicaSpacing.xs),
        ],
        Expanded(
          child: Text(
            item.title ?? item.suggestedFileName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: MelodicaTypography.titleMedium.copyWith(
              color: isMuted ? colors.textSecondary : colors.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: MelodicaSpacing.sm),
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: MelodicaSpacing.sm,
            vertical: MelodicaSpacing.xxs,
          ),
          decoration: BoxDecoration(
            color: badge.color.withValues(alpha: 0.14),
            borderRadius: MelodicaRadii.pillRadius,
          ),
          child: Text(
            badge.label,
            style: MelodicaTypography.labelSmall.copyWith(
              color: badge.color,
            ),
          ),
        ),
      ],
    );
  }

  /// Builds the status-specific progress, error, and action controls.
  Widget _buildStatusSection(MelodicaColors colors) {
    return switch (item.status) {
      DownloadStatus.downloading => _buildDownloadingSection(colors),
      DownloadStatus.readyToSave => _buildReadyToSaveSection(colors),
      DownloadStatus.saved => _buildSavedSection(),
      DownloadStatus.cancelled => _buildCancelledSection(),
      DownloadStatus.failed => _buildFailedSection(colors),
    };
  }

  /// Builds progress bar, percentage, byte counter, and Cancel action.
  Widget _buildDownloadingSection(MelodicaColors colors) {
    final bool hasKnownTotal = item.totalBytes != null && item.totalBytes! > 0;
    final String percentageLabel = hasKnownTotal
        ? '${(item.progress * 100).clamp(0, 100).round()}%'
        : (item.bytesReceived > 0 ? '...' : '0%');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SizedBox(height: MelodicaSpacing.sm),
        _DownloadProgressBar(
          progress: hasKnownTotal
              ? item.progress
              : (item.bytesReceived > 0 ? 0.25 : 0.0),
        ),
        const SizedBox(height: MelodicaSpacing.xs),
        Row(
          children: <Widget>[
            Text(
              percentageLabel,
              style: MelodicaTypography.timestampLarge.copyWith(
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(width: MelodicaSpacing.sm),
            Expanded(
              child: Text(
                _byteProgressLabel(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MelodicaTypography.timestamp.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ),
            _SecondaryActionChip(
              label: 'Cancel',
              icon: Ionicons.closeOutline,
              onTap: onCancel,
            ),
          ],
        ),
      ],
    );
  }

  /// Builds the filename preview with Discard and Review & Save actions.
  Widget _buildReadyToSaveSection(MelodicaColors colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SizedBox(height: MelodicaSpacing.sm),
        Text(
          item.suggestedFileName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: MelodicaTypography.bodySmall.copyWith(
            color: colors.textMuted,
          ),
        ),
        const SizedBox(height: MelodicaSpacing.sm),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: <Widget>[
            _SecondaryActionChip(
              label: 'Discard',
              icon: Ionicons.trashOutline,
              onTap: onDismiss,
            ),
            const SizedBox(width: MelodicaSpacing.sm),
            PressableScale(
              semanticLabel:
                  'Review & Save ${item.title ?? item.suggestedFileName}',
              onTap: onReviewAndSave,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: MelodicaSpacing.md,
                  vertical: MelodicaSpacing.xs + 2,
                ),
                decoration: BoxDecoration(
                  color: colors.accent,
                  borderRadius: MelodicaRadii.pillRadius,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      Ionicons.sparklesOutline,
                      size: 14,
                      color: colors.onAccent,
                    ),
                    const SizedBox(width: MelodicaSpacing.xs),
                    Text(
                      'Review & Save',
                      style: MelodicaTypography.labelMedium.copyWith(
                        color: colors.onAccent,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Builds the Dismiss action for completed items.
  Widget _buildSavedSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SizedBox(height: MelodicaSpacing.xs),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: <Widget>[
            _SecondaryActionChip(
              label: 'Dismiss',
              icon: Ionicons.closeOutline,
              onTap: onDismiss,
            ),
          ],
        ),
      ],
    );
  }

  /// Builds Retry and Dismiss actions for cancelled items.
  Widget _buildCancelledSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SizedBox(height: MelodicaSpacing.sm),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: <Widget>[
            _SecondaryActionChip(
              label: 'Retry',
              icon: Ionicons.refreshOutline,
              onTap: onRetry,
            ),
            const SizedBox(width: MelodicaSpacing.sm),
            _SecondaryActionChip(
              label: 'Dismiss',
              icon: Ionicons.closeOutline,
              onTap: onDismiss,
            ),
          ],
        ),
      ],
    );
  }

  /// Builds the error summary callout and Retry/Dismiss actions for failed items.
  Widget _buildFailedSection(MelodicaColors colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SizedBox(height: MelodicaSpacing.sm),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(
            horizontal: MelodicaSpacing.sm + 2,
            vertical: MelodicaSpacing.xs + 2,
          ),
          decoration: BoxDecoration(
            color: colors.error.withValues(alpha: 0.1),
            borderRadius: MelodicaRadii.artwork,
            border: Border.all(
              color: colors.error.withValues(alpha: 0.25),
              width: MelodicaSpacing.hairline,
            ),
          ),
          child: Text(
            item.errorMessage ?? 'Download failed.',
            style: MelodicaTypography.bodySmall.copyWith(
              color: colors.error,
            ),
          ),
        ),
        const SizedBox(height: MelodicaSpacing.sm),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: <Widget>[
            _SecondaryActionChip(
              label: 'Retry',
              icon: Ionicons.refreshOutline,
              onTap: onRetry,
            ),
            const SizedBox(width: MelodicaSpacing.sm),
            _SecondaryActionChip(
              label: 'Dismiss',
              icon: Ionicons.closeOutline,
              onTap: onDismiss,
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final bool isMuted = item.status == DownloadStatus.cancelled;
    final bool isReadyToSave = item.status == DownloadStatus.readyToSave;

    final Widget content = Padding(
      padding: const EdgeInsets.symmetric(
        vertical: MelodicaSpacing.sm + 2,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _buildHeaderRow(colors, isMuted),
          const SizedBox(height: MelodicaSpacing.xxs),
          Text(
            _subtitleText(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: MelodicaTypography.bodySmall.copyWith(
              color: isMuted ? colors.textMuted : colors.textSecondary,
            ),
          ),
          _buildStatusSection(colors),
        ],
      ),
    );

    if (isReadyToSave) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onReviewAndSave,
        child: content,
      );
    }

    return content;
  }
}

/// Hairline-height progress bar for active download items.
class _DownloadProgressBar extends StatelessWidget {
  /// Creates a [_DownloadProgressBar] with normalized [progress].
  const _DownloadProgressBar({required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final double clamped = progress.clamp(0.0, 1.0);

    return ClipRRect(
      borderRadius: MelodicaRadii.pillRadius,
      child: SizedBox(
        height: 4,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            ColoredBox(color: colors.surfaceElevated),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: clamped,
              child: ColoredBox(color: colors.accent),
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact secondary pill action button used for Cancel, Retry, and Dismiss.
class _SecondaryActionChip extends StatelessWidget {
  /// Creates a [_SecondaryActionChip].
  const _SecondaryActionChip({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return PressableScale(
      semanticLabel: label,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: MelodicaSpacing.sm + 2,
          vertical: MelodicaSpacing.xs + 1,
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
            Icon(
              icon,
              size: 13,
              color: colors.textSecondary,
            ),
            const SizedBox(width: MelodicaSpacing.xxs),
            Text(
              label,
              style: MelodicaTypography.labelMedium.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
