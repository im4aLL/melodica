import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodica/core/platform/downloads/android_download_notification_service.dart';

/// Repository-relative path of the Kotlin counterparty of the Dart channel.
const String _kotlinHandlerPath =
    'android/app/src/main/kotlin/com/melodica/app/DownloadNotificationHandler.kt';

/// Repository-relative path of the engine-scoped notification plugin.
const String _kotlinPluginPath =
    'android/app/src/main/kotlin/com/melodica/app/DownloadNotificationPlugin.kt';

/// Repository-relative path of the download foreground service.
const String _kotlinServicePath =
    'android/app/src/main/kotlin/com/melodica/app/DownloadForegroundService.kt';

/// Repository-relative path of the activity that registers the plugin.
const String _mainActivityPath =
    'android/app/src/main/kotlin/com/melodica/app/MainActivity.kt';

/// Repository-relative path of the Android application manifest.
const String _manifestPath = 'android/app/src/main/AndroidManifest.xml';

/// Reads the repository-relative [relativePath] source file, failing with a
/// clear message when it is absent.
String _readSource(String relativePath) {
  final File file = File(relativePath);

  if (!file.existsSync()) {
    fail(
      'Expected the Android source at "$relativePath" '
      '(working directory: ${Directory.current.path}).',
    );
  }

  return file.readAsStringSync();
}

/// Reads the Kotlin channel handler source.
String _readKotlinHandler() => _readSource(_kotlinHandlerPath);

/// Parses the quoted value of the Kotlin `const val [constantName]`.
///
/// Accepts both `const val NAME = "value"` and the explicitly typed
/// `const val NAME: String = "value"` forms that Kotlin allows.
String _kotlinStringConstant(String source, String constantName) {
  final RegExpMatch? match = RegExp(
    'const val $constantName(:\\s*String)?\\s*=\\s*"([^"]+)"',
  ).firstMatch(source);

  if (match == null) {
    fail(
      'Expected the Kotlin source to declare `const val $constantName = '
      '"value"` or `const val $constantName: String = "value"`',
    );
  }

  return match.group(2)!;
}

/// Parses the integer value of the Kotlin `const val [constantName]`.
///
/// Accepts `const val NAME = 1`, `const val NAME: Int = 1`,
/// `const val NAME: Long = 60_000L`, and grouped literals such as `1_500`.
/// Kotlin digit separators and an optional `Long` suffix are stripped before
/// parsing so `60_000L` yields `60000` instead of a truncated `60`.
int _kotlinIntConstant(String source, String constantName) {
  final RegExpMatch? match = RegExp(
    'const val $constantName(:\\s*(?:Int|Long))?\\s*=\\s*(\\d[\\d_]*[lL]?)',
  ).firstMatch(source);

  if (match == null) {
    fail(
      'Expected the Kotlin source to declare `const val $constantName = '
      '<number>` or `const val $constantName: Int = <number>`, optionally '
      'with digit separators and a `Long` suffix.',
    );
  }

  final String normalizedLiteral = match
      .group(2)!
      .replaceAll('_', '')
      .replaceFirst(RegExp(r'[lL]$'), '');

  return int.parse(normalizedLiteral);
}

/// Extracts the block body of the Kotlin function named [functionName] by
/// matching braces, so an assertion cannot be satisfied by unrelated text.
///
/// The declaration signature is expected to contain no braces, which holds for
/// every Kotlin function asserted in this file.
String _kotlinFunctionBody(String source, String functionName) {
  final RegExpMatch? declaration = RegExp(
    'fun\\s+$functionName\\s*\\(',
  ).firstMatch(source);

  if (declaration == null) {
    fail('Expected the Kotlin source to declare `fun $functionName(...)`.');
  }

  final int bodyStart = source.indexOf('{', declaration.end);

  if (bodyStart == -1) {
    fail('Expected `fun $functionName(...)` to have a block body.');
  }

  int depth = 0;

  for (int index = bodyStart; index < source.length; index++) {
    final String character = source[index];

    if (character == '{') {
      depth += 1;
      continue;
    }

    if (character != '}') {
      continue;
    }

    depth -= 1;

    if (depth == 0) {
      return source.substring(bodyStart + 1, index);
    }
  }

  fail('Expected balanced braces in `fun $functionName(...)`.');
}

/// Records every [MethodCall] routed through the mocked download channel.
class _MethodCallRecorder {
  /// Ordered log of received calls.
  final List<MethodCall> calls = <MethodCall>[];

