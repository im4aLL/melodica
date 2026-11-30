import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ionicons/ionicons.dart';
import 'package:melodica/app/design_system_showcase.dart';
import 'package:melodica/app/theme/melodica_colors.dart';
import 'package:melodica/app/theme/melodica_theme.dart';
import 'package:melodica/core/fixtures/mock_fixtures.dart';
import 'package:melodica/core/models/album_palette.dart';
import 'package:melodica/core/widgets/artwork_frame.dart';
import 'package:melodica/core/widgets/editorial_header.dart';
import 'package:melodica/core/widgets/empty_error_state.dart';
import 'package:melodica/core/widgets/melodica_bottom_sheet.dart';
import 'package:melodica/core/widgets/pressable_scale.dart';
import 'package:melodica/core/widgets/translucent_surface.dart';

/// Valid 1x1 transparent PNG bytes for testing [ImageProvider] rendering.
final Uint8List _validPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
);

void main() {
  testWidgets('DesignSystemShowcase toggles theme and switches dynamic palettes',
      (WidgetTester tester) async {
    ThemeMode mode = ThemeMode.dark;
    AlbumPalette selectedPalette = MockFixtures.palettes.first;

    await tester.pumpWidget(
      StatefulBuilder(
        builder: (BuildContext context, StateSetter setState) {
          return MaterialApp(
            themeMode: mode,
            theme: MelodicaTheme.light(
              accentOverride: selectedPalette.primaryAccent,
            ),
            darkTheme: MelodicaTheme.dark(
              accentOverride: selectedPalette.primaryAccent,
            ),
            home: DesignSystemShowcase(
              isDarkMode: mode == ThemeMode.dark,
              onToggleTheme: () {
                setState(() {
                  mode = mode == ThemeMode.dark
                      ? ThemeMode.light
                      : ThemeMode.dark;
                });
              },
              selectedPalette: selectedPalette,
              onSelectPalette: (AlbumPalette palette) {
                setState(() {
                  selectedPalette = palette;
                });
              },
            ),
          );
        },
      ),
    );

    expect(find.text('Melodica'), findsOneWidget);
    expect(find.text('Light'), findsOneWidget);

    await tester.tap(find.text('Amber Dusk'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();

    expect(find.text('Dark'), findsOneWidget);
  });

  testWidgets('DesignSystemShowcase opens and dismisses custom bottom sheet', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: MelodicaTheme.dark(),
        home: DesignSystemShowcase(
          isDarkMode: true,
          onToggleTheme: () {},
          selectedPalette: MockFixtures.palettes.first,
          onSelectPalette: (_) {},
        ),
      ),
    );

    final Finder buttonFinder = find.text('Open Custom Bottom Sheet');
    await tester.ensureVisible(buttonFinder);
    await tester.tap(buttonFinder);
    await tester.pumpAndSettle();

    expect(find.text('Custom Sheet Primitive'), findsOneWidget);

    await tester.tap(find.text('Dismiss'));
    await tester.pumpAndSettle();

    expect(find.text('Custom Sheet Primitive'), findsNothing);
  });

  testWidgets('context.melodicaColors falls back to dark when unregistered', (
    WidgetTester tester,
  ) async {
    late MelodicaColors resolved;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (BuildContext context) {
            resolved = context.melodicaColors;
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    expect(resolved, equals(MelodicaColors.dark));
  });

  testWidgets('Core UI primitives render branches and respond to interactions', (
    WidgetTester tester,
  ) async {
    bool tapped = false;
    bool actionCalled = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: <Widget>[
                const EditorialHeader(
                  title: 'Library',
                  subtitle: '10 tracks',
                  includeTopSafeArea: false,
                ),
                PressableScale(
                  onTap: () => tapped = true,
                  child: TranslucentSurface(
                    enableBlur: true,
                    tintColor: const Color(0xFF7C9CFF),
                    child: ArtworkFrame(
                      size: 80,
                      imageProvider: MemoryImage(_validPngBytes),
                    ),
                  ),
                ),
                ArtworkFrame(
                  size: 48,
                  imageProvider: MemoryImage(Uint8List(0)),
                ),
                const PressableScale(
                  child: SizedBox(width: 24, height: 24),
                ),
                MelodicaBottomSheet(
                  subtitle: 'Subtitle without title',
                  child: const Text('Sheet Body'),
                ),
                EmptyErrorState(
                  icon: Ionicons.ban,
                  title: 'Nothing Found',
                  message: 'Try another query.',
                  isError: true,
                  actionLabel: 'Retry',
                  onAction: () => actionCalled = true,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.pump();

    expect(find.text('Library'), findsOneWidget);
    expect(find.text('10 tracks'), findsOneWidget);
    expect(find.text('Subtitle without title'), findsOneWidget);
    expect(find.text('Sheet Body'), findsOneWidget);
    expect(find.byIcon(Ionicons.musicalNote), findsOneWidget);

    await tester.tap(find.byType(PressableScale).first);
    expect(tapped, isTrue);

    await tester.tap(find.text('Retry'));
    expect(actionCalled, isTrue);
  });

  testWidgets('PressableScale resets pressed state if disabled mid-press', (
    WidgetTester tester,
  ) async {
    bool enabled = true;
    late StateSetter rebuild;

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (BuildContext context, StateSetter setState) {
            rebuild = setState;
            return Center(
              child: PressableScale(
                onTap: enabled ? () {} : null,
                child: const SizedBox(width: 80, height: 40),
              ),
            );
          },
        ),
      ),
    );

    final TestGesture gesture = await tester.startGesture(
      tester.getCenter(find.byType(PressableScale)),
    );
    await tester.pump();

    AnimatedScale scaleWidget = tester.widget(find.byType(AnimatedScale));
    expect(scaleWidget.scale, lessThan(1.0));

    rebuild(() {
      enabled = false;
    });
    await tester.pump();

    scaleWidget = tester.widget(find.byType(AnimatedScale));
    expect(scaleWidget.scale, 1.0);

    await gesture.up();
  });
}
