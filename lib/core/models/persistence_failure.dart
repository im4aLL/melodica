import 'package:flutter/foundation.dart';

/// Describes a recoverable local SQLite persistence failure (playlist CRUD,
/// favorite toggle, or play-history write) for UI error reporting.
@immutable
class PersistenceFailure {
  /// Creates a [PersistenceFailure].
  const PersistenceFailure({
    required this.operation,
    required this.message,
    required this.cause,
  });

  /// Short machine-friendly description of the failed operation.
  final String operation;

  /// Human-readable message suitable for snackbar feedback.
  final String message;

  /// Underlying exception thrown by SQLite or the repository.
  final Object cause;
}
