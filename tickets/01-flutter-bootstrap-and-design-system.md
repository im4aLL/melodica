# 01 - Flutter Bootstrap & Custom Design System

- **Status**: Todo
- **Phase**: Phase 1 - UI
- **Depends On**: None

## Goal

Bootstrap the Melodica Flutter project for Android (`com.melodica.app`), establish the feature-first folder structure, define the custom atmospheric/minimalist design system (dark-first with optional light mode), and create rich mock fixtures to power all Phase 1 UI screens.

## Scope / Tasks

- [ ] Initialize Flutter project with application ID `com.melodica.app`, app name `Melodica`, Android `minSdk` 29 (Android 10), and modern targetSdk (API 35).
- [ ] Establish the initial folder structure under `lib/` (`app/`, `core/`, `features/library/`, `features/player/`, `features/playlists/`, `features/search/`, `features/downloads/`, `features/settings/`).
- [ ] Create centralized design tokens (`colors`, `typography` with geometric display + clean body font and tabular numerals for timestamps, `spacing`, `radii`, `motion`).
- [ ] Configure custom `ThemeData` for Dark (default) and Light modes that suppresses stock Material chrome (`NoSplash.splashFactory`, custom surface colors, hairline borders, no elevation shadows, no FAB styling).
- [ ] Build core reusable UI primitives: custom editorial screen header, translucent surface/card container, custom artwork frame with refined missing-art placeholder, subtle opacity/scale pressable widget, custom bottom sheet wrapper, and custom empty/error state view.
- [ ] Create realistic mock data fixtures (mock tracks with varied artists/albums/loose songs, mock playlists, mock queue, mock downloads in all 5 statuses, and mock album-art accent palettes).

## Acceptance Criteria

- App builds and launches cleanly on Android emulator and Pixel 7 Pro as `Melodica` (`com.melodica.app`).
- Visual design tokens and reusable components render cleanly in both Dark and Light themes without stock Material ripples, elevation shadows, or stock AppBars.
- `flutter analyze` passes with zero warnings.

## Out of Scope

- No real SQLite database, file scanning, audio playback, or network calls.
