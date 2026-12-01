import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ionicons/ionicons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/shell/melodica_shell_scope.dart';
import '../../app/theme/melodica_colors.dart';
import '../../app/theme/melodica_radii.dart';
import '../../app/theme/melodica_spacing.dart';
import '../../app/theme/melodica_typography.dart';
import '../../core/models/track.dart';
import '../../core/platform/media_storage/media_storage_models.dart';
import '../../core/widgets/editorial_header.dart';
import '../../core/widgets/pressable_scale.dart';
import '../library/library_controller.dart';
import '../library/library_models.dart';
import '../library/library_sync_service.dart';
import '../library/widgets/library_feedback.dart';
import '../player/mock_playback_controller.dart';
import 'widgets/theme_mode_selector.dart';

/// Minimal, purposeful Settings screen for Melodica v1.
///
/// Hosts live Dark / Light / System appearance switching, local library folder
/// information and manual rescan, and app version & Android Auto sideloading
/// setup instructions.
class SettingsScreen extends StatefulWidget {
  /// Creates a [SettingsScreen].
  const SettingsScreen({
    required this.controller,
    this.libraryController,
    this.themeModeOverride,
    this.onThemeModeChangedOverride,
    this.onLaunchUrlOverride,
    super.key,
  });

  /// Shared playback and library controller supplying live track counts.
  final MockPlaybackController controller;

  /// Optional library controller for real MediaStore rescanning.
  final LibraryController? libraryController;

  /// Optional theme mode override when mounted outside [MelodicaShellScope].
  final ThemeMode? themeModeOverride;

  /// Optional theme change callback when mounted outside [MelodicaShellScope].
  final ValueChanged<ThemeMode>? onThemeModeChangedOverride;

  /// Optional URL launcher override for tests.
  final Future<bool> Function(Uri uri)? onLaunchUrlOverride;

  /// Watched local storage directory displayed in the Library section.
  static const String watchedFolderPath = 'Music/Melodica/';

  /// Current v1 application version matching `pubspec.yaml`.
  static const String appVersion = '1.0.0';

  /// Official Melodica project website URL.
  static const String websiteUrl = 'https://melodica.habibhadi.com';

  /// Official Melodica GitHub repository URL.
  static const String githubUrl = 'https://github.com/im4aLL/melodica';

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

/// Manages local rescan confirmation state for [SettingsScreen].
class _SettingsScreenState extends State<SettingsScreen> {
  bool _hasRescannedRecently = false;

  /// Triggers a MediaStore rescan when [libraryController] is wired, or
  /// surfaces rescan confirmation for standalone in-memory test harnesses.
  Future<void> _handleRescanLibrary(
    int trackCount,
    LibraryController? libraryController,
  ) async {
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);

    if (libraryController == null) {
      setState(() {
        _hasRescannedRecently = true;
      });

      final String trackWord = trackCount == 1 ? 'track' : 'tracks';
      showFloatingLibrarySnackBar(
        messenger,
        'Scanned ${SettingsScreen.watchedFolderPath} - $trackCount local $trackWord',
      );
      return;
    }

    final LibrarySyncResult? result = await libraryController.rescanLibrary();

    if (!mounted) {
      return;
    }

    if (result == null) {
      if (libraryController.permissionStatus != MediaPermissionStatus.granted) {
        showFloatingLibrarySnackBar(
          messenger,
          'Grant audio permission to scan ${SettingsScreen.watchedFolderPath}',
        );
      } else if (libraryController.lastError != null) {
        showFloatingLibrarySnackBar(
          messenger,
          'Could not scan ${SettingsScreen.watchedFolderPath}',
        );
      }
      return;
    }

    setState(() {
      _hasRescannedRecently = true;
    });

    final String trackWord = result.totalCount == 1 ? 'track' : 'tracks';
    showFloatingLibrarySnackBar(
      messenger,
      'Scanned ${SettingsScreen.watchedFolderPath} - ${result.totalCount} local $trackWord',
    );
  }

  /// Opens an external [url] in the system browser, showing feedback if
  /// launching fails.
  Future<void> _handleOpenUrl(String url) async {
    final Uri uri = Uri.parse(url);
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
    bool launched = false;

    try {
      if (widget.onLaunchUrlOverride != null) {
        launched = await widget.onLaunchUrlOverride!(uri);
      } else {
        launched = await launchUrl(
          uri,
          mode: LaunchMode.externalApplication,
        );
      }
    } on PlatformException {
      launched = false;
    }

    if (!mounted || launched) {
      return;
    }

    showFloatingLibrarySnackBar(
      messenger,
      'Could not open $url',
    );
  }

