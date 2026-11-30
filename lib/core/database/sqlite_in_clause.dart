import 'package:sqflite/sqflite.dart';

/// Executes parameterized `WHERE <column> IN (...)` queries and deletes in
/// bounded chunks so large libraries never exceed SQLite's host-parameter limit
/// (`SQLITE_MAX_VARIABLE_NUMBER`, which is `999` on older SQLite builds).
abstract final class SqliteInClause {
  /// Maximum number of bound IDs per prepared SQL statement.
  static const int defaultBatchSize = 500;

  /// Splits [values] into contiguous non-empty sublists of at most [batchSize]
  /// elements.
  ///
  /// Throws an [ArgumentError] if [batchSize] is less than `1`.
  static List<List<T>> chunk<T>(
    List<T> values, {
    int batchSize = defaultBatchSize,
  }) {
    if (batchSize < 1) {
      throw ArgumentError.value(
        batchSize,
        'batchSize',
        'Batch size must be at least 1.',
      );
    }

    if (values.isEmpty) {
      return const <List<Never>>[];
    }

    final List<List<T>> batches = <List<T>>[];

    for (int start = 0; start < values.length; start += batchSize) {
      final int end =
          start + batchSize < values.length ? start + batchSize : values.length;
      batches.add(values.sublist(start, end));
    }

    return batches;
  }

  /// Queries [table] for rows whose [column] matches any unique value in [ids],
  /// executing in chunks of [batchSize] and concatenating the resulting rows.
  static Future<List<Map<String, Object?>>> queryRows(
    DatabaseExecutor executor, {
    required String table,
    required String column,
    required Iterable<String> ids,
    List<String>? columns,
    String? orderBy,
    int batchSize = defaultBatchSize,
  }) async {
    final List<String> uniqueIds = ids.toSet().toList(growable: false);

    if (uniqueIds.isEmpty) {
      return const <Map<String, Object?>>[];
    }

    final List<List<String>> batches = chunk(uniqueIds, batchSize: batchSize);
    final List<Map<String, Object?>> combined = <Map<String, Object?>>[];

    for (final List<String> batch in batches) {
      final String placeholders =
          List<String>.filled(batch.length, '?').join(', ');
      final List<Map<String, Object?>> rows = await executor.query(
        table,
        columns: columns,
        where: '$column IN ($placeholders)',
        whereArgs: batch,
        orderBy: orderBy,
      );
      combined.addAll(rows);
    }

    return combined;
  }

  /// Deletes rows from [table] whose [column] matches any unique value in [ids]
  /// atomically inside a single transaction, chunked by [batchSize].
  static Future<int> deleteRows(
    Database db, {
    required String table,
    required String column,
    required Iterable<String> ids,
    int batchSize = defaultBatchSize,
  }) async {
    final List<String> uniqueIds = ids.toSet().toList(growable: false);

    if (uniqueIds.isEmpty) {
      return 0;
    }

    final List<List<String>> batches = chunk(uniqueIds, batchSize: batchSize);

    return db.transaction((Transaction txn) async {
      int totalDeleted = 0;

      for (final List<String> batch in batches) {
        final String placeholders =
            List<String>.filled(batch.length, '?').join(', ');
        totalDeleted += await txn.delete(
          table,
          where: '$column IN ($placeholders)',
          whereArgs: batch,
        );
      }

      return totalDeleted;
    });
  }
}
