import 'package:flutter/material.dart';

import '../core/fixtures/mock_fixtures.dart';
import '../core/models/album_palette.dart';
import 'design_system_showcase.dart';
import 'theme/melodica_theme.dart';

/// Root widget for the Melodica application.
class MelodicaApp extends StatefulWidget {
  /// Creates the root [MelodicaApp].
  const MelodicaApp({super.key});

  @override
  State<MelodicaApp> createState() => _MelodicaAppState();
}

/// Manages active theme mode and dynamic album-art palette state.
class _MelodicaAppState extends State<MelodicaApp> {
  ThemeMode _themeMode = ThemeMode.dark;
  AlbumPalette _selectedPalette = MockFixtures.palettes.first;

  /// Toggles between dark and light theme modes.
  void _toggleTheme() {
    setState(() {
      _themeMode =
          _themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    });
  }

  /// Updates the active album-art accent palette.
  void _selectPalette(AlbumPalette palette) {
    setState(() {
      _selectedPalette = palette;
    });
  }

  @override
  Widget build(BuildContext context) {
    final Color accent = _selectedPalette.primaryAccent;

    return MaterialApp(
      title: 'Melodica',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: MelodicaTheme.light(accentOverride: accent),
      darkTheme: MelodicaTheme.dark(accentOverride: accent),
      home: DesignSystemShowcase(
        isDarkMode: _themeMode == ThemeMode.dark,
        onToggleTheme: _toggleTheme,
        selectedPalette: _selectedPalette,
        onSelectPalette: _selectPalette,
      ),
    );
  }
}
