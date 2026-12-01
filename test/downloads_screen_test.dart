import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ionicons/ionicons.dart';
import 'package:melodica/app/melodica_app.dart';
import 'package:melodica/app/shell/melodica_shell_scope.dart';
import 'package:melodica/app/theme/melodica_theme.dart';
import 'package:melodica/core/models/download_item.dart';
import 'package:melodica/core/widgets/artwork_frame.dart';
import 'package:melodica/core/widgets/empty_error_state.dart';
import 'package:melodica/features/downloads/downloads_controller.dart';
import 'package:melodica/features/downloads/downloads_tab_screen.dart';
import 'package:melodica/features/downloads/widgets/download_url_input.dart';

import 'support/downloads_test_support.dart';

/// Wraps [child] in Melodica dark theme, [Scaffold], and [MelodicaShellScope].
Widget _wrapScreen(Widget child) {
  return MaterialApp(
    theme: MelodicaTheme.dark(),
    home: MelodicaShellScope(
      bottomInset: 140,
      child: Scaffold(body: child),
    ),
  );
}

void main() {
  group('DownloadsController unit tests', () {
    test('validateAudioUrl rejects empty, non-http, and non-audio URLs', () {
      expect(DownloadsController.validateAudioUrl(''), isNotNull);
      expect(DownloadsController.validateAudioUrl('   '), isNotNull);
      expect(DownloadsController.validateAudioUrl('not a url'), isNotNull);
      expect(
        DownloadsController.validateAudioUrl('ftp://example.com/song.mp3'),
        isNotNull,
      );
      expect(
        DownloadsController.validateAudioUrl('https://example.com/watch.html'),
        isNotNull,
      );
    });

    test('validateAudioUrl accepts supported direct audio extensions', () {
      for (final String ext in supportedAudioExtensions) {
        expect(
          DownloadsController.validateAudioUrl(
            'https://cdn.example.org/audio/sample$ext?token=123',
          ),
          isNull,
        );
      }
    });

    test('splitFileName and deriveTitleFromFileName preserve extension and clean title', () {
      final ({String baseName, String extension}) parts =
          DownloadsController.splitFileName('01_glass-harbor.flac');
      expect(parts.baseName, '01_glass-harbor');
      expect(parts.extension, '.flac');
      expect(
        DownloadsController.deriveTitleFromFileName('midnight_drift-mix.mp3'),
        'Midnight Drift Mix',
      );
    });

    test('deriveFileName decodes percent-encoded URLs once without double-decoding', () {
      final Uri uri = Uri.parse(
        'https://cdn.example.org/audio/100%25_live%20mix.mp3',
      );
      expect(DownloadsController.deriveFileName(uri), '100%_live mix.mp3');
    });

    test('saveReviewedMetadata derives empty title from renamed fileName', () {
      final DownloadsController controller = DownloadsController(
        initialItems: <DownloadItem>[
          DownloadItem(
            id: 'dl_ready',
            url: 'https://cdn.example.org/audio/old_name.mp3',
            status: DownloadStatus.readyToSave,
            suggestedFileName: 'old_name.mp3',
            title: 'Old Name',
            progress: 1.0,
            bytesReceived: 1000,
            totalBytes: 1000,
            createdAt: DateTime(2026, 11, 29),
          ),
        ],
      );
      addTearDown(controller.dispose);

      controller.saveReviewedMetadata(
        id: 'dl_ready',
        title: '   ',
        artist: '',
        album: '',
        fileName: 'fresh_sunrise_mix.mp3',
      );

      final DownloadItem saved = controller.items.first;
      expect(saved.status, DownloadStatus.saved);
      expect(saved.suggestedFileName, 'fresh_sunrise_mix.mp3');
      expect(saved.title, 'Fresh Sunrise Mix');
      expect(saved.artist, 'Unknown Artist');
      expect(saved.album, 'Unknown Album');
    });

    test('submitUrl simulates progress to readyToSave and supports saveReviewedMetadata', () async {
      final DownloadsController controller = DownloadsController(
        initialItems: <DownloadItem>[],
        simulationTickDuration: const Duration(milliseconds: 10),
      );
      addTearDown(controller.dispose);

      final String? error = controller.submitUrl(
        'https://cdn.example.org/audio/midnight_drift.mp3',
      );
      expect(error, isNull);
      expect(controller.items, hasLength(1));
      expect(controller.items.first.status, DownloadStatus.downloading);
      expect(controller.items.first.suggestedFileName, 'midnight_drift.mp3');

      await waitUntil(
        () => controller.items.first.status == DownloadStatus.readyToSave,
        reason: 'the simulated transfer to finish',
      );

      expect(controller.items.first.status, DownloadStatus.readyToSave);
      expect(controller.items.first.progress, 1.0);

      controller.saveReviewedMetadata(
        id: controller.items.first.id,
        title: 'Midnight Drift (Edited)',
        artist: 'Klara Lindqvist',
        album: 'Northern Echoes',
        fileName: 'midnight_drift_master.mp3',
      );

      final DownloadItem saved = controller.items.first;
      expect(saved.status, DownloadStatus.saved);
      expect(saved.title, 'Midnight Drift (Edited)');
      expect(saved.artist, 'Klara Lindqvist');
      expect(saved.album, 'Northern Echoes');
      expect(saved.suggestedFileName, 'midnight_drift_master.mp3');
    });

    test('cancelDownload, retryDownload, dismissDownload, and clearAll update state', () {
      final DownloadsController controller = DownloadsController(
        simulationTickDuration: const Duration(milliseconds: 50),
      );
      addTearDown(controller.dispose);

      controller.cancelDownload('dl_01');
      expect(
        controller.items.firstWhere((DownloadItem i) => i.id == 'dl_01').status,
        DownloadStatus.cancelled,
      );

      controller.retryDownload('dl_05');
      final DownloadItem retried =
          controller.items.firstWhere((DownloadItem i) => i.id == 'dl_05');
      expect(retried.status, DownloadStatus.downloading);
      expect(retried.errorMessage, isNull);

      controller.dismissDownload('dl_03');
      expect(
        controller.items.any((DownloadItem i) => i.id == 'dl_03'),
        isFalse,
      );

      controller.clearAll();
      expect(controller.items, isEmpty);
    });
  });

  group('DownloadsTabScreen UI', () {
    testWidgets('renders all 5 download statuses with expected actions and metrics',
        (WidgetTester tester) async {
      final DownloadsController controller = DownloadsController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapScreen(DownloadsTabScreen(controller: controller)),
      );

      // Downloading item (dl_01)
      expect(find.text('Aurora Station'), findsOneWidget);
      expect(find.text('Downloading'), findsOneWidget);
      expect(find.text('64%'), findsOneWidget);
      expect(find.text('18.4 MB / 28.8 MB'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);

      // Ready to Save item (dl_02)
      expect(find.text('Horizon Pulse'), findsOneWidget);
      expect(find.text('Ready to Save'), findsOneWidget);
      expect(find.text('Review & Save'), findsOneWidget);

      final Finder listScrollable = find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      );

      // Saved item (dl_03)
      await tester.scrollUntilVisible(
        find.text('Velvet Static'),
        200,
        scrollable: listScrollable,
      );
      expect(find.text('Velvet Static'), findsOneWidget);
      expect(find.text('Saved'), findsOneWidget);

      // Cancelled item (dl_04)
      await tester.scrollUntilVisible(
        find.text('live_bootleg_set.wav'),
        200,
        scrollable: listScrollable,
      );
      expect(find.text('live_bootleg_set.wav'), findsOneWidget);
      expect(find.text('Cancelled'), findsOneWidget);

      // Failed item (dl_05)
      await tester.scrollUntilVisible(
        find.text('watch.html'),
        200,
        scrollable: listScrollable,
      );
      expect(find.text('watch.html'), findsOneWidget);
      expect(find.text('Failed'), findsOneWidget);
      expect(
        find.textContaining('URL returned text/html instead of a direct audio file'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsNWidgets(2));
    });

    testWidgets('paste button populates URL, validates invalid URLs, and clears error on edit',
        (WidgetTester tester) async {
      final DownloadsController controller = DownloadsController(
        initialItems: <DownloadItem>[],
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapScreen(
          DownloadsTabScreen(
            controller: controller,
            clipboardTextReader: () async => 'https://example.com/not-audio',
          ),
        ),
      );

      await tester.tap(find.text('Paste'));
      await tester.pumpAndSettle();

      final TextField urlField = tester.widget<TextField>(
        find.descendant(
          of: find.byType(DownloadUrlInput),
          matching: find.byType(TextField),
        ),
      );
      expect(urlField.controller?.text, 'https://example.com/not-audio');

      await tester.tap(find.text('Download'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('URL must point to a direct audio file'),
        findsOneWidget,
      );

      await tester.enterText(
        find.descendant(
          of: find.byType(DownloadUrlInput),
          matching: find.byType(TextField),
        ),
        'https://cdn.example.org/audio/new_track.flac',
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('URL must point to a direct audio file'),
        findsNothing,
      );
    });

    testWidgets(
        'multi-line URL submission enqueues all valid links and rejects all-or-nothing on error',
        (WidgetTester tester) async {
      final DownloadsController controller = DownloadsController(
        initialItems: <DownloadItem>[],
        simulationTickDuration: const Duration(milliseconds: 20),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapScreen(DownloadsTabScreen(controller: controller)),
      );

      final Finder textFieldFinder = find.descendant(
        of: find.byType(DownloadUrlInput),
        matching: find.byType(TextField),
      );

      // Mixed valid + invalid lines: nothing is enqueued and input is preserved.
      await tester.enterText(
        textFieldFinder,
        'https://a.com/first_track.mp3\nnot_a_valid_url\nhttps://a.com/second_track.flac',
      );
      await tester.tap(find.text('Download'));
      await tester.pumpAndSettle();

      expect(controller.items, isEmpty);
      expect(find.textContaining('Line 2:'), findsOneWidget);
      expect(
        tester.widget<TextField>(textFieldFinder).controller?.text,
        contains('https://a.com/first_track.mp3'),
      );

      // Fix the invalid line and submit again: all valid unique URLs enqueue.
      await tester.enterText(
        textFieldFinder,
        'https://a.com/first_track.mp3\n\nhttps://a.com/second_track.flac\nhttps://a.com/first_track.mp3',
      );
      await tester.tap(find.text('Download'));
      await tester.pump();

      expect(controller.items.length, 2);
      expect(find.text('First Track'), findsOneWidget);
      expect(find.text('Second Track'), findsOneWidget);
      expect(tester.widget<TextField>(textFieldFinder).controller?.text, isEmpty);

      // Advance simulation timers so no pending timers remain at teardown.
      await tester.pump(const Duration(milliseconds: 25));
      await tester.pump(const Duration(milliseconds: 25));
      await tester.pump(const Duration(milliseconds: 25));
      await tester.pumpAndSettle();
    });

    testWidgets('simulates mock download -> Ready to Save -> Review & Save -> Saved',
        (WidgetTester tester) async {
      final DownloadsController controller = DownloadsController(
        initialItems: <DownloadItem>[],
        simulationTickDuration: const Duration(milliseconds: 20),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapScreen(DownloadsTabScreen(controller: controller)),
      );

      expect(find.byType(EmptyErrorState), findsOneWidget);
      expect(find.text('No downloads yet'), findsOneWidget);

      await tester.enterText(
        find.descendant(
          of: find.byType(DownloadUrlInput),
          matching: find.byType(TextField),
        ),
        'https://cdn.example.org/audio/solstice_echo.mp3',
      );
      await tester.tap(find.text('Download'));
      await tester.pump();

      expect(find.text('Solstice Echo'), findsOneWidget);
      expect(find.text('Downloading'), findsOneWidget);

      // Advance timers past the 3 simulation ticks.
      await tester.pump(const Duration(milliseconds: 25));
      await tester.pump(const Duration(milliseconds: 25));
      await tester.pump(const Duration(milliseconds: 25));
      await tester.pumpAndSettle();

      expect(find.text('Ready to Save'), findsOneWidget);
      expect(find.text('Review & Save'), findsOneWidget);

      await tester.tap(find.text('Review & Save'));
      await tester.pumpAndSettle();

      // Sheet displays artwork preview and editable metadata fields + extension badge.
      expect(find.byType(ArtworkFrame), findsOneWidget);
      expect(find.text('Title'), findsOneWidget);
      expect(find.text('Artist'), findsOneWidget);
      expect(find.text('Album'), findsOneWidget);
      expect(find.text('Filename'), findsOneWidget);
      expect(find.text('.mp3'), findsOneWidget);

      // Edit Title and Filename base, then tap Save.
      final Finder sheetFields = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(TextField),
      );
      expect(sheetFields, findsNWidgets(4));

      await tester.enterText(sheetFields.at(0), 'Solstice Echo (Live)');
      await tester.enterText(sheetFields.at(1), 'Aria Solis');
      await tester.enterText(sheetFields.at(2), 'Winter Tapes');
      await tester.enterText(sheetFields.at(3), 'solstice_echo_live');

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.text('Solstice Echo (Live)'), findsOneWidget);
      expect(find.text('Saved'), findsOneWidget);
      expect(
        find.text('Aria Solis - solstice_echo_live.mp3'),
        findsOneWidget,
      );
      expect(
        find.text('Saved "Solstice Echo (Live)" to Music/Melodica/.'),
        findsOneWidget,
      );
    });

    testWidgets('empty filename shows validation error in Review & Save and Cancel keeps Ready to Save',
        (WidgetTester tester) async {
      final DownloadsController controller = DownloadsController(
        initialItems: <DownloadItem>[
          DownloadItem(
            id: 'dl_ready',
            url: 'https://cdn.example.org/audio/horizon_pulse.mp3',
            status: DownloadStatus.readyToSave,
            suggestedFileName: 'horizon_pulse.mp3',
            title: 'Horizon Pulse',
            artist: 'Mateo Alvarez',
            album: 'Desert Telemetry',
            progress: 1.0,
            bytesReceived: 9830400,
            totalBytes: 9830400,
            createdAt: DateTime(2026, 11, 29, 19, 20),
          ),
        ],
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapScreen(DownloadsTabScreen(controller: controller)),
      );

      await tester.tap(find.text('Review & Save'));
      await tester.pumpAndSettle();

      final Finder sheetFields = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(TextField),
      );
      await tester.enterText(sheetFields.at(3), '   ');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.text('Filename cannot be empty.'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(controller.items.first.status, DownloadStatus.readyToSave);
    });

    testWidgets('row subtitle strips URL query and fragment tokens',
        (WidgetTester tester) async {
      final DownloadsController controller = DownloadsController(
        initialItems: <DownloadItem>[
          DownloadItem(
            id: 'dl_token',
            url: 'https://cdn.example.org/audio/active_track.mp3'
                '?token=secret-token&expires=99#t=12',
            status: DownloadStatus.downloading,
            suggestedFileName: 'active_track.mp3',
            title: 'Active Track',
            progress: 0.4,
            bytesReceived: 400,
            totalBytes: 1000,
            createdAt: DateTime(2026, 11, 29, 20, 0),
          ),
        ],
        simulationTickDuration: const Duration(milliseconds: 20),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapScreen(DownloadsTabScreen(controller: controller)),
      );

      final Text subtitle = tester.widget<Text>(
        find.textContaining('audio/active_track.mp3'),
      );
      expect(subtitle.data, isNotNull);
      expect(subtitle.data, isNot(contains('?')));
      expect(subtitle.data, isNot(contains('#')));
      expect(subtitle.data, endsWith('/audio/active_track.mp3'));
      expect(find.textContaining('token='), findsNothing);
      expect(find.textContaining('secret-token'), findsNothing);
      expect(find.text('Active Track'), findsOneWidget);
      expect(find.text('Downloading'), findsOneWidget);
    });

    testWidgets('row subtitle omits URL credentials, query, and fragment',
        (WidgetTester tester) async {
      final DownloadsController controller = DownloadsController(
        initialItems: <DownloadItem>[
          DownloadItem(
            id: 'dl_credentials',
            url: 'https://user:pass@cdn.example.org/audio/active_track.mp3'
                '?token=secret#t=1',
            status: DownloadStatus.downloading,
            suggestedFileName: 'active_track.mp3',
            title: 'Active Track',
            progress: 0.4,
            bytesReceived: 400,
            totalBytes: 1000,
            createdAt: DateTime(2026, 11, 29, 20, 0),
          ),
        ],
        simulationTickDuration: const Duration(milliseconds: 20),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapScreen(DownloadsTabScreen(controller: controller)),
      );

      expect(
        find.text('https://cdn.example.org/audio/active_track.mp3'),
        findsOneWidget,
      );

      final List<String> renderedText = tester
          .widgetList<Text>(find.byType(Text))
          .map((Text text) => text.data ?? '')
          .toList(growable: false);

      for (final String secret in <String>[
        'user:pass',
        'pass@',
        'token=',
        '#t=1',
      ]) {
        expect(
          find.textContaining(secret),
          findsNothing,
          reason: 'the row must not render "$secret"',
        );
        expect(
          renderedText.where((String text) => text.contains(secret)),
          isEmpty,
          reason: 'no rendered text may contain "$secret"',
        );
      }
    });

    testWidgets('Clear All transitions list to empty downloads state',
        (WidgetTester tester) async {
      final DownloadsController controller = DownloadsController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapScreen(DownloadsTabScreen(controller: controller)),
      );

      expect(find.text('Clear All'), findsOneWidget);
      await tester.tap(find.text('Clear All'));
      await tester.pumpAndSettle();

      expect(find.byType(EmptyErrorState), findsOneWidget);
      expect(find.text('No downloads yet'), findsOneWidget);
      expect(find.text('Clear All'), findsNothing);
    });

    testWidgets('Review & Save does not overflow when soft keyboard is open',
        (WidgetTester tester) async {
      final DownloadsController controller = DownloadsController(
        initialItems: <DownloadItem>[
          DownloadItem(
            id: 'dl_ready',
            url: 'https://cdn.example.org/audio/horizon_pulse.mp3',
            status: DownloadStatus.readyToSave,
            suggestedFileName: 'horizon_pulse.mp3',
            title: 'Horizon Pulse',
            artist: 'Mateo Alvarez',
            album: 'Desert Telemetry',
            progress: 1.0,
            bytesReceived: 9830400,
            totalBytes: 9830400,
            createdAt: DateTime(2026, 11, 29, 19, 20),
          ),
        ],
      );
      addTearDown(controller.dispose);

      final ValueNotifier<EdgeInsets> viewInsets =
          ValueNotifier<EdgeInsets>(EdgeInsets.zero);
      addTearDown(viewInsets.dispose);

      await tester.pumpWidget(
        ValueListenableBuilder<EdgeInsets>(
          valueListenable: viewInsets,
          builder: (BuildContext context, EdgeInsets insets, Widget? child) {
            return MediaQuery(
              data: MediaQueryData(
                size: const Size(400, 600),
                viewInsets: insets,
              ),
              child: child!,
            );
          },
          child: _wrapScreen(DownloadsTabScreen(controller: controller)),
        ),
      );

      await tester.tap(find.text('Review & Save'));
      await tester.pumpAndSettle();

      // Simulate soft keyboard opening while Review & Save sheet is visible.
      viewInsets.value = const EdgeInsets.only(bottom: 320);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Review & Save'), findsWidgets);
      expect(find.byType(Scrollbar), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
    });

    testWidgets('Review & Save shows all fields without clipping on standard viewport',
        (WidgetTester tester) async {
      final DownloadsController controller = DownloadsController(
        initialItems: <DownloadItem>[
          DownloadItem(
            id: 'dl_ready',
            url: 'https://cdn.example.org/audio/horizon_pulse.mp3',
            status: DownloadStatus.readyToSave,
            suggestedFileName: 'horizon_pulse.mp3',
            title: 'Horizon Pulse',
            artist: 'Mateo Alvarez',
            album: 'Desert Telemetry',
            progress: 1.0,
            bytesReceived: 9830400,
            totalBytes: 9830400,
            createdAt: DateTime(2026, 11, 29, 19, 20),
          ),
        ],
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(400, 800)),
          child: _wrapScreen(DownloadsTabScreen(controller: controller)),
        ),
      );

      await tester.tap(find.text('Review & Save'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Title'), findsOneWidget);
      expect(find.text('Artist'), findsOneWidget);
      expect(find.text('Album'), findsOneWidget);
      expect(find.text('Filename'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
    });

    testWidgets('Review & Save rejects filenames with path separators or dot segments',
        (WidgetTester tester) async {
      final DownloadsController controller = DownloadsController(
        initialItems: <DownloadItem>[
          DownloadItem(
            id: 'dl_ready',
            url: 'https://cdn.example.org/audio/horizon_pulse.mp3',
            status: DownloadStatus.readyToSave,
            suggestedFileName: 'horizon_pulse.mp3',
            title: 'Horizon Pulse',
            progress: 1.0,
            bytesReceived: 9830400,
            totalBytes: 9830400,
            createdAt: DateTime(2026, 11, 29, 19, 20),
          ),
        ],
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapScreen(DownloadsTabScreen(controller: controller)),
      );

      await tester.tap(find.text('Review & Save'));
      await tester.pumpAndSettle();

      final Finder sheetFields = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(TextField),
      );

      for (final String invalidName in <String>[
        'dir/track',
        r'dir\track',
        '.',
        '..',
      ]) {
        await tester.enterText(sheetFields.at(3), invalidName);
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();

        expect(
          find.text('Filename cannot contain / or \\ or be "." / "..".'),
          findsOneWidget,
        );
      }

      expect(controller.items.first.status, DownloadStatus.readyToSave);
    });

    testWidgets('row-level Cancel, Retry, Dismiss, Clear URL, and empty Paste work',
        (WidgetTester tester) async {
      final DownloadsController controller = DownloadsController(
        initialItems: <DownloadItem>[
          DownloadItem(
            id: 'dl_active',
            url: 'https://cdn.example.org/audio/active_track.mp3',
            status: DownloadStatus.downloading,
            suggestedFileName: 'active_track.mp3',
            title: 'Active Track',
            progress: 0.4,
            bytesReceived: 4000000,
            totalBytes: 10000000,
            createdAt: DateTime(2026, 11, 29, 20, 0),
          ),
        ],
        simulationTickDuration: const Duration(milliseconds: 20),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapScreen(
          DownloadsTabScreen(
            controller: controller,
            clipboardTextReader: () async => '   ',
          ),
        ),
      );

      // Empty clipboard Paste shows feedback snackbar.
      await tester.tap(find.text('Paste'));
      await tester.pumpAndSettle();
      expect(find.text('Clipboard is empty.'), findsOneWidget);

      // Typing shows Clear URL button and tapping it clears the field.
      await tester.enterText(
        find.descendant(
          of: find.byType(DownloadUrlInput),
          matching: find.byType(TextField),
        ),
        'https://cdn.example.org/audio/temp.mp3',
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Ionicons.closeCircle), findsOneWidget);

      await tester.tap(find.byIcon(Ionicons.closeCircle));
      await tester.pumpAndSettle();
      final TextField urlField = tester.widget<TextField>(
        find.descendant(
          of: find.byType(DownloadUrlInput),
          matching: find.byType(TextField),
        ),
      );
      expect(urlField.controller?.text, isEmpty);

      // Row-level Cancel transitions Downloading -> Cancelled.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Cancelled'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Dismiss'), findsOneWidget);

      // Row-level Retry restarts simulated download -> Ready to Save.
      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(find.text('Downloading'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 25));
      await tester.pump(const Duration(milliseconds: 25));
      await tester.pump(const Duration(milliseconds: 25));
      await tester.pumpAndSettle();
      expect(find.text('Ready to Save'), findsOneWidget);

      // Save, then Dismiss to reach empty state.
      await tester.tap(find.text('Review & Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Saved'), findsOneWidget);

      await tester.tap(find.text('Dismiss'));
      await tester.pumpAndSettle();
      expect(find.byType(EmptyErrorState), findsOneWidget);
    });

    testWidgets(
        'Review & Save opens above shell MiniPlayer and bottom nav so Save is tappable',
        (WidgetTester tester) async {
      await tester.pumpWidget(const MelodicaApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Downloads'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Review & Save').first);
      await tester.pumpAndSettle();

      expect(find.text('Save'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.text('Save'), findsNothing);
    });

    testWidgets(
        'readyToSave row Discard asks for confirmation and removes item on confirm',
        (WidgetTester tester) async {
      final DownloadsController controller = DownloadsController(
        initialItems: <DownloadItem>[
          DownloadItem(
            id: 'dl_ready_discard',
            url: 'https://cdn.example.org/audio/unwanted_track.mp3',
            status: DownloadStatus.readyToSave,
            suggestedFileName: 'unwanted_track.mp3',
            title: 'Unwanted Track',
            progress: 1.0,
            bytesReceived: 2048,
            totalBytes: 2048,
            createdAt: DateTime(2026, 12, 1),
          ),
        ],
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapScreen(DownloadsTabScreen(controller: controller)),
      );

      expect(find.text('Discard'), findsOneWidget);
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();

      // Confirmation dialog opens instead of Review & Save sheet.
      expect(find.text('Discard Download?'), findsOneWidget);
      expect(find.text('Save'), findsNothing);

      // Cancelling preserves the item.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Discard Download?'), findsNothing);
      expect(controller.items, hasLength(1));

      // Confirming removes the item and shows feedback.
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.text('Discard'),
        ),
      );
      await tester.pumpAndSettle();

      expect(controller.items, isEmpty);
      expect(find.byType(EmptyErrorState), findsOneWidget);
      expect(find.text('Discarded "Unwanted Track".'), findsOneWidget);
    });

    testWidgets(
        'Review & Save sheet Discard confirms, closes sheet, and removes item',
        (WidgetTester tester) async {
      final DownloadsController controller = DownloadsController(
        initialItems: <DownloadItem>[
          DownloadItem(
            id: 'dl_sheet_discard',
            url: 'https://cdn.example.org/audio/wrong_mix.mp3',
            status: DownloadStatus.readyToSave,
            suggestedFileName: 'wrong_mix.mp3',
            title: 'Wrong Mix',
            progress: 1.0,
            bytesReceived: 4096,
            totalBytes: 4096,
            createdAt: DateTime(2026, 12, 1),
          ),
        ],
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapScreen(DownloadsTabScreen(controller: controller)),
      );

      await tester.tap(find.text('Review & Save'));
      await tester.pumpAndSettle();
      expect(find.text('Save'), findsOneWidget);

      // Tapping Discard inside the sheet opens confirmation dialog; Cancel keeps sheet open.
      await tester.tap(find.byTooltip('Discard download'));
      await tester.pumpAndSettle();
      expect(find.text('Discard Download?'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.text('Cancel'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Discard Download?'), findsNothing);
      expect(find.text('Save'), findsOneWidget);
      expect(controller.items, hasLength(1));

      // Confirming Discard closes the sheet and removes the item.
      await tester.tap(find.byTooltip('Discard download'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.text('Discard'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Save'), findsNothing);
      expect(controller.items, isEmpty);
      expect(find.byType(EmptyErrorState), findsOneWidget);
      expect(find.text('Discarded "Wrong Mix".'), findsOneWidget);
    });
  });
}
