import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'database_migration.dart';
import 'melodica_schema.dart';

/// Owns the lifecycle, connection configuration, and schema migrations for
/// Melodica's local SQLite database.
class MelodicaDatabase {
  /// Creates a [MelodicaDatabase].
  ///
  /// When [databasePath] is omitted, [open] resolves an app-private path inside
  /// the application support directory so the database file never pollutes
  /// user-visible music directories (such as `On My iPhone -> Melodica` on
  /// future iOS builds).
  ///
  /// Custom [databaseFactory] and [migrations] may be injected for FFI-backed
  /// unit tests and migration verification.
  MelodicaDatabase({
    this._databaseFactory,
    this._databasePath,
    List<DatabaseMigration>? migrations,
  }) : _migrationRunner = MelodicaMigrationRunner(
          migrations ?? MelodicaSchema.migrations,
        );

  final DatabaseFactory? _databaseFactory;
  final String? _databasePath;
  final MelodicaMigrationRunner _migrationRunner;

  Database? _database;
  Future<Database>? _openingFuture;

  /// Whether a live SQLite connection is currently open.
  bool get isOpen => _database != null && _database!.isOpen;

  /// Target schema version configured for this database instance.
  int get schemaVersion => _migrationRunner.latestVersion;

  /// Opens the SQLite database (or returns the existing open connection),
  /// enabling foreign-key enforcement and applying any pending migrations.
  Future<Database> open() async {
    final Database? existing = _database;

    if (existing != null && existing.isOpen) {
      return existing;
    }

    final Future<Database>? inFlight = _openingFuture;

    if (inFlight != null) {
      return inFlight;
    }

    final Future<Database> opening = _openInternal();
    _openingFuture = opening;

    try {
      final Database db = await opening;
      _database = db;
      return db;
    } finally {
      _openingFuture = null;
    }
  }

  /// Closes the active SQLite connection if open.
  Future<void> close() async {
    final Future<Database>? inFlight = _openingFuture;

    if (inFlight != null) {
      await inFlight;
    }

    final Database? db = _database;
    _database = null;

    if (db != null && db.isOpen) {
      await db.close();
    }
  }

  /// Resolves the default app-private SQLite file path inside the platform
  /// application support directory.
  static Future<String> resolveDefaultDatabasePath() async {
    final Directory supportDirectory = await getApplicationSupportDirectory();

    if (!supportDirectory.existsSync()) {
      await supportDirectory.create(recursive: true);
    }

    return p.join(supportDirectory.path, MelodicaSchema.defaultDatabaseFileName);
  }

  /// Performs the underlying `openDatabase` call with foreign keys enabled.
  Future<Database> _openInternal() async {
    final String resolvedPath =
        _databasePath ?? await resolveDefaultDatabasePath();
    final DatabaseFactory factory = _databaseFactory ?? databaseFactory;

    return factory.openDatabase(
      resolvedPath,
      options: OpenDatabaseOptions(
        version: _migrationRunner.latestVersion,
        singleInstance: false,
        onConfigure: _configureConnection,
        onCreate: _migrationRunner.onCreate,
        onUpgrade: _migrationRunner.onUpgrade,
      ),
    );
  }

  /// Enables SQLite foreign key constraint enforcement on every connection.
  static Future<void> _configureConnection(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON');
  }
}
