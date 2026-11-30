import 'package:flutter/material.dart';

import '../features/player/mock_playback_controller.dart';
import 'shell/melodica_shell.dart';
import 'theme/melodica_theme.dart';

/// Root widget for the Melodica application.
class MelodicaApp extends StatefulWidget {
  /// Creates the root [MelodicaApp].
  ///
  /// An optional [playbackController] can be injected for testing; otherwise
  /// [MelodicaApp] creates and owns a [MockPlaybackController].
  const MelodicaApp({
    this.playbackController,
    super.key,
  });

  /// Optional external playback controller for testing or state injection.
  final MockPlaybackController? playbackController;

  @override
  State<MelodicaApp> createState() => _MelodicaAppState();
}

/// Manages active theme mode and dynamic album-art accent synchronization.
class _MelodicaAppState extends State<MelodicaApp> {
  ThemeMode _themeMode = ThemeMode.dark;
  late MockPlaybackController _controller;
  late bool _ownsController;
  late Color _currentAccent;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.playbackController == null;
    _controller = widget.playbackController ?? MockPlaybackController();
    _currentAccent = _controller.currentPalette.primaryAccent;
    _controller.addListener(_handleControllerChanged);
  }

  @override
  void didUpdateWidget(covariant MelodicaApp oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.playbackController == oldWidget.playbackController) {
      return;
    }

    _controller.removeListener(_handleControllerChanged);

    if (_ownsController) {
      _controller.dispose();
    }

    _ownsController = widget.playbackController == null;
    _controller = widget.playbackController ?? MockPlaybackController();
    _currentAccent = _controller.currentPalette.primaryAccent;
    _controller.addListener(_handleControllerChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_handleControllerChanged);

    if (_ownsController) {
      _controller.dispose();
    }

    super.dispose();
  }

  /// Rebuilds [MaterialApp] only when the active track's accent color changes.
  void _handleControllerChanged() {
    final Color nextAccent = _controller.currentPalette.primaryAccent;

    if (nextAccent != _currentAccent) {
      setState(() {
        _currentAccent = nextAccent;
      });
    }
  }

  /// Toggles between dark and light theme modes.
  void _toggleTheme() {
    setState(() {
      _themeMode =
          _themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Melodica',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: MelodicaTheme.light(accentOverride: _currentAccent),
      darkTheme: MelodicaTheme.dark(accentOverride: _currentAccent),
      home: MelodicaShell(
        controller: _controller,
        onToggleTheme: _toggleTheme,
      ),
    );
  }
}
