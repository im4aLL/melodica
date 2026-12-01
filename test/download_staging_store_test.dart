import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:melodica/features/downloads/download_staging_store.dart';
import 'package:path/path.dart' as p;

import 'support/downloads_test_support.dart';

void main() {
  late Directory tempRoot;
  late Directory stagingDirectory;
  late DownloadStagingStore store;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('melodica_staging_test_');
    stagingDirectory = Directory(
      p.join(tempRoot.path, 'nested', 'download_staging'),
    );
    store = DownloadStagingStore(
      stagingDirectoryResolver: () async => stagingDirectory,
    );
  });

  tearDown(() async {
    if (tempRoot.existsSync()) {
      await tempRoot.delete(recursive: true);
    }
  });

  group('ensureStagingDirectory', () {
    test('creates nested directories and is idempotent', () async {
      expect(stagingDirectory.existsSync(), isFalse);

      final Directory created = await store.ensureStagingDirectory();
      expect(created.path, stagingDirectory.path);
      expect(created.existsSync(), isTrue);
      expect(Directory(p.join(tempRoot.path, 'nested')).existsSync(), isTrue);

      final Directory again = await store.ensureStagingDirectory();
      expect(again.path, stagingDirectory.path);
      expect(await again.list().toList(), isEmpty);
    });
  });

  group('stagingPathFor', () {
    test('sanitizes unsafe ids and normalizes extensions', () async {
      final String mp3 = await store.stagingPathFor(
        downloadId: 'dl 1/unsafe?:id',
        extension: 'MP3',
      );
      expect(p.dirname(mp3), stagingDirectory.path);
      expect(p.basename(mp3), 'dl_1_unsafe__id.mp3');

      final String flac = await store.stagingPathFor(
        downloadId: 'dl_2',
        extension: '.FLAC',
      );
      expect(p.basename(flac), 'dl_2.flac');
    });

    test('falls back to a generic audio extension for invalid extensions', () async {
      final String punctuation = await store.stagingPathFor(
        downloadId: 'dl_3',
        extension: '!',
      );
      expect(p.basename(punctuation), 'dl_3.audio');

      final String empty = await store.stagingPathFor(
        downloadId: 'dl_4',
        extension: '',
      );
      expect(p.basename(empty), 'dl_4.audio');

      final String trailingSpace = await store.stagingPathFor(
        downloadId: 'dl_5',
        extension: '.M4A ',
      );
      expect(p.basename(trailingSpace), 'dl_5.m4a');
    });

    test('is stable across repeated calls', () async {
      final String first = await store.stagingPathFor(
        downloadId: 'dl_9',
        extension: '.wav',
      );
      final String second = await store.stagingPathFor(
        downloadId: 'dl_9',
        extension: '.wav',
      );

      expect(second, first);
      expect(File(first).existsSync(), isFalse);
    });
  });

  group('exists', () {
    test('reports false for null, empty, and missing paths', () async {
      expect(await store.exists(null), isFalse);
      expect(await store.exists(''), isFalse);
      expect(await store.exists('   '), isFalse);
      expect(
        await store.exists(p.join(stagingDirectory.path, 'missing.mp3')),
        isFalse,
      );
    });

    test('reports true for an existing staging file', () async {
      final String path = await store.stagingPathFor(
        downloadId: 'dl_exists',
        extension: '.mp3',
      );
      await File(path).writeAsBytes(<int>[1, 2, 3]);

      expect(await store.exists(path), isTrue);
    });
  });

  group('deleteStagingFile', () {
    test('deletes existing files idempotently and ignores missing entries', () async {
      final String path = await store.stagingPathFor(
        downloadId: 'dl_delete',
        extension: '.mp3',
      );
      await File(path).writeAsBytes(<int>[1, 2, 3]);

      await store.deleteStagingFile(path);
      expect(File(path).existsSync(), isFalse);

      await store.deleteStagingFile(path);
      await store.deleteStagingFile(null);
      await store.deleteStagingFile('');
      await store.deleteStagingFile(
        p.join(stagingDirectory.path, 'never_created.mp3'),
      );

      expect(stagingDirectory.listSync(), isEmpty);
    });
  });

  group('deleteStagingFiles', () {
    test('cleans a mixed list of present and absent paths', () async {
      final String first = await store.stagingPathFor(
        downloadId: 'dl_a',
        extension: '.mp3',
      );
      final String second = await store.stagingPathFor(
        downloadId: 'dl_b',
        extension: '.ogg',
      );
      await File(first).writeAsBytes(<int>[1]);
      await File(second).writeAsBytes(<int>[2]);

      await store.deleteStagingFiles(<String?>[
        first,
        null,
        '',
        second,
        p.join(stagingDirectory.path, 'gone.flac'),
      ]);

      expect(File(first).existsSync(), isFalse);
      expect(File(second).existsSync(), isFalse);
      expect(stagingDirectory.listSync(), isEmpty);
    });
  });

  group('deleteOrphanedFiles', () {
    test('deletes unreferenced files and keeps referenced ones', () async {
      final String keep = await createStagingFile(stagingDirectory, 'keep.mp3');
      final String orphan = await createStagingFile(
        stagingDirectory,
        'orphan.mp3',
      );

      final int deleted = await store.deleteOrphanedFiles(<String>{
        p.join(stagingDirectory.path, '.', 'keep.mp3'),
      });

      expect(deleted, 1);
      expect(File(keep).existsSync(), isTrue);
      expect(File(orphan).existsSync(), isFalse);
    });

    test('skips subdirectories and symbolic links', () async {
      final Directory nested = Directory(
        p.join(stagingDirectory.path, 'nested'),
      );
      await nested.create(recursive: true);
      final File nestedFile = File(p.join(nested.path, 'inside.mp3'));
      await nestedFile.writeAsBytes(<int>[1, 2, 3]);

      final String target = await createStagingFile(tempRoot, 'target.mp3');
      final Link link = Link(p.join(stagingDirectory.path, 'linked.mp3'));
      await link.create(target);

      final int deleted = await store.deleteOrphanedFiles(<String>{});

      expect(deleted, 0);
      expect(nestedFile.existsSync(), isTrue);
      expect(link.existsSync(), isTrue);
      expect(File(target).existsSync(), isTrue);
    });

    test('is a no-op on a missing or empty staging directory', () async {
      expect(stagingDirectory.existsSync(), isFalse);

      expect(await store.deleteOrphanedFiles(<String>{}), 0);
      expect(stagingDirectory.existsSync(), isTrue);
      expect(stagingDirectory.listSync(), isEmpty);

      expect(await store.deleteOrphanedFiles(<String>{}), 0);
      expect(stagingDirectory.listSync(), isEmpty);
    });

    test('ignores blank referenced paths', () async {
      final String orphan = await createStagingFile(
        stagingDirectory,
        'blank_ref.mp3',
      );

      final int deleted = await store.deleteOrphanedFiles(<String>{
        '',
        '   ',
      });

      expect(deleted, 1);
      expect(File(orphan).existsSync(), isFalse);
    });
  });
}
