import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ionicons/ionicons.dart';
import 'package:melodica/app/melodica_app.dart';
import 'package:melodica/app/shell/melodica_bottom_nav_bar.dart';
import 'package:melodica/app/theme/melodica_theme.dart';
import 'package:melodica/features/player/mock_playback_controller.dart';
import 'package:melodica/features/settings/settings_screen.dart';

void main() {
  group('SettingsScreen & ThemeMode switching', () {
    testWidgets(
      'opens from Library header and displays Appearance, Library, and About sections',
      (WidgetTester tester) async {
        await tester.pumpWidget(const MelodicaApp());

        await tester.tap(find.byIcon(Ionicons.settingsOutline));
        await tester.pumpAndSettle();

        expect(find.byType(SettingsScreen), findsOneWidget);
        expect(find.text('Settings'), findsOneWidget);
        expect(find.text('APPEARANCE'), findsOneWidget);
        expect(find.text('Dark'), findsOneWidget);
        expect(find.text('Light'), findsOneWidget);
        expect(find.text('System'), findsOneWidget);

        expect(find.text('LIBRARY'), findsOneWidget);
        expect(find.text(SettingsScreen.watchedFolderPath), findsOneWidget);
        expect(find.text('10 tracks'), findsOneWidget);
        expect(find.text('Rescan Library'), findsOneWidget);

        final Finder aboutHeading = find.text('ABOUT');
        await tester.scrollUntilVisible(
          aboutHeading,
          240,
          scrollable: find.descendant(
            of: find.byKey(const PageStorageKey<String>('settings_screen_scroll')),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.pumpAndSettle();

        expect(aboutHeading, findsOneWidget);
        expect(find.text('v${SettingsScreen.appVersion}'), findsOneWidget);
        expect(find.text('Website'), findsOneWidget);
        expect(find.text('melodica.habibhadi.com'), findsOneWidget);
        expect(find.text('GitHub'), findsOneWidget);
        expect(find.text('github.com/im4aLL/melodica'), findsOneWidget);
        expect(find.text('Android Auto (Sideloaded APK)'), findsOneWidget);
        expect(
          find.textContaining('Unknown sources'),
          findsAtLeastNWidgets(1),
        );
        expect(find.byType(FloatingActionButton), findsNothing);
      },
    );

    testWidgets(
      'switches live between Dark, Light, and System themes and updates overlay contrast',
      (WidgetTester tester) async {
        tester.platformDispatcher.platformBrightnessTestValue =
            Brightness.light;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

        await tester.pumpWidget(const MelodicaApp());

        // Default is Dark regardless of platform light brightness.
        expect(
          Theme.of(tester.element(find.byType(MelodicaBottomNavBar))).brightness,
          Brightness.dark,
        );

        await tester.tap(find.byIcon(Ionicons.settingsOutline));
        await tester.pumpAndSettle();

        // Switch to Light mode.
        await tester.tap(find.byKey(const ValueKey<String>('theme_mode_light')));
        await tester.pumpAndSettle();
        expect(
          Theme.of(tester.element(find.byType(SettingsScreen))).brightness,
          Brightness.light,
        );

        // Switch back to Dark mode.
        await tester.tap(find.byKey(const ValueKey<String>('theme_mode_dark')));
        await tester.pumpAndSettle();
        expect(
          Theme.of(tester.element(find.byType(SettingsScreen))).brightness,
          Brightness.dark,
        );

        // Switch to System mode (platform is light -> resolves to light).
        await tester.tap(
          find.byKey(const ValueKey<String>('theme_mode_system')),
        );
        await tester.pumpAndSettle();
        expect(
          Theme.of(tester.element(find.byType(SettingsScreen))).brightness,
          Brightness.light,
        );
        expect(
          find.text('Following device appearance (Light)'),
          findsOneWidget,
        );

        // Flip platform brightness to dark while in System mode -> updates live.
        tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
        await tester.pumpAndSettle();
        expect(
          Theme.of(tester.element(find.byType(SettingsScreen))).brightness,
          Brightness.dark,
        );
        expect(
          find.text('Following device appearance (Dark)'),
          findsOneWidget,
        );
      },
    );

    testWidgets('triggers Rescan Library feedback and returns via back button',
        (WidgetTester tester) async {
      await tester.pumpWidget(const MelodicaApp());

      await tester.tap(find.byIcon(Ionicons.settingsOutline));
      await tester.pumpAndSettle();

      final Finder rescanRow = find.byKey(
        const ValueKey<String>('settings_rescan_library_row'),
      );
      await tester.scrollUntilVisible(
        rescanRow,
        160,
        scrollable: find.descendant(
          of: find.byKey(const PageStorageKey<String>('settings_screen_scroll')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(rescanRow);
      await tester.pumpAndSettle();

      expect(
        find.text('Scanned Music/Melodica/ - 10 local tracks'),
        findsOneWidget,
      );
      expect(
        find.text('Up to date with Music/Melodica/'),
        findsOneWidget,
      );

      await tester.tap(find.byIcon(Ionicons.arrowBack));
      await tester.pumpAndSettle();

      expect(find.byType(SettingsScreen), findsNothing);
      expect(find.text('Library'), findsWidgets);
    });

    testWidgets('launches Website and GitHub URLs from About section',
        (WidgetTester tester) async {
      final MockPlaybackController controller = MockPlaybackController();
      addTearDown(controller.dispose);
      final List<Uri> launchedUris = <Uri>[];

      await tester.pumpWidget(
        MaterialApp(
          theme: MelodicaTheme.dark(),
          home: SettingsScreen(
            controller: controller,
            onLaunchUrlOverride: (Uri uri) async {
              launchedUris.add(uri);
              return true;
            },
          ),
        ),
      );

      final Finder scrollable = find.descendant(
        of: find.byKey(const PageStorageKey<String>('settings_screen_scroll')),
        matching: find.byType(Scrollable),
      );
      final Finder websiteRow = find.byKey(
        const ValueKey<String>('settings_website_row'),
      );
      final Finder githubRow = find.byKey(
        const ValueKey<String>('settings_github_row'),
      );

      await tester.scrollUntilVisible(websiteRow, 240, scrollable: scrollable);
      await tester.pumpAndSettle();
      await tester.tap(websiteRow);
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(githubRow, 240, scrollable: scrollable);
      await tester.pumpAndSettle();
      await tester.tap(githubRow);
      await tester.pumpAndSettle();

      expect(
        launchedUris,
        <Uri>[
          Uri.parse(SettingsScreen.websiteUrl),
          Uri.parse(SettingsScreen.githubUrl),
        ],
      );
    });

    test('systemOverlayStyleFor produces contrasting status & nav bar icons',
        () {
      final SystemUiOverlayStyle darkStyle =
          MelodicaTheme.systemOverlayStyleFor(Brightness.dark);
      final SystemUiOverlayStyle lightStyle =
          MelodicaTheme.systemOverlayStyleFor(Brightness.light);

      expect(darkStyle.statusBarColor, Colors.transparent);
      expect(darkStyle.statusBarIconBrightness, Brightness.light);
      expect(darkStyle.systemNavigationBarIconBrightness, Brightness.light);

      expect(lightStyle.statusBarColor, Colors.transparent);
      expect(lightStyle.statusBarIconBrightness, Brightness.dark);
      expect(lightStyle.systemNavigationBarIconBrightness, Brightness.dark);
    });
  });
}
