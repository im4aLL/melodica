import 'package:melodica/core/database/download_repository.dart';
import 'package:melodica/core/models/download_item.dart';

/// Identifies a [DownloadRepository] operation whose failure a
/// [FailingDownloadRepository] can inject.
enum DownloadRepositoryOperation {
  /// Loading the persisted download history.
  getAllDownloads,

  /// Inserting or updating a full download row.
  upsertDownload,

  /// Updating live byte progress for a row.
  updateProgress,

  /// Deleting one row.
  deleteDownload,

  /// Deleting every download row.
  clearAllDownloads,
}

/// Exception thrown by [FailingDownloadRepository] when an injected failure
/// fires for a tracked operation.
class InjectedRepositoryFailure implements Exception {
  /// Creates an [InjectedRepositoryFailure] for [operation].
  const InjectedRepositoryFailure(this.operation);

  /// Operation that was configured to fail.
  final DownloadRepositoryOperation operation;

  @override
  String toString() => 'InjectedRepositoryFailure(${operation.name})';
}

/// One pending failure injection rule.
class _FailureRule {
  /// Creates a rule failing [operation] [remaining] times.
  _FailureRule({
    required this.operation,
    required this.remaining,
    this.itemMatches,
  });

  /// Operation that fails while this rule has [remaining] invocations left.
  final DownloadRepositoryOperation operation;

  /// Remaining invocations that should still fail.
  int remaining;

  /// Optional predicate restricting the rule to matching persisted items.
  final bool Function(DownloadItem item)? itemMatches;
}

/// [DownloadRepository] fake that records invocations and injects failures for
/// selected operations while delegating real persistence to SQLite.
class FailingDownloadRepository extends DownloadRepository {
  /// Creates a [FailingDownloadRepository] over the real [database] handle.
  FailingDownloadRepository(super.database);

  final List<_FailureRule> _rules = <_FailureRule>[];
  final List<DownloadRepositoryOperation> _invocations =
      <DownloadRepositoryOperation>[];

  /// Operations invoked so far, in call order.
  List<DownloadRepositoryOperation> get invocations =>
      List<DownloadRepositoryOperation>.unmodifiable(_invocations);

  /// Number of recorded invocations of [operation].
  int invocationsOf(DownloadRepositoryOperation operation) {
    return _invocations
        .where((DownloadRepositoryOperation recorded) => recorded == operation)
        .length;
  }

  /// Fails the next [times] invocations of [operation].
  ///
  /// When [itemMatches] is provided, only item writes carrying a matching
  /// [DownloadItem] fail, so a test can fail one specific transition such as
  /// the `readyToSave` completion upsert.
  void failNext(
    DownloadRepositoryOperation operation, {
    int times = 1,
    bool Function(DownloadItem item)? itemMatches,
  }) {
    _rules.add(
      _FailureRule(
        operation: operation,
        remaining: times,
        itemMatches: itemMatches,
      ),
    );
  }

  @override
  Future<List<DownloadItem>> getAllDownloads() {
    _record(DownloadRepositoryOperation.getAllDownloads);
    return super.getAllDownloads();
  }

  @override
  Future<void> upsertDownload(DownloadItem item) {
    _record(DownloadRepositoryOperation.upsertDownload, item);
    return super.upsertDownload(item);
  }

  @override
  Future<bool> updateProgress(
    String id, {
    required double progress,
    required int bytesReceived,
    int? totalBytes,
  }) {
    _record(DownloadRepositoryOperation.updateProgress);
    return super.updateProgress(
      id,
      progress: progress,
      bytesReceived: bytesReceived,
      totalBytes: totalBytes,
    );
  }

  @override
  Future<bool> deleteDownload(String id) {
    _record(DownloadRepositoryOperation.deleteDownload);
    return super.deleteDownload(id);
  }

  @override
  Future<int> clearAllDownloads() {
    _record(DownloadRepositoryOperation.clearAllDownloads);
    return super.clearAllDownloads();
  }

  /// Records [operation] and throws when an injected rule matches.
  void _record(DownloadRepositoryOperation operation, [DownloadItem? item]) {
    _invocations.add(operation);

    for (final _FailureRule rule in _rules) {
      if (rule.operation != operation || rule.remaining <= 0) {
        continue;
      }

      final bool Function(DownloadItem item)? matches = rule.itemMatches;

      if (matches != null && (item == null || !matches(item))) {
        continue;
      }

      rule.remaining -= 1;
      throw InjectedRepositoryFailure(operation);
    }
  }
}
