import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodica/core/platform/media_storage/android_media_storage_gateway.dart';
import 'package:melodica/core/platform/media_storage/media_storage_models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel(
    'com.melodica.app/media_storage_test',
  );
  late AndroidMediaStorageGateway gateway;
  late List<MethodCall> recordedCalls;

  setUp(() {
    recordedCalls = <MethodCall>[];
    gateway = AndroidMediaStorageGateway(channel: channel);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  void mockHandler(Future<Object?>? Function(MethodCall call) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) {
      recordedCalls.add(call);
      return handler(call);
    });
  }

  group('AndroidMediaStorageGateway', () {
    test('reports Music/Melodica/ as watchedDirectoryLabel', () {
      expect(gateway.watchedDirectoryLabel, 'Music/Melodica/');
    });

    test('maps checkPermissionStatus and requestPermission responses', () async {
      String nextStatus = 'denied';
      mockHandler((MethodCall call) async {
        if (call.method == 'checkPermissionStatus') {
          return nextStatus;
        }
        if (call.method == 'requestPermission') {
          return 'permanentlyDenied';
        }
        return null;
      });

      expect(
        await gateway.checkPermissionStatus(),
        MediaPermissionStatus.denied,
      );
      nextStatus = 'granted';
      expect(
        await gateway.checkPermissionStatus(),
        MediaPermissionStatus.granted,
      );
      expect(
        await gateway.requestPermission(),
        MediaPermissionStatus.permanentlyDenied,
      );
    });

    test('openAppPermissionSettings delegates to platform channel', () async {
      mockHandler((MethodCall call) async => true);

      final bool opened = await gateway.openAppPermissionSettings();

      expect(opened, isTrue);
      expect(recordedCalls.single.method, 'openAppPermissionSettings');
    });

    test(
      'scanWatchedFolder parses supported files and filters out unsupported extensions and paths',
      () async {
        mockHandler((MethodCall call) async {
          return <Map<String, Object?>>[
            <String, Object?>{
              'mediaStoreId': 101,
              'contentUri': 'content://media/external/audio/media/101',
              'filePath': '/storage/emulated/0/Music/Melodica/aurora.mp3',
              'fileName': 'aurora.mp3',
              'relativePath': 'Music/Melodica/',
              'fileSizeBytes': 4096,
              'dateAddedMs': 1700000000000,
              'lastModifiedMs': 1700000001000,
              'mimeType': 'audio/mpeg',
            },
            <String, Object?>{
              'mediaStoreId': 102,
              'contentUri': 'content://media/external/audio/media/102',
              'fileName': 'voice_note.opus',
              'relativePath': 'Music/Melodica/Subfolder/',
              'fileSizeBytes': 2048,
              'dateAddedMs': 1700000002000,
            },
            <String, Object?>{
              'mediaStoreId': 103,
              'contentUri': 'content://media/external/audio/media/103',
              'fileName': 'whatsapp_audio.mp3',
              'relativePath': 'Android/media/com.whatsapp/WhatsApp/Media/',
              'fileSizeBytes': 1024,
              'dateAddedMs': 1700000003000,
            },
            <String, Object?>{
              'mediaStoreId': 104,
              'contentUri': 'content://media/external/audio/media/104',
              'fileName': 'notes.txt',
              'relativePath': 'Music/Melodica/',
              'fileSizeBytes': 512,
              'dateAddedMs': 1700000004000,
            },
          ];
        });

        final List<ScannedAudioFile> files = await gateway.scanWatchedFolder();

        expect(files.length, 2);
        expect(files[0].mediaStoreId, 101);
        expect(files[0].fileName, 'aurora.mp3');
        expect(files[0].fileSizeBytes, 4096);
        expect(files[1].mediaStoreId, 102);
        expect(files[1].fileName, 'voice_note.opus');
      },
    );

    test('deleteFile forwards identifiers and returns false when empty',
        () async {
      mockHandler((MethodCall call) async => true);

      final bool emptyResult = await gateway.deleteFile();
      expect(emptyResult, isFalse);
      expect(recordedCalls, isEmpty);

      final bool deleted = await gateway.deleteFile(
        mediaStoreId: 42,
        contentUri: 'content://media/external/audio/media/42',
      );
      expect(deleted, isTrue);
      expect(recordedCalls.single.method, 'deleteFile');
      expect(
        recordedCalls.single.arguments,
        <String, Object?>{
          'mediaStoreId': 42,
          'contentUri': 'content://media/external/audio/media/42',
          'filePath': null,
        },
      );
    });

    test('scanWatchedFolder handles null and malformed channel items gracefully',
        () async {
      mockHandler((MethodCall call) async => null);
      expect(await gateway.scanWatchedFolder(), isEmpty);

      mockHandler((MethodCall call) async {
        return <Object?>[
          null,
          'not_a_map',
          <String, Object?>{'mediaStoreId': 1}, // missing fileName
          <String, Object?>{
            'mediaStoreId': 2,
            'fileName': '   ',
            'relativePath': 'Music/Melodica/',
          },
          <String, Object?>{
            'mediaStoreId': 3,
            'fileName': 'valid.flac',
            'relativePath': 'Music/Melodica/',
            'fileSizeBytes': 1234.0,
          },
        ];
      });

      final List<ScannedAudioFile> files = await gateway.scanWatchedFolder();
      expect(files.length, 1);
      expect(files.single.mediaStoreId, 3);
      expect(files.single.fileName, 'valid.flac');
      expect(files.single.fileSizeBytes, 1234);
    });

    test('commitStagedFile parses committed metadata and throws on null reply',
        () async {
      mockHandler((MethodCall call) async {
        return <String, Object?>{
          'resolvedFileName': 'track (1).mp3',
          'mediaStoreId': 77,
          'contentUri': 'content://media/external/audio/media/77',
          'filePath': null,
          'fileSizeBytes': 9876,
          'dateAddedMs': 1700000005000,
        };
      });

      final CommittedAudioFile committed = await gateway.commitStagedFile(
        stagingFilePath: '/data/local/tmp/stage.mp3',
        desiredFileName: 'track.mp3',
        mimeType: 'audio/mpeg',
      );

      expect(committed.resolvedFileName, 'track (1).mp3');
      expect(committed.mediaStoreId, 77);
      expect(committed.fileSizeBytes, 9876);
      expect(recordedCalls.single.method, 'commitStagedFile');

      mockHandler((MethodCall call) async => null);
      expect(
        () => gateway.commitStagedFile(
          stagingFilePath: '/data/local/tmp/stage.mp3',
          desiredFileName: 'track.mp3',
        ),
        throwsA(isA<PlatformException>()),
      );
    });

    test('pickLocalAudioFiles parses picked document metadata', () async {
      mockHandler((MethodCall call) async {
        return <Object?>[
          <String, Object?>{
            'uri': 'content://com.android.externalstorage.documents/document/primary%3ADownload%2Fsong.mp3',
            'fileName': 'song.mp3',
            'fileSizeBytes': 4096,
            'mimeType': 'audio/mpeg',
            'isSupported': true,
            'canDeleteSource': true,
          },
          <String, Object?>{
            'uri': 'content://com.google.android.apps.docs.storage/document/acc%3D1%3Bdoc%3D2',
            'fileName': 'notes.txt',
            'fileSizeBytes': 512,
            'mimeType': 'text/plain',
            'isSupported': false,
            'canDeleteSource': false,
          },
          <String, Object?>{
            'uri': '',
            'fileName': 'ignored.mp3',
          },
        ];
      });

      final List<PickedLocalAudioFile> picked =
          await gateway.pickLocalAudioFiles();

      expect(recordedCalls.single.method, 'pickLocalAudioFiles');
      expect(picked.length, 2);
      expect(picked[0].fileName, 'song.mp3');
      expect(picked[0].isSupported, isTrue);
      expect(picked[0].canDeleteSource, isTrue);
      expect(picked[1].fileName, 'notes.txt');
      expect(picked[1].isSupported, isFalse);
      expect(picked[1].canDeleteSource, isFalse);
    });

    test('importPickedAudioFiles sends delete flag and parses summary',
        () async {
      mockHandler((MethodCall call) async {
        return <String, Object?>{
          'importedCount': 2,
          'skippedUnsupportedCount': 1,
          'skippedAlreadyInLibraryCount': 0,
          'failedCount': 0,
          'deletedSourceCount': 1,
          'failedSourceDeleteCount': 1,
          'insufficientStorage': false,
          'importedFiles': <Object?>[
            <String, Object?>{
              'resolvedFileName': 'alpha.mp3',
              'mediaStoreId': 101,
              'contentUri': 'content://media/external/audio/media/101',
              'filePath': null,
              'fileSizeBytes': 2048,
              'dateAddedMs': 1700000010000,
            },
          ],
        };
      });

      final LocalAudioImportResult result =
          await gateway.importPickedAudioFiles(
        sourceUris: const <String>['content://doc/1', 'content://doc/2'],
        deleteSourcesAfterImport: true,
      );

      expect(recordedCalls.single.method, 'importPickedAudioFiles');
      expect(
        recordedCalls.single.arguments,
        <String, Object?>{
          'sourceUris': <String>['content://doc/1', 'content://doc/2'],
          'deleteSourcesAfterImport': true,
        },
      );
      expect(result.importedCount, 2);
      expect(result.skippedUnsupportedCount, 1);
      expect(result.deletedSourceCount, 1);
      expect(result.failedSourceDeleteCount, 1);
      expect(result.importedFiles.single.resolvedFileName, 'alpha.mp3');
    });
  });
}
