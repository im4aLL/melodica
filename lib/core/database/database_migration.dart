import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

/// Callback that applies schema DDL or data transformations using [executor].
typedef MigrationStep = Future<void> Function(DatabaseExecutor executor);

/// Defines a single versioned SQLite schema migration step.
@immutable
class DatabaseMigration {
  /// Creates an immutable [DatabaseMigration] targeting [version].
  const DatabaseMigration({
    required this.version,
    required this.description,
    required this.migrate,
  });

  /// Positive 1-based target schema version.
  final int version;

  /// Human-readable summary of the schema change.
  final String description;

  /// Asynchronous step that applies this migration inside a transaction.
  final MigrationStep migrate;
}

/// Validates and executes ordered [DatabaseMigration] steps during database
/// creation and version upgrades.
class MelodicaMigrationRunner {
  /// Creates a [MelodicaMigrationRunner] from a contiguous sequence of
  /// [migrations] starting at version `1`.
  ///
  /// Throws an [ArgumentError] if [migrations] is empty or contains gaps or
  /// out-of-order version numbers.
  MelodicaMigrationRunner(List<DatabaseMigration> migrations)
      : _migrations = _validateMigrations(migrations);

  final List<DatabaseMigration> _migrations;

  /// Ordered, unmodifiable list of registered migrations.
  List<DatabaseMigration> get migrations => _migrations;

  /// Highest schema version defined by [migrations].
  int get latestVersion => _migrations.last.version;

  /// Applies all migrations from version `1` through [targetVersion] inside a
  /// single transaction when creating a brand-new database.
  Future<void> onCreate(Database db, int targetVersion) async {
    await _runRange(db, fromExclusive: 0, toInclusive: targetVersion);
  }

  /// Applies all migrations strictly above [oldVersion] up to [newVersion]
  /// inside a single transaction when upgrading an existing database.
  Future<void> onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (newVersion <= oldVersion) {
      return;
    }

    await _runRange(db, fromExclusive: oldVersion, toInclusive: newVersion);
  }

  /// Executes migrations with versions in `(fromExclusive, toInclusive]`
  /// atomically inside a database transaction.
  Future<void> _runRange(
    Database db, {
    required int fromExclusive,
    required int toInclusive,
  }) async {
    if (toInclusive > latestVersion) {
      throw StateError(
        'Requested database version $toInclusive exceeds latest known migration '
        'version $latestVersion.',
      );
    }

    await db.transaction((Transaction txn) async {
      for (final DatabaseMigration step in _migrations) {
        if (step.version > fromExclusive && step.version <= toInclusive) {
          await step.migrate(txn);
        }
      }
    });
  }

  /// Ensures [migrations] is non-empty and strictly contiguous starting at `1`.
  static List<DatabaseMigration> _validateMigrations(
    List<DatabaseMigration> migrations,
  ) {
    if (migrations.isEmpty) {
      throw ArgumentError.value(
        migrations,
        'migrations',
        'At least one DatabaseMigration (version 1) is required.',
      );
    }

    for (int i = 0; i < migrations.length; i++) {
      final int expectedVersion = i + 1;
      final int actualVersion = migrations[i].version;

      if (actualVersion != expectedVersion) {
        throw ArgumentError.value(
          migrations,
          'migrations',
          'Expected contiguous migration version $expectedVersion at index $i, '
              'but found version $actualVersion.',
        );
      }
    }

    return List<DatabaseMigration>.unmodifiable(migrations);
  }
}
