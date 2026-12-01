import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';

import 'melodica_database.dart';
import 'melodica_schema.dart';

/// Persists and hydrates Melodica user settings in SQLite's `app_settings`
/// key-value table.
class AppSettingsRepository {
  /// Creates an [AppSettingsRepository] backed by [_database].
  const AppSettingsRepository(this._database, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  /// Storage key for the active [ThemeMode] preference.
  static const String themeModeKey = 'theme_mode';

  final MelodicaDatabase _database;
  final DateTime Function() _clock;

  /// Loads the persisted [ThemeMode], defaulting to [ThemeMode.dark] when unset
  /// or unrecognized.
  Future<ThemeMode> loadThemeMode() async {
    final Database db = await _database.open();
    final List<Map<String, Object?>> rows = await db.query(
      MelodicaSchema.appSettingsTable,
      columns: const <String>['value'],
      where: 'key = ?',
      whereArgs: const <Object>[themeModeKey],
      limit: 1,
    );

    if (rows.isEmpty) {
      return ThemeMode.dark;
    }

    return decodeThemeMode(rows.first['value'] as String?);
  }

  /// Persists [mode] under [themeModeKey] so subsequent cold starts hydrate
  /// immediately without a theme flash.
  Future<void> saveThemeMode(ThemeMode mode) async {
    final Database db = await _database.open();

    await db.insert(
      MelodicaSchema.appSettingsTable,
      <String, Object?>{
        'key': themeModeKey,
        'value': encodeThemeMode(mode),
        'updated_at': _clock().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Encodes [mode] into its canonical persisted string value.
  static String encodeThemeMode(ThemeMode mode) {
    return switch (mode) {
      ThemeMode.dark => 'dark',
      ThemeMode.light => 'light',
      ThemeMode.system => 'system',
    };
  }

  /// Decodes a persisted [rawValue] into a [ThemeMode], falling back to
  /// [ThemeMode.dark] for null or unrecognized values.
  static ThemeMode decodeThemeMode(String? rawValue) {
    return switch (rawValue?.trim().toLowerCase()) {
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.dark,
    };
  }
}
