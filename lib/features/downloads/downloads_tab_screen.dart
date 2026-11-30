import 'package:flutter/material.dart';

import '../../app/shell/melodica_shell_scope.dart';
import '../../app/theme/melodica_colors.dart';
import '../../app/theme/melodica_radii.dart';
import '../../app/theme/melodica_spacing.dart';
import '../../app/theme/melodica_typography.dart';
import '../../core/fixtures/mock_fixtures.dart';
import '../../core/models/download_item.dart';
import '../../core/widgets/editorial_header.dart';

/// Phase 1 Downloads tab screen previewing mock direct-URL download items.
class DownloadsTabScreen extends StatelessWidget {
  /// Creates a [DownloadsTabScreen].
  const DownloadsTabScreen({super.key});

  /// Maps [status] to a readable label and semantic badge color.
  ({String label, Color color}) _statusPresentation(
    DownloadStatus status,
    MelodicaColors colors,
  ) {
    return switch (status) {
      DownloadStatus.downloading => (label: 'Downloading', color: colors.accent),
      DownloadStatus.readyToSave => (
          label: 'Ready to Save',
          color: colors.warning,
        ),
      DownloadStatus.saved => (label: 'Saved', color: colors.success),
      DownloadStatus.cancelled => (label: 'Cancelled', color: colors.textMuted),
      DownloadStatus.failed => (label: 'Failed', color: colors.error),
    };
  }

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final List<DownloadItem> items = MockFixtures.downloads;
    final double bottomInset = MelodicaShellScope.bottomInsetOf(context);

    return Column(
      children: <Widget>[
        EditorialHeader(
          title: 'Downloads',
          subtitle: '${items.length} recent transfers',
        ),
        Expanded(
          child: ListView.separated(
            key: const PageStorageKey<String>('downloads_tab_scroll'),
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
              final ({String label, Color color}) badge =
                  _statusPresentation(item.status, colors);

              return Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: MelodicaSpacing.sm + 2,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            item.title ?? item.suggestedFileName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: MelodicaTypography.titleMedium.copyWith(
                              color: colors.textPrimary,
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
                    ),
                    const SizedBox(height: MelodicaSpacing.xxs),
                    Text(
                      item.artist ?? item.url,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MelodicaTypography.bodySmall.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