  /// Method names received so far, in call order.
  List<String> get methods =>
      calls.map((MethodCall call) => call.method).toList(growable: false);

  /// Arguments of the most recent call, or `null` when no call was recorded.
  Object? get lastArguments => calls.isEmpty ? null : calls.last.arguments;

  /// Arguments of the most recent call decoded as a string-keyed map.
  Map<String, Object?> get lastArgumentMap {
    return Map<String, Object?>.from(lastArguments! as Map<Object?, Object?>);
  }

  /// Clears the recorded calls.
  void clear() => calls.clear();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel(
    AndroidDownloadNotificationService.channelName,
  );
  final _MethodCallRecorder recorder = _MethodCallRecorder();
  final AndroidDownloadNotificationService service =
      AndroidDownloadNotificationService();

  /// Routes every channel call to [handler], recording it first.
  void installHandler({
    Future<Object?> Function(MethodCall call)? handler,
  }) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          recorder.calls.add(call);

          if (handler == null) {
            return null;
          }

          return await handler(call);
        });
  }

  setUp(() {
    recorder.clear();
    installHandler();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('channel contract', () {
    test('matches the Kotlin download notification channel name', () {
      expect(
        AndroidDownloadNotificationService.channelName,
        'com.melodica.app/download_notifications',
      );
    });

    test('matches the Kotlin handler source contract', () {
      final String source = _readKotlinHandler();

      expect(
        AndroidDownloadNotificationService.channelName,
        _kotlinStringConstant(source, 'CHANNEL_NAME'),
        reason: 'Dart and Kotlin must agree on the channel name',
      );

      for (final String methodName in <String>['showProgress', 'cancel']) {
        expect(
          source,
          contains('"$methodName"'),
          reason: 'the Kotlin handler must dispatch $methodName',
        );
      }

      for (final String argumentKey in <String>[
        'activeCount',
        'title',
        'detail',
        'progressPercent',
      ]) {
        expect(
          source,
          contains('"$argumentKey"'),
          reason: 'the Kotlin handler must read $argumentKey',
        );
      }
    });

    test('showProgress sends only the agreed argument keys', () async {
      await service.showProgress(
        activeCount: 2,
        title: 'Downloading 2 tracks',
        detail: '50% overall',
        progressPercent: 50,
      );

      expect(recorder.methods, <String>['showProgress']);
      expect(recorder.lastArgumentMap, <String, Object?>{
        'activeCount': 2,
        'title': 'Downloading 2 tracks',
        'detail': '50% overall',
        'progressPercent': 50,
      });
      expect(
        recorder.lastArgumentMap.keys.toSet(),
        <String>{'activeCount', 'title', 'detail', 'progressPercent'},
      );
    });

    test('showProgress forwards an absent detail and null percent', () async {
      await service.showProgress(activeCount: 1, title: 'Downloading audio');

      final Map<String, Object?> arguments = recorder.lastArgumentMap;
      expect(arguments['activeCount'], 1);
      expect(arguments['title'], 'Downloading audio');
      expect(arguments['detail'], isNull);
      expect(arguments['progressPercent'], isNull);
      expect(arguments.containsKey('detail'), isTrue);
      expect(arguments.containsKey('progressPercent'), isTrue);
    });

    test('clamps progress percentages into 0..100', () async {
      await service.showProgress(
        activeCount: 1,
        title: 'Downloading audio',
        progressPercent: 150,
      );
      expect(recorder.lastArgumentMap['progressPercent'], 100);

      recorder.clear();
      await service.showProgress(
        activeCount: 1,
        title: 'Downloading audio',
        progressPercent: -5,
      );
      expect(recorder.lastArgumentMap['progressPercent'], 0);

      recorder.clear();
      await service.showProgress(
        activeCount: 1,
        title: 'Downloading audio',
        progressPercent: null,
      );
      expect(recorder.lastArgumentMap['progressPercent'], isNull);
    });

    test('routes non-positive active counts to cancel only', () async {
      await service.showProgress(
        activeCount: 0,
        title: 'Downloading audio',
        detail: '0% overall',
      );
      expect(recorder.methods, <String>['cancel']);

      recorder.clear();
      await service.showProgress(activeCount: -1, title: 'Downloading audio');
      expect(recorder.methods, <String>['cancel']);
    });

    test('cancel invokes the cancel method', () async {
      await service.cancel();

      expect(recorder.methods, <String>['cancel']);
      expect(recorder.calls.single.arguments, isNull);
    });
  });

  group('android source contract', () {
    test('parses untyped and explicitly typed Kotlin string constants', () {
      expect(
        _kotlinStringConstant(
          'companion object { const val NAME = "plain" }',
          'NAME',
        ),
        'plain',
      );
      expect(
        _kotlinStringConstant(
          'companion object { const val NAME: String = "typed" }',
          'NAME',
        ),
        'typed',
      );
    });

    test('parses integer constants including Long suffixes', () {
      expect(_kotlinIntConstant('const val NAME = 20415', 'NAME'), 20415);
      expect(
        _kotlinIntConstant('private const val NAME: Int = 30', 'NAME'),
        30,
      );
      expect(
        _kotlinIntConstant('private const val NAME = 60_000L', 'NAME'),
        60000,
        reason: 'grouped Long literals must not truncate at the separator',
      );
      expect(
        _kotlinIntConstant('private const val NAME: Long = 1_500L', 'NAME'),
        1500,
      );
    });

    test('reports a clear failure when a constant cannot be parsed', () {
      Object? thrown;

      try {
        _kotlinIntConstant('const val OTHER = 1', 'IDLE_WATCHDOG_TIMEOUT_MS');
      } on Object catch (error) {
        thrown = error;
      }

      expect(thrown, isNotNull);
      expect(thrown.toString(), contains('IDLE_WATCHDOG_TIMEOUT_MS'));
    });

    test('activity registers the plugin on the shared engine only', () {
      final String activity = _readSource(_mainActivityPath);
      final String configureBody = _kotlinFunctionBody(
        activity,
        'configureFlutterEngine',
      );

      expect(
        configureBody,
        contains('flutterEngine.plugins.add(DownloadNotificationPlugin())'),
        reason: 'the notification channel must live on the shared '
            'audio_service engine so it survives activity teardown',
      );

      expect(
        configureBody,
        isNot(contains('DownloadNotificationHandler')),
        reason: 'the activity must not create an activity-scoped channel for '
            'DownloadNotificationHandler.CHANNEL_NAME',
      );
    });

    test('manifest declares the dataSync service and its permission', () {
      final String manifest = _readSource(_manifestPath);

      expect(
        manifest,
        matches(
          RegExp(
            '<uses-permission[^>]*android:name="android\\.permission\\.'
            'FOREGROUND_SERVICE_DATA_SYNC"',
          ),
        ),
        reason: 'API 34+ requires the dataSync foreground service permission',
      );

      expect(
        manifest,
        matches(
          RegExp(
            '<uses-permission[^>]*android:name="android\\.permission\\.'
            'POST_NOTIFICATIONS"',
          ),
        ),
        reason: 'API 33+ requires an explicit notification permission before '
            'the download service can post progress notifications',
      );

      final RegExpMatch? service = RegExp(
        '<service[^>]*android:name="\\.DownloadForegroundService"[^>]*>',
      ).firstMatch(manifest);

      expect(
        service,
        isNotNull,
        reason: 'the manifest must declare the download foreground service',
      );
      expect(
        service!.group(0),
        contains('android:foregroundServiceType="dataSync"'),
        reason: 'the download service must promote as a dataSync service',
      );
    });

    test('plugin attaches the channel on the shared engine messenger', () {
      final String plugin = _readSource(_kotlinPluginPath);

      expect(
        plugin,
        contains('class DownloadNotificationPlugin : FlutterPlugin'),
        reason: 'an engine-scoped plugin outlives the activity teardown',
      );

      final String attachBody = _kotlinFunctionBody(
        plugin,
        'onAttachedToEngine',
      );
      expect(attachBody, contains('binding.binaryMessenger'));
      expect(attachBody, contains('DownloadNotificationHandler.CHANNEL_NAME'));
      expect(
        attachBody,
        contains('DownloadNotificationHandler(binding.applicationContext)'),
        reason: 'the handler must be constructed with the engine application '
            'context so no activity reference is retained',
      );
    });

    test('handler dispose only detaches the channel handler', () {
      final String handler = _readKotlinHandler();
      final String disposeBody = _kotlinFunctionBody(handler, 'dispose');

      expect(disposeBody, contains('setMethodCallHandler(null)'));
      expect(
        disposeBody,
        isNot(contains('stopServiceAndCancelNotification')),
        reason: 'engine teardown must not stop a Dart-driven foreground service',
      );
    });

    test('service declares onTimeout and distinct notification ids', () {
      final String serviceSource = _readSource(_kotlinServicePath);

      final String timeoutBody = _kotlinFunctionBody(serviceSource, 'onTimeout');
      expect(timeoutBody, contains('stopForegroundAndSelf()'));

      final String stopBody = _kotlinFunctionBody(
        serviceSource,
        'stopForegroundAndSelf',
      );
      expect(stopBody, contains('stopForeground'));
      expect(stopBody, contains('cancelNotifications'));
      expect(stopBody, contains('stopSelf()'));

      final int notificationId = _kotlinIntConstant(
        serviceSource,
        'NOTIFICATION_ID',
      );
      final int fallbackId = _kotlinIntConstant(
        serviceSource,
        'FALLBACK_NOTIFICATION_ID',
      );
      expect(
        fallbackId,
        isNot(notificationId),
        reason: 'a fallback must not replace the service-owned notification',
      );
    });

    test('service bounds the idle watchdog and the fallback lifetime', () {
      final String serviceSource = _readSource(_kotlinServicePath);

      expect(
        _kotlinIntConstant(serviceSource, 'IDLE_WATCHDOG_TIMEOUT_MS'),
        60000,
        reason: 'the idle watchdog must reap an orphaned service after 60 s',
      );

      final String resetBody = _kotlinFunctionBody(
        serviceSource,
        'resetIdleWatchdog',
      );
      expect(resetBody, contains('postDelayed'));
      expect(
        resetBody,
        contains('IDLE_WATCHDOG_TIMEOUT_MS'),
        reason: 'the watchdog must be armed with the shared idle timeout',
      );

      final String fallbackBody = _kotlinFunctionBody(
        serviceSource,
        'postFallbackNotification',
      );
      expect(fallbackBody, contains('FALLBACK_NOTIFICATION_ID'));
      expect(
        fallbackBody,
        contains('ongoing = false'),
        reason: 'a fallback notification must stay dismissible',
      );
      expect(
        fallbackBody,
        contains('timeoutAfterMs = IDLE_WATCHDOG_TIMEOUT_MS'),
        reason: 'a fallback notification must expire without a reaper',
      );

      final String startCommandBody = _kotlinFunctionBody(
        serviceSource,
        'onStartCommand',
      );
      expect(
        startCommandBody,
        contains('resetIdleWatchdog()'),
        reason: 'a successful promotion must re-arm the idle watchdog, '
            'otherwise the service outlives its work',
      );
      expect(
        startCommandBody,
        contains('cancelIdleWatchdog()'),
        reason: 'a rejected promotion must cancel the idle watchdog, '
            'otherwise the reaper runs against a service that never started',
      );

      final String buildNotificationBody = _kotlinFunctionBody(
        serviceSource,
        'buildNotification',
      );
      expect(
        buildNotificationBody,
        contains('setTimeoutAfter'),
        reason: 'the fallback notification must expire even when no reaper '
            'or user dismissal removes it',
      );
      expect(
        buildNotificationBody,
        contains('setOngoing(ongoing)'),
        reason: 'ongoing must follow the caller so a fallback notification '
            'stays dismissible',
      );
    });
  });

  group('platform error handling', () {
    test('swallows PlatformException from showProgress and cancel', () async {
      installHandler(
        handler: (MethodCall call) async {
          throw PlatformException(code: 'notification_failed');
        },
      );

      await expectLater(
        service.showProgress(
          activeCount: 1,
          title: 'Downloading audio',
          progressPercent: 10,
        ),
        completes,
      );
      await expectLater(service.cancel(), completes);
      expect(recorder.methods, <String>['showProgress', 'cancel']);
    });

    test('swallows MissingPluginException from the handler', () async {
      installHandler(
        handler: (MethodCall call) async {
          throw MissingPluginException();
        },
      );

      await expectLater(
        service.showProgress(activeCount: 1, title: 'Downloading audio'),
        completes,
      );
      await expectLater(service.cancel(), completes);
    });

    test('swallows MissingPluginException when no handler is registered',
        () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);

      await expectLater(
        service.showProgress(activeCount: 1, title: 'Downloading audio'),
        completes,
      );
      await expectLater(service.cancel(), completes);
    });
  });
}
