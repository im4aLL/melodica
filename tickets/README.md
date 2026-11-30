# Melodica - Implementation Tickets

This folder contains the ordered v1 implementation tickets derived from `product.md`. Tickets are split into **Phase 1 - UI** (every screen, sheet, and state built first with mock data and zero real storage, playback, or network wiring) and **Phase 2 - Functional** (incremental wiring of real storage, audio playback, downloading, Android Auto, hardening, and tests).

| # | Ticket | Phase | Status | Depends On |
| --- | --- | --- | --- | --- |
| 01 | [Flutter Bootstrap & Custom Design System](01-flutter-bootstrap-and-design-system.md) | Phase 1 - UI | Todo | None |
| 02 | [App Shell, 4-Tab Navigation & Mini-Player UI](02-app-shell-navigation-and-mini-player-ui.md) | Phase 1 - UI | Todo | 01 |
| 03 | [Library Screens UI (Artists -> Albums -> Songs)](03-library-screens-ui.md) | Phase 1 - UI | Todo | 02 |
| 04 | [Now Playing Sheet & Up Next Queue UI](04-now-playing-and-queue-ui.md) | Phase 1 - UI | Todo | 02 |
| 05 | [Playlists, Smart Lists & Picker Sheets UI](05-playlists-and-smart-lists-ui.md) | Phase 1 - UI | Todo | 02, 03 |
| 06 | [Search Screen UI (Grouped Local Results)](06-search-screen-ui.md) | Phase 1 - UI | Todo | 02, 03, 05 |
| 07 | [Downloads Tab & Save-Time Metadata Review UI](07-downloads-and-metadata-review-ui.md) | Phase 1 - UI | Todo | 02 |
| 08 | [Settings Screen & Phase 1 Visual Polish](08-settings-screen-and-ui-polish-review.md) | Phase 1 - UI | Todo | 03, 04, 05, 06, 07 |
| 09 | [SQLite Database Schema & Platform Interfaces](09-sqlite-database-and-repositories.md) | Phase 2 - Functional | Todo | 08 |
| 10 | [Android Permissions & Music/Melodica MediaStore Scanner](10-android-permissions-and-mediastore-scanner.md) | Phase 2 - Functional | Todo | 09 |
| 11 | [Metadata Extraction, Artwork Cache & Live Library](11-metadata-artwork-cache-and-live-library.md) | Phase 2 - Functional | Todo | 10 |
| 12 | [Audio Playback Engine, Notifications & Audio Focus](12-audio-playback-engine-and-focus.md) | Phase 2 - Functional | Todo | 11 |
| 13 | [Up Next Queue Wiring & Playback State Persistence](13-up-next-queue-and-playback-persistence.md) | Phase 2 - Functional | Todo | 12 |
| 14 | [Live Playlists, Smart Lists & Indexed Search](14-playlists-smart-lists-and-live-search.md) | Phase 2 - Functional | Todo | 11, 13 |
| 15 | [Direct URL Background Downloader & Staging](15-direct-url-downloader-and-staging.md) | Phase 2 - Functional | Todo | 09 |
| 16 | [Save-Time Metadata Review & MediaStore Commit](16-save-time-metadata-review-and-mediastore-commit.md) | Phase 2 - Functional | Todo | 10, 11, 15 |
| 17 | [Bluetooth AVRCP & Android Auto Integration](17-bluetooth-avrcp-and-android-auto.md) | Phase 2 - Functional | Todo | 13, 14 |
| 18 | [Settings Persistence & Edge-Case Hardening](18-settings-persistence-and-edge-case-hardening.md) | Phase 2 - Functional | Todo | 14, 16, 17 |
| 19 | [Automated Unit, Widget & Integration Test Suite](19-automated-test-suite.md) | Phase 2 - Functional | Todo | 18 |
| 20 | [Release APK Build & Pixel 7 Pro / Car Verification](20-release-apk-and-device-verification.md) | Phase 2 - Functional | Todo | 19 |