  /// Returns a concise status subtitle for [themeMode].
  String _themeModeCaption(BuildContext context, ThemeMode themeMode) {
    return switch (themeMode) {
      ThemeMode.dark => 'Obsidian charcoal palette active',
      ThemeMode.light => 'Crisp off-white palette active',
      ThemeMode.system =>
        MediaQuery.platformBrightnessOf(context) == Brightness.dark
            ? 'Following device appearance (Dark)'
            : 'Following device appearance (Light)',
    };
  }

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final MelodicaShellScope? shellScope = MelodicaShellScope.maybeOf(context);
    final LibraryController? activeLibraryController =
        widget.libraryController ?? shellScope?.libraryController;
    final ThemeMode activeThemeMode =
        widget.themeModeOverride ?? shellScope?.themeMode ?? ThemeMode.dark;
    final ValueChanged<ThemeMode> onThemeModeChanged =
        widget.onThemeModeChangedOverride ??
            shellScope?.onThemeModeChanged ??
            (_) {};
    final double bottomInset = MelodicaShellScope.bottomInsetOf(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: Column(
        children: <Widget>[
          EditorialHeader(
            title: 'Settings',
            subtitle: 'Appearance, library & car setup',
            compact: true,
            leading: PressableScale(
              semanticLabel: 'Back to Library',
              onTap: () => Navigator.of(context).pop(),
              child: Padding(
                padding: const EdgeInsets.all(MelodicaSpacing.xs),
                child: Icon(
                  Ionicons.arrowBack,
                  color: colors.textPrimary,
                ),
              ),
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: activeLibraryController == null
                  ? widget.controller
                  : Listenable.merge(<Listenable>[
                      widget.controller,
                      activeLibraryController,
                    ]),
              builder: (BuildContext context, Widget? child) {
                final bool isSyncing =
                    activeLibraryController?.isSyncing ?? false;
                final List<Track> tracks = widget.controller.tracks;
                final int artistCount =
                    LibraryCatalog.groupArtists(tracks).length;
                final int albumCount =
                    LibraryCatalog.groupAlbums(tracks).length;
                final String trackWord =
                    tracks.length == 1 ? 'track' : 'tracks';
                final String artistWord =
                    artistCount == 1 ? 'artist' : 'artists';
                final String albumWord = albumCount == 1 ? 'album' : 'albums';

                return ListView(
                  key: const PageStorageKey<String>('settings_screen_scroll'),
                  padding: EdgeInsets.fromLTRB(
                    MelodicaSpacing.screenHorizontal,
                    MelodicaSpacing.xs,
                    MelodicaSpacing.screenHorizontal,
                    bottomInset,
                  ),
                  children: <Widget>[
                    const _SectionLabel(text: 'APPEARANCE'),
                    const SizedBox(height: MelodicaSpacing.xs),
                    _SettingsGroupCard(
                      child: Padding(
                        padding: const EdgeInsets.all(MelodicaSpacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Icon(
                                  Ionicons.colorPaletteOutline,
                                  size: 20,
                                  color: colors.textPrimary,
                                ),
                                const SizedBox(width: MelodicaSpacing.sm),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        'Theme',
                                        style: MelodicaTypography.titleMedium
                                            .copyWith(
                                          color: colors.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        _themeModeCaption(
                                          context,
                                          activeThemeMode,
                                        ),
                                        style: MelodicaTypography.bodySmall
                                            .copyWith(
                                          color: colors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: MelodicaSpacing.md),
                            ThemeModeSelector(
                              activeMode: activeThemeMode,
                              onSelectMode: onThemeModeChanged,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: MelodicaSpacing.lg),
                    const _SectionLabel(text: 'LIBRARY'),
                    const SizedBox(height: MelodicaSpacing.xs),
                    _SettingsGroupCard(
                      child: Column(
                        children: <Widget>[
                          _SettingsInfoRow(
                            icon: Ionicons.folderOutline,
                            title: 'Watched Folder',
                            subtitle:
                                'Only audio files inside this folder are scanned.',
                            trailingText: SettingsScreen.watchedFolderPath,
                          ),
                          Divider(
                            height: MelodicaSpacing.hairline,
                            color: colors.borderHairline,
                          ),
                          _SettingsInfoRow(
                            icon: Ionicons.musicalNotesOutline,
                            title: 'Local Library',
                            subtitle:
                                '$artistCount $artistWord - $albumCount $albumWord',
                            trailingText: '${tracks.length} $trackWord',
                          ),
                          Divider(
                            height: MelodicaSpacing.hairline,
                            color: colors.borderHairline,
                          ),
                          PressableScale(
                            key: const ValueKey<String>(
                              'settings_rescan_library_row',
                            ),
                            semanticLabel: 'Rescan Library',
                            onTap: isSyncing
                                ? null
                                : () => _handleRescanLibrary(
                                    tracks.length,
                                    activeLibraryController,
                                  ),
                            child: Padding(
                              padding: const EdgeInsets.all(MelodicaSpacing.md),
                              child: Row(
                                children: <Widget>[
                                  Container(
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: colors.surfaceElevated,
                                      borderRadius: MelodicaRadii.artwork,
                                      border: Border.all(
                                        color: colors.borderHairline,
                                        width: MelodicaSpacing.hairline,
                                      ),
                                    ),
                                    child: Icon(
                                      _hasRescannedRecently
                                          ? Ionicons.checkmark
                                          : Ionicons.refresh,
                                      size: 18,
                                      color: _hasRescannedRecently
                                          ? colors.success
                                          : colors.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(width: MelodicaSpacing.sm),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Text(
                                          'Rescan Library',
                                          style: MelodicaTypography.titleMedium
                                              .copyWith(
                                            color: colors.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          isSyncing
                                              ? 'Scanning ${SettingsScreen.watchedFolderPath}...'
                                              : _hasRescannedRecently
                                                  ? 'Up to date with ${SettingsScreen.watchedFolderPath}'
                                                  : 'Detect newly added or removed audio files',
                                          style: MelodicaTypography.bodySmall
                                              .copyWith(
                                            color: colors.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: MelodicaSpacing.xs),
                                  Icon(
                                    Ionicons.chevronForward,
                                    size: 18,
                                    color: colors.textMuted,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: MelodicaSpacing.lg),
                    const _SectionLabel(text: 'ABOUT'),
                    const SizedBox(height: MelodicaSpacing.xs),
                    _SettingsGroupCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Padding(
                            padding: const EdgeInsets.all(MelodicaSpacing.md),
                            child: Row(
                              children: <Widget>[
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: colors.accent,
                                    borderRadius: MelodicaRadii.artwork,
                                  ),
                                  child: Icon(
                                    Ionicons.musicalNotes,
                                    size: 20,
                                    color: colors.onAccent,
                                  ),
                                ),
                                const SizedBox(width: MelodicaSpacing.sm),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        'Melodica',
                                        style: MelodicaTypography.titleMedium
                                            .copyWith(
                                          color: colors.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Local-first personal music player',
                                        style: MelodicaTypography.bodySmall
                                            .copyWith(
                                          color: colors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: MelodicaSpacing.sm,
                                    vertical: MelodicaSpacing.xxs,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.surfaceElevated,
                                    borderRadius: MelodicaRadii.pillRadius,
                                    border: Border.all(
                                      color: colors.borderHairline,
                                      width: MelodicaSpacing.hairline,
                                    ),
                                  ),
                                  child: Text(
                                    'v${SettingsScreen.appVersion}',
                                    style:
                                        MelodicaTypography.labelSmall.copyWith(
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Divider(
                            height: MelodicaSpacing.hairline,
                            color: colors.borderHairline,
                          ),
                          _SettingsLinkRow(
                            rowKey: const ValueKey<String>(
                              'settings_website_row',
                            ),
                            icon: Ionicons.globeOutline,
                            title: 'Website',
                            subtitle: 'melodica.habibhadi.com',
                            onTap: () =>
                                _handleOpenUrl(SettingsScreen.websiteUrl),
                          ),
                          Divider(
                            height: MelodicaSpacing.hairline,
                            color: colors.borderHairline,
                          ),
                          _SettingsLinkRow(
                            rowKey: const ValueKey<String>(
                              'settings_github_row',
                            ),
                            icon: Ionicons.logoGithub,
                            title: 'GitHub',
                            subtitle: 'github.com/im4aLL/melodica',
                            onTap: () =>
                                _handleOpenUrl(SettingsScreen.githubUrl),
                          ),
                          Divider(
                            height: MelodicaSpacing.hairline,
                            color: colors.borderHairline,
                          ),
                          const _AndroidAutoNoteBlock(),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Uppercase section heading above each Settings group card.
class _SectionLabel extends StatelessWidget {
  /// Creates a [_SectionLabel].
  const _SectionLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return Padding(
      padding: const EdgeInsets.only(left: MelodicaSpacing.xxs),
      child: Text(
        text,
        style: MelodicaTypography.labelSmall.copyWith(
          color: colors.textMuted,
        ),
      ),
    );
  }
}

/// Flat hairline-bordered card container grouping related Settings rows.
class _SettingsGroupCard extends StatelessWidget {
  /// Creates a [_SettingsGroupCard].
  const _SettingsGroupCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: MelodicaRadii.card,
        border: Border.all(
          color: colors.borderHairline,
          width: MelodicaSpacing.hairline,
        ),
      ),
      child: child,
    );
  }
}

/// Read-only key/value row inside a Settings card.
class _SettingsInfoRow extends StatelessWidget {
  /// Creates a [_SettingsInfoRow].
  const _SettingsInfoRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.trailingText,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String trailingText;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return Padding(
      padding: const EdgeInsets.all(MelodicaSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: colors.surfaceElevated,
              borderRadius: MelodicaRadii.artwork,
              border: Border.all(
                color: colors.borderHairline,
                width: MelodicaSpacing.hairline,
              ),
            ),
            child: Icon(
              icon,
              size: 18,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(width: MelodicaSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: MelodicaTypography.titleMedium.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: MelodicaTypography.bodySmall.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: MelodicaSpacing.sm),
          Text(
            trailingText,
            style: MelodicaTypography.labelMedium.copyWith(
              color: colors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Interactive external link row inside the About card.
class _SettingsLinkRow extends StatelessWidget {
  /// Creates a [_SettingsLinkRow].
  const _SettingsLinkRow({
    required this.rowKey,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final Key rowKey;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return PressableScale(
      key: rowKey,
      semanticLabel: '$title, $subtitle',
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(MelodicaSpacing.md),
        child: Row(
          children: <Widget>[
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: colors.surfaceElevated,
                borderRadius: MelodicaRadii.artwork,
                border: Border.all(
                  color: colors.borderHairline,
                  width: MelodicaSpacing.hairline,
                ),
              ),
              child: Icon(
                icon,
                size: 18,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(width: MelodicaSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: MelodicaTypography.titleMedium.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: MelodicaTypography.bodySmall.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: MelodicaSpacing.xs),
            Icon(
              Ionicons.openOutline,
              size: 18,
              color: colors.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}

/// Concise setup guide explaining Android Auto "Unknown sources" for sideloaded
/// APKs.
class _AndroidAutoNoteBlock extends StatelessWidget {
  /// Creates an [_AndroidAutoNoteBlock].
  const _AndroidAutoNoteBlock();

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return Padding(
      padding: const EdgeInsets.all(MelodicaSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                Ionicons.carSportOutline,
                size: 18,
                color: colors.textPrimary,
              ),
              const SizedBox(width: MelodicaSpacing.xs),
              Text(
                'Android Auto (Sideloaded APK)',
                style: MelodicaTypography.titleMedium.copyWith(
                  color: colors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: MelodicaSpacing.xs),
          Text(
            'Because Melodica is installed directly as a personal APK rather than from Google Play, enable "Unknown sources" in Android Auto Developer Settings so Melodica appears on your car screen:',
            style: MelodicaTypography.bodySmall.copyWith(
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: MelodicaSpacing.sm),
          const _SetupStepLine(
            step: '1',
            text: 'Open Android Auto settings on your phone.',
          ),
          const SizedBox(height: MelodicaSpacing.xxs),
          const _SetupStepLine(
            step: '2',
            text: 'Tap Version 10 times to unlock Developer Settings.',
          ),
          const SizedBox(height: MelodicaSpacing.xxs),
          const _SetupStepLine(
            step: '3',
            text: 'Open Developer settings and enable "Unknown sources".',
          ),
        ],
      ),
    );
  }
}

/// Numbered step line inside [_AndroidAutoNoteBlock].
class _SetupStepLine extends StatelessWidget {
  /// Creates a [_SetupStepLine].
  const _SetupStepLine({
    required this.step,
    required this.text,
  });

  final String step;
  final String text;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          width: 18,
          child: Text(
            '$step.',
            style: MelodicaTypography.bodySmall.copyWith(
              color: colors.textMuted,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(
          child: Text(
            text,
            style: MelodicaTypography.bodySmall.copyWith(
              color: colors.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}
