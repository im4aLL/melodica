import 'package:flutter/material.dart';

import '../features/downloads/downloads_controller.dart';
import '../features/library/library_controller.dart';
import '../features/player/mock_playback_controller.dart';
import 'shell/melodica_shell.dart';
import 'theme/melodica_theme.dart';

/// Root widget for the Melodica application.
class MelodicaApp extends StatefulWidget {
  /// Creates the root [MelodicaApp].
  ///
  /// Optional [playbackController], [libraryController], and
  /// [downloadsController] can be injected for real platform/database wiring
  /// or testing; otherwise [MelodicaApp] creates and owns a
  /// [MockPlaybackController].
  /// [initialThemeMode] defaults to [ThemeMode.dark].
  const MelodicaApp({
    this.playbackController,
    this.libraryController,
    this.downloadsController,
    this.initialThemeMode = ThemeMode.dark,
    super.key,
  });

  /// Optional external playback controller for testing or state injection.
  final MockPlaybackController? playbackController;

  /// Optional library controller managing runtime permissions, MediaStore sync,
  /// and confirmed device file deletion.
  final LibraryController? libraryController;

  /// Optional live downloads controller backed by SQLite and HTTP staging.
  final DownloadsController? downloadsController;

  /// Initial theme mode before the user selects a different appearance.
  final ThemeMode initialThemeMode;

  @override
  State<MelodicaApp> createState() => _MelodicaAppState();
}

/// Manages active theme mode and playback controller lifecycle.
class _MelodicaAppState extends State<MelodicaApp> {
  late ThemeMode _themeMode;
  late MockPlaybackController _controller;
  late bool _ownsController;

  @override
  void initState() {
    super.initState();
    _themeMode = widget.initialThemeMode;
    _ownsController = widget.playbackController == null;
    _controller = widget.playbackController ?? MockPlaybackController();
  }

  @override
  void didUpdateWidget(covariant MelodicaApp oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.playbackController == oldWidget.playbackController) {
      return;
    }

    if (_ownsController) {
      _controller.dispose();
    }

    _ownsController = widget.playbackController == null;
    _controller = widget.playbackController ?? MockPlaybackController();
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }

    super.dispose();
  }

  /// Updates the active [ThemeMode] immediately across the entire app.
  void _setThemeMode(ThemeMode mode) {
    if (_themeMode == mode) {
      return;
    }

    setState(() {
      _themeMode = mode;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Melodica',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: MelodicaTheme.light(),
      darkTheme: MelodicaTheme.dark(),
      home: MelodicaShell(
        controller: _controller,
        themeMode: _themeMode,
        onThemeModeChanged: _setThemeMode,
        libraryController: widget.libraryController,
        downloadsController: widget.downloadsController,
      ),
    );
  }
}
