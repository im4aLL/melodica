import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:melodica/core/models/download_item.dart';
import 'package:melodica/features/downloads/download_staging_store.dart';
import 'package:path/path.dart' as p;

/// Creates a [DownloadStagingStore] whose staging directory is [directory].
DownloadStagingStore createStagingStore(Directory directory) {
  return DownloadStagingStore(
    stagingDirectoryResolver: () async => directory,
  );
}

/// Writes [bytesLength] filler bytes to [name] inside [directory] and returns
/// the created file path.
Future<String> createStagingFile(
  Directory directory,
  String name, {
  int bytesLength = 1024,
  int fill = 7,
}) async {
  if (!directory.existsSync()) {
    await directory.create(recursive: true);
  }

  final File file = File(p.join(directory.path, name));
  await file.writeAsBytes(
    List<int>.filled(bytesLength, fill),
    flush: true,
  );
  return file.path;
}

/// Returns the regular files directly inside [directory].
///
/// A missing or deleted directory yields an empty list so tests can assert that
/// nothing was staged without pre-creating the staging folder.
List<File> stagingFilesIn(Directory directory) {
  if (!directory.existsSync()) {
    return <File>[];
  }

  return directory.listSync().whereType<File>().toList(growable: false);
}

/// Returns the download item matching [id], or `null` when absent.
DownloadItem? findDownloadItem(List<DownloadItem> items, String id) {
  for (final DownloadItem item in items) {
    if (item.id == id) {
      return item;
    }
  }

  return null;
}

/// Repeatedly evaluates [condition] until it returns `true`, throwing a
/// [StateError] once [timeout] elapses.
///
/// The timers here are real timers, so this helper must run outside `FakeAsync`
/// (inside a plain `test` body or [WidgetTester.runAsync]).
Future<void> waitUntil(
  FutureOr<bool> Function() condition, {
  Duration timeout = const Duration(seconds: 10),
  Duration interval = const Duration(milliseconds: 5),
  String? reason,
}) async {
  final Stopwatch stopwatch = Stopwatch()..start();

  while (stopwatch.elapsed < timeout) {
    if (await condition()) {
      return;
    }

    await Future<void>.delayed(interval);
  }

  throw StateError(
    'Condition ${reason ?? '(unnamed)'} was not satisfied within '
    '${timeout.inMilliseconds} ms.',
  );
}

/// Alternates [WidgetTester.pump] and a real event-loop turn until [condition]
/// holds, throwing a [StateError] once [timeout] elapses.
///
/// Real I/O such as SQLite and filesystem work only advances inside
/// [WidgetTester.runAsync], while widget rebuilds and FakeAsync microtasks need
/// a pump, so both are interleaved until the state is observable. The deadline
/// is measured with a [Stopwatch] so a loaded machine reports the budget that
/// was exhausted instead of failing on an arbitrary pump count.
Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 10),
  Duration turn = const Duration(milliseconds: 5),
}) async {
  final Stopwatch stopwatch = Stopwatch()..start();
  int attempts = 0;

  while (stopwatch.elapsed < timeout) {
    if (condition()) {
      return;
    }

    attempts += 1;
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(turn));
  }

  if (condition()) {
    return;
  }

  throw StateError(
    'Widget state was not observable within '
    '${timeout.inMilliseconds} ms ($attempts pump attempts).',
  );
}
