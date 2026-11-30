# 20 - Release APK Build & Pixel 7 Pro / Car Verification

- **Status**: Todo
- **Phase**: Phase 2 - Functional
- **Depends On**: 19

## Goal

Configure the Android release APK build for sideloading and execute the complete v1 end-to-end verification checklist on the Pixel 7 Pro and in-car / Android Auto Desktop Head Unit (DHU) environment.

## Scope / Tasks

- [ ] Configure Android release signing (local keystore config excluded from git), ProGuard/R8 rules (ensuring `just_audio`, `audio_service`, and `sqflite` classes are preserved), and app icon + splash screen assets.
- [ ] Build release APK (`flutter build apk --release`) and install cleanly on Pixel 7 Pro as `com.melodica.app`.
- [ ] Execute full v1 Completion Criteria verification from `product.md` Section 11:
  - [ ] Clean install on Pixel 7 Pro, permission grant, and strict `Music/Melodica/`-only scanning.
  - [ ] External file copy into `Music/Melodica/` detected automatically; in-app delete removes file cleanly.
  - [ ] Direct URL download -> background progress -> Review & Save metadata/filename edit -> auto-rename collision check -> immediate library appearance.
  - [ ] Artists -> Albums -> Songs hierarchy, Playlists CRUD, Smart Lists (Favorites, Recently Added, Recently Played), and instant grouped Search offline.
  - [ ] Background playback, gapless playback, Up Next queue, cold-restart playback persistence, and audio focus (phone call, headphone/BT disconnect, GPS ducking).
  - [ ] Bluetooth AVRCP and Android Auto (`Playlists`, `Artists`, `Albums`, `Recent` tabs + auto-resume) tested in car and/or Android Auto DHU.
  - [ ] Visual review of both Dark and Light modes confirming cohesive non-stock Material design.
- [ ] Document any discovered defects as follow-up tickets or fix before marking v1 complete.

## Acceptance Criteria

- Release APK builds cleanly, installs on Pixel 7 Pro without crashes, and passes every v1 Completion Criterion in `product.md`.
