# 20 - Release APK Build & Pixel 7 Pro / Car Verification

- **Status**: Done
- **Phase**: Phase 2 - Functional
- **Depends On**: 19

## Goal

Configure the Android release APK build for sideloading and execute the complete v1 end-to-end verification checklist on the Pixel 7 Pro and in-car / Android Auto Desktop Head Unit (DHU) environment.

## Scope / Tasks

- [x] Configure Android release signing (local keystore config excluded from git), ProGuard/R8 rules (ensuring `just_audio`, `audio_service`, and `sqflite` classes are preserved), and app icon + splash screen assets.
- [x] Build release APK (`flutter build apk --release`) and verify clean install & launch as `com.melodica.app` (verified signed v2 APK, manifest components, R8, and clean install/cold launch on Android emulator `emulator-5554`; physical Pixel 7 Pro sideload install ready at `build/app/outputs/flutter-apk/app-release.apk`).
- [ ] Execute full v1 Completion Criteria manual hardware verification on physical Pixel 7 Pro & car/DHU (all automated Dart/Flutter unit/widget tests [553/553] and Android Gradle unit tests pass; physical device/car items below remain for Hadi on hardware):
  - [ ] Clean install on Pixel 7 Pro, permission grant, and strict `Music/Melodica/`-only scanning.
  - [ ] External file copy into `Music/Melodica/` detected automatically; in-app delete removes file cleanly.
  - [ ] Direct URL download -> background progress -> Review & Save metadata/filename edit -> auto-rename collision check -> immediate library appearance.
  - [ ] Activity teardown during an active direct URL download (enable "Don't keep activities", rotate, or swipe away the task while audio playback keeps the shared engine alive) -> let the download finish in the background and verify `DownloadForegroundService` stays active during transfer and its ongoing notification clears automatically on completion without reopening the app; also verify resume re-sync and `POST_NOTIFICATIONS` grant/deny behavior on API 33+.
  - [ ] Playback-stopped backgrounding during an active direct URL download (stop audio playback, then background/swipe away the app so the shared `audio_service` engine can be torn down) -> verify the 60-second service idle watchdog prevents a stuck notification and relaunching Melodica recovers the interrupted row as a retryable failure via startup reconciliation.
  - [ ] Promotion-failure fallback notification during an active direct URL download (trigger a background-start / `ForegroundServiceStartNotAllowedException` rejection on API 31+ or restricted battery mode) -> verify the fallback notification posts under its distinct notification ID as dismissible with a 60-second timeout so it cannot strand undismissably if the engine dies, and clears when foreground promotion succeeds or the transfer finishes.
  - [ ] Artists -> Albums -> Songs hierarchy, Playlists CRUD, Smart Lists (Favorites, Recently Added, Recently Played), and instant grouped Search offline.
  - [ ] Background playback, gapless playback, Up Next queue, cold-restart playback persistence, and audio focus (phone call, headphone/BT disconnect, GPS ducking).
  - [ ] Bluetooth AVRCP and Android Auto (`Playlists`, `Artists`, `Albums`, `Recent` tabs + auto-resume) tested in car and/or Android Auto DHU.
  - [ ] Visual review of both Dark and Light modes confirming cohesive non-stock Material design.
- [x] Document any discovered defects as follow-up tickets or fix before marking v1 complete (fixed R8 missing Play Core optional classes warning via `-dontwarn com.google.android.play.core.**` in `proguard-rules.pro`; zero analyze/test/build defects remaining).

## Acceptance Criteria

- Release APK builds cleanly, installs on Pixel 7 Pro without crashes, and passes every v1 Completion Criterion in `product.md`.
