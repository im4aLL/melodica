import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodica/app/theme/melodica_colors.dart';
import 'package:melodica/app/theme/melodica_theme.dart';
import 'package:melodica/app/theme/melodica_typography.dart';
import 'package:melodica/core/fixtures/mock_fixtures.dart';
import 'package:melodica/core/models/album_palette.dart';
import 'package:melodica/core/models/download_item.dart';
import 'package:melodica/core/models/track.dart';

double _contrastRatio(Color a, Color b) {
  final double l1 = a.computeLuminance();
  final double l2 = b.computeLuminance();
  final double brightest = math.max(l1, l2);
  final double darkest = math.min(l1, l2);

  return (brightest + 0.05) / (darkest + 0.05);
}

void main() {
  group('MelodicaTheme & Design Tokens', () {
    test('dark and light themes suppress stock Material chrome', () {
      final ThemeData dark = MelodicaTheme.dark();
      final ThemeData light = MelodicaTheme.light();

      for (final ThemeData theme in <ThemeData>[dark, light]) {
        expect(theme.splashFactory, NoSplash.splashFactory);
        expect(theme.splashColor, Colors.transparent);
        expect(theme.highlightColor, Colors.transparent);
        expect(theme.cardTheme.elevation, 0);
        expect(theme.appBarTheme.elevation, 0);
        expect(theme.floatingActionButtonTheme.elevation, 0);
        expect(theme.bottomSheetTheme.elevation, 0);
        expect(theme.extension<MelodicaColors>(), isNotNull);
      }

      expect(dark.brightness, Brightness.dark);
      expect(light.brightness, Brightness.light);
    });

    test('withAccent meets WCAG AA (>= 4.5:1) across all palettes in both modes', () {
      for (final AlbumPalette palette in MockFixtures.palettes) {
        final MelodicaColors dark =
            MelodicaColors.dark.withAccent(palette.primaryAccent);
        final MelodicaColors light =
            MelodicaColors.light.withAccent(palette.primaryAccent);

        expect(
          _contrastRatio(dark.accent, dark.surface),
          greaterThanOrEqualTo(4.5),
          reason: '${palette.label} dark surface contrast',
        );
        expect(
          _contrastRatio(dark.accent, dark.background),
          greaterThanOrEqualTo(4.5),
          reason: '${palette.label} dark background contrast',
        );
        expect(
          _contrastRatio(light.accent, light.surface),
          greaterThanOrEqualTo(4.5),
          reason: '${palette.label} light surface contrast',
        );
        expect(
          _contrastRatio(light.accent, light.background),
          greaterThanOrEqualTo(4.5),
          reason: '${palette.label} light background contrast',
        );
      }
    });

    test('colorScheme.onError is decoupled from dynamic onAccent', () {
      final ThemeData lightWithBrightAccent = MelodicaTheme.light(
        accentOverride: const Color(0xFFF0B45A),
      );
      final ThemeData darkWithBrightAccent = MelodicaTheme.dark(
        accentOverride: const Color(0xFFF0B45A),
      );

      expect(
        lightWithBrightAccent.colorScheme.onError,
        MelodicaColors.light.onError,
      );
      expect(
        darkWithBrightAccent.colorScheme.onError,
        MelodicaColors.dark.onError,
      );
    });

    test('MelodicaColors.lerp interpolates and handles non-matching type', () {
      final MelodicaColors mid =
          MelodicaColors.dark.lerp(MelodicaColors.light, 0.5);

      expect(mid.brightness, Brightness.light);
      expect(
        MelodicaColors.dark.lerp(null, 0.5),
        equals(MelodicaColors.dark),
      );
    });

    test('timestamp typography enables tabular figures', () {
      expect(
        MelodicaTypography.timestamp.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
      expect(
        MelodicaTypography.timestampLarge.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
    });
  });

  group('MockFixtures & Domain Models', () {
    test('downloads fixture covers all 5 lifecycle statuses', () {
      final Set<DownloadStatus> statuses =
          MockFixtures.downloads.map((DownloadItem item) => item.status).toSet();

      expect(statuses, containsAll(DownloadStatus.values));
      expect(statuses.length, 5);
    });

    test('fixture lists are unmodifiable', () {
      expect(
        () => MockFixtures.tracks.add(MockFixtures.tracks.first),
        throwsUnsupportedError,
      );
      expect(
        () => MockFixtures.playlists.add(MockFixtures.playlists.first),
        throwsUnsupportedError,
      );
      expect(
        () => MockFixtures.downloads.add(MockFixtures.downloads.first),
        throwsUnsupportedError,
      );
      expect(
        () => MockFixtures.playlists.first.trackIds.add('x'),
        throwsUnsupportedError,
      );
    });

    test('paletteById resolves known, unknown, and null IDs', () {
      expect(
        MockFixtures.paletteById('amber_dusk').id,
        'amber_dusk',
      );
      expect(
        MockFixtures.paletteById('non_existent').id,
        MockFixtures.palettes.first.id,
      );
      expect(
        MockFixtures.paletteById(null).id,
        MockFixtures.palettes.first.id,
      );
    });

    test('track helpers handle albumArtist fallback and duration edge cases', () {
      final Track trackWithAlbumArtist = MockFixtures.tracks[2];
      final Track looseTrack = MockFixtures.tracks[3];
      final Track whitespaceAlbumArtist = Track(
        id: 'ws',
        fileName: 'ws.mp3',
        title: 'WS',
        artist: 'Solo Artist',
        albumArtist: '   ',
        album: 'Singles',
        duration: const Duration(hours: 1, minutes: 4, seconds: 5),
        dateAdded: DateTime(2026, 11, 29),
      );

      expect(trackWithAlbumArtist.effectiveAlbumArtist, 'Klara Lindqvist');
      expect(looseTrack.effectiveAlbumArtist, 'Klara Lindqvist');
      expect(whitespaceAlbumArtist.effectiveAlbumArtist, 'Solo Artist');
      expect(whitespaceAlbumArtist.formattedDuration, '1:04:05');
      expect(Track.formatDuration(Duration.zero), '0:00');
      expect(Track.formatDuration(const Duration(seconds: -5)), '0:00');
    });
  });
}
