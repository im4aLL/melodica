# iOS Build Implementation Plan

## Goal

Bring Melodica to iOS with feature parity for local library scanning and importing, direct audio downloads, embedded metadata and artwork extraction, background and lock-screen playback, and platform-appropriate UI copy - while keeping the existing Android implementation intact.

## Mental Map & Architecture

Melodica already isolates most platform behavior behind three Dart interfaces plus `AudioSessionController`:

1. `MediaStorageGateway` (`lib/core/platform/media_storage/media_storage_gateway.dart`) - Currently only `AndroidMediaStorageGateway` exists, using Android Scoped Storage / `MediaStore` / SAF on `Music/Melodica/`.
2. `MetadataService` (`lib/core/platform/metadata/metadata_service.dart`) - Currently `AndroidMetadataService` is already a pure `MethodChannel` client (`com.melodica.app/metadata`) with no Android-only Dart logic, backed natively on Android by Kotlin (`MetadataHandler.kt` and `Id3v2TagWriter.kt`).
3. `DownloadNotificationService` (`lib/core/platform/downloads/download_notification_service.dart`) - Currently `AndroidDownloadNotificationService` is wired in `lib/main.dart`, though `NoopDownloadNotificationService` already exists.
4. `AudioSessionController` (`lib/core/platform/audio_engine/just_audio_session_controller.dart`) - Uses `just_audio`, `audio_session`, and `audio_service`, which all support iOS, but `JustAudioSessionController` instantiates `MelodicaAudioHandler` with default `const AudioSourceResolver()` and `const CarArtworkUriResolver()`, which currently emit Android `content://` / `android.resource://` URIs and accept Android-only formats (`.ogg`, `.opus`).

Because there is currently no `ios/` directory in the repository, the iOS port has three layers:
- **iOS Runner & Capabilities:** Generate `ios/`, set deployment target to iOS 15.0+, configure bundle ID (`com.melodica.app`), signing, and `Info.plist` (`UIBackgroundModes` for `audio`, `UIFileSharingEnabled`, `LSSupportsOpeningDocumentsInPlace`).
- **iOS Platform Implementations:** Implement `IosMediaStorageGateway` (app `Documents/` folder + Swift `UIDocumentPickerViewController` bridge), `MetadataHandler.swift` (`AVURLAsset` tag/artwork reader on the existing `com.melodica.app/metadata` channel), container-safe path handling for iOS sandbox UUID changes, and `Platform.isIOS` wiring in `lib/main.dart`.
- **Cross-Platform Audio & UI Polish:** Inject `file://` artwork URI resolution on iOS for `MPNowPlayingInfoCenter`, guard against `AVPlayer`-unsupported formats (`.ogg`, `.opus`) in playback and downloads, replace hardcoded Android strings (`Music/Melodica/`, `Internal Storage / Music / Melodica`, Android App Settings, Android Auto) with platform-aware labels, and add unit/widget tests.

### Key Architectural Decisions

- **Target iOS 15.0+:** Required for modern Swift APIs used in this plan without `#available` fallback boilerplate - specifically `UniformTypeIdentifiers` (`UTType.audio` in `UIDocumentPickerViewController`, iOS 14.0+) and Swift concurrency `AVURLAsset.load(_:)` (iOS 15.0+), while still covering iPhone 6s and newer.
- **Use `Documents/` exposed to the Files app as iOS's watched folder:** iOS apps are sandboxed and cannot access a shared `Music/Melodica/` folder. Enabling `UIFileSharingEnabled` and `LSSupportsOpeningDocumentsInPlace` exposes Melodica's `Documents/` directory directly in the iOS Files app (`On My iPhone > Melodica`), matching Melodica's local-first folder model without needing a runtime storage permission prompt.
- **Keep track identity and cached paths resilient to iOS container UUID changes:** On iOS, `/var/mobile/Containers/Data/Application/<UUID>/` changes across Xcode rebuilds, TestFlight updates, and App Store updates. Because `deriveDeterministicTrackId()` hashes `filePath` and `LibrarySyncService` matches tracks by exact `filePath` (cascading deletes to `playlist_tracks` on mismatch), storing raw absolute iOS paths as identity would wipe playlists, favorites, play counts, and custom metadata on every app update. On iOS, derive `Track.id` from the path relative to `Documents/`, match existing tracks by relative path/ID during sync, and rebase persisted `filePath` (under `Documents/`) and `artworkCachePath` (under `artwork_cache/`) to the current sandbox container root on startup/sync.
- **Hybrid Dart + minimal Swift for `IosMediaStorageGateway`:** Directory scanning, collision-safe file commits, and file deletion in `Documents/` can be written cleanly in Dart (`path_provider` + `dart:io`), keeping native Swift limited to `UIDocumentPickerViewController` and opening iOS App Settings (`UIApplication.openSettingsURLString`). Because `pickLocalAudioFiles` and `importPickedAudioFiles` are two separate MethodChannel calls, `MediaStorageHandler.swift` must retain the picked security-scoped `URL` instances in memory between calls, wrap access in `startAccessingSecurityScopedResource()` / `stopAccessingSecurityScopedResource()`, and coordinate reads with `NSFileCoordinator` (so iCloud Drive files download on demand).
- **Reuse the existing `com.melodica.app/metadata` Dart client + Swift `AVURLAsset` handler:** `AndroidMetadataService` has no Android-specific Dart code and can be reused directly (or extracted to a shared `PlatformChannelMetadataService`) while `MetadataHandler.swift` implements `readMetadata` (`commonMetadata` for title/artist/album/artwork plus format-specific ID3/MP4/iTunes metadata for `albumArtist`, `trackNumber`, and `discNumber`, returning artwork bytes via `FlutterStandardTypedData`). For `writeMetadata`, returning `false` initially lets `DownloadSaveCoordinator` persist `has_custom_metadata` in SQLite (already supported by `MetadataService.writeMetadata`), with optional native tag writing added later if needed.
- **Inject `file://` artwork URIs on iOS:** `MPNowPlayingInfoCenter` (used by `audio_service` on iOS) cannot resolve Android `content://` or `android.resource://` URIs from `CarArtworkUriResolver`. Pass a platform-configured `CarArtworkUriResolver` / `AudioSourceResolver` from `lib/main.dart` into `JustAudioSessionController` (and `CarMediaBrowseCatalog`) so iOS emits `file://` URIs pointing to `artwork_cache/` (and `null` when missing) without breaking `const` defaults or host-OS unit tests.
- **Defer CarPlay and background `URLSession` downloads:** CarPlay requires an Apple CarPlay audio entitlement and `CPTemplateApplicationSceneDelegate`, and `HttpAudioDownloader` uses `dart:io` `HttpClient`. Both are cleanly separable from getting the core iOS app building and playing reliably.

### Proposed File Layout

**iOS (`ios/Runner/`):**
- `Info.plist` - `UIBackgroundModes` (`audio`), `UIFileSharingEnabled`, `LSSupportsOpeningDocumentsInPlace`.
- `AppDelegate.swift` - Registers `MediaStorageHandler` (`com.melodica.app/media_storage`) and `MetadataHandler` (`com.melodica.app/metadata`).
- `MediaStorageHandler.swift` - `UIDocumentPickerViewController` multi-file audio import (with retained security-scoped `URL` cache + `NSFileCoordinator`) and `openAppPermissionSettings`.
- `MetadataHandler.swift` - `AVURLAsset` metadata (`title`, `artist`, `albumArtist`, `album`, `trackNumber`, `discNumber`, `durationMs`, `artworkBytes`, `artworkMimeType`) extraction.

**Flutter (`lib/`):**
- `lib/core/platform/media_storage/ios_media_storage_gateway.dart` - `MediaStorageGateway` implementation backed by `Documents/` + `com.melodica.app/media_storage`.
- `lib/core/models/track_id.dart` & `lib/features/library/library_sync_service.dart` - Container-relative iOS track identity and path rebasing for `filePath` and `artworkCachePath`.
- `lib/core/platform/metadata/` - Reuse `AndroidMetadataService` or extract shared `PlatformChannelMetadataService` for `com.melodica.app/metadata`.
- `lib/main.dart` - Platform factory selecting iOS vs Android gateways, `NoopDownloadNotificationService` on iOS, and iOS-configured `AudioSourceResolver` / `CarArtworkUriResolver`.
- `lib/core/platform/audio_engine/car_artwork_uri_resolver.dart`, `audio_source_resolver.dart`, `just_audio_session_controller.dart`, & `lib/features/downloads/audio_url_validator.dart` - iOS `file://` artwork URI injection and `.ogg`/`.opus` format guardrails.
- UI & download feedback files (`library_tab_screen.dart`, `widgets/library_state_views.dart`, `widgets/library_feedback.dart`, `widgets/import_local_audio_sheet.dart`, `widgets/delete_track_dialog.dart`, `playlist_detail_screen.dart`, `settings_screen.dart`, `downloads_tab_screen.dart`, `widgets/review_and_save_sheet.dart`, `download_save_coordinator.dart`, `direct_audio_download_manager.dart`, `live_download_task_backend.dart`) - Use `watchedDirectoryLabel` and platform-aware labels.

---

## Incremental Milestones

Each milestone produces an independently buildable and verifiable step on an iOS Simulator or physical iPhone.

### Milestone 1: Scaffold `ios/` Runner and Boot App on iOS Simulator

**Observable outcome:** Melodica compiles for iOS (`flutter build ios --no-codesign` / `flutter run`), launches on the iOS Simulator without `MissingPluginException`, initializes SQLite, and renders all tabs.

**Smallest implementation required:**
- Run `flutter create --platforms=ios --org com.melodica .` (verifying `lib/`, `pubspec.yaml`, and `android/` are untouched, and confirming `PRODUCT_BUNDLE_IDENTIFIER` is `com.melodica.app`).
- Update `ios/Runner/Info.plist` with bundle display name (`Melodica`), `UIBackgroundModes` (`audio`), `UIFileSharingEnabled` (`YES`), and `LSSupportsOpeningDocumentsInPlace` (`YES`).
- Set minimum iOS deployment target to **iOS 15.0** in `ios/Podfile` and `ios/Runner.xcodeproj/project.pbxproj`, and run `pod install`.
- Add temporary `Platform.isIOS` wiring in `lib/main.dart` using `NoopDownloadNotificationService` and stubbed/minimal iOS gateways so `main()` does not invoke Android-only channels on startup.

**How to verify:**
- Run `flutter analyze` and `flutter test` to confirm no regressions.
- Run `flutter run` targeting an iOS Simulator and navigate across Library, Playlists, Search, Downloads, and Settings without runtime exceptions.

**Deliberately deferred:**
- File scanning, document picker, metadata extraction, lock-screen artwork, and UI copy cleanup.

---

### Milestone 2: iOS Local Library Scanning, Import, Deletion, and Container-Safe Paths (`IosMediaStorageGateway`)

**Observable outcome:** Audio files placed in Melodica's `Documents/` folder (via the iOS Files app or the in-app Import Audio sheet) are discovered on scan, playable in the library, survive an app rebuild/container UUID change without losing playlists or favorites, and are deletable from disk.

**Smallest implementation required:**
- Implement `IosMediaStorageGateway` (`lib/core/platform/media_storage/ios_media_storage_gateway.dart`):
  - `watchedDirectoryLabel` returning `'Files > Melodica'` (or `'On My iPhone > Melodica'`).
  - `checkPermissionStatus()` / `requestPermission()` returning `MediaPermissionStatus.granted` (app-sandboxed `Documents/` requires no runtime permission).
  - `scanWatchedFolder()` scanning `getApplicationDocumentsDirectory()` for iOS-supported audio extensions (`.mp3`, `.m4a`, `.flac`, `.wav`) and returning `ScannedAudioFile` records with `filePath`, `fileName`, `fileSizeBytes`, `dateAdded`, `lastModified`, and `mimeType`.
  - `commitStagedFile()` moving/copying staged files into `Documents/` with collision-safe naming (`track (1).mp3`).
  - `deleteFile()` deleting the file at `filePath` inside `Documents/` (validating it resolves within `Documents/`).
- Implement container-safe iOS track identity and path rebasing in `track_id.dart` / `library_sync_service.dart` (and startup hydration):
  - Derive iOS `Track.id` from the path relative to `Documents/` rather than the ephemeral sandbox container UUID.
  - Match existing tracks by relative path/ID during `LibrarySyncService.sync()` and rebase persisted `filePath` (and `artworkCachePath` in `artwork_cache/`) to the current container root so app updates never orphan playback or cascade-delete `playlist_tracks`.
- Implement `MediaStorageHandler.swift` in `ios/Runner/` registered on `com.melodica.app/media_storage`:
  - `pickLocalAudioFiles`: presents `UIDocumentPickerViewController(forOpeningContentTypes: [.audio], asCopy: false)` with `allowsMultipleSelection = true`, caches the returned security-scoped `URL`s by URI string, inspects metadata/size via `startAccessingSecurityScopedResource()`, and returns `PickedLocalAudioFile` maps (`uri`, `fileName`, `fileSizeBytes`, `isSupported`, `canDeleteSource`, `mimeType`).
  - `importPickedAudioFiles`: resolves cached security-scoped `URL`s, skips files already inside `Documents/` (`skippedAlreadyInLibraryCount`), copies supported files into `Documents/` via `NSFileCoordinator` with collision-safe naming, optionally attempts coordinated source deletion when `deleteSourcesAfterImport` is true, and releases cached URLs.
  - `openAppPermissionSettings`: opens `UIApplication.openSettingsURLString`.
- Wire `IosMediaStorageGateway` in `lib/main.dart` when `Platform.isIOS`.
- Add unit tests for `IosMediaStorageGateway` (scanning, collision-safe commits, deletion, and container UUID relocation/rebasing in `LibrarySyncService`).

**How to verify:**
- Drop an `.mp3` and `.m4a` into the simulator/device Files app under Melodica, tap Rescan Library, confirm tracks appear and play.
- Use "Import Local Audio" to pick a file from iCloud Drive / Files, confirm it copies into `Documents/` and plays.
- Add a track to a playlist and mark it favorite, rebuild/relaunch the app on Simulator (triggering a new sandbox container UUID), rescan, and confirm the track still plays and remains in the playlist/favorites.
- Delete a track from the overflow menu and confirm the file is removed from `Documents/`.

**Deliberately deferred:**
- Embedded metadata/artwork extraction (tracks initially fall back to filename metadata).

---

### Milestone 3: Background Audio, Lock-Screen Controls, and `file://` Artwork URIs

**Observable outcome:** Audio continues playing when Melodica is backgrounded or the iPhone screen locks, and the iOS Lock Screen / Control Center shows track title, artist, album, and cover art with working play, pause, next, previous, and seek controls.

**Smallest implementation required:**
- Update `CarArtworkUriResolver` (`lib/core/platform/audio_engine/car_artwork_uri_resolver.dart`) with a configurable mode (e.g. `useFileUris: bool`, defaulting to `false` for Android/existing tests) so on iOS:
  - Cached artwork paths in `artwork_cache/` resolve to `Uri.file(artworkCachePath)` instead of `content://com.melodica.app.artwork/cache/...`.
  - Missing artwork returns `null` (or a `file://` fallback image) instead of `content://com.melodica.app.artwork/fallback`.
- Pass the platform-configured `AudioSourceResolver` (and `CarArtworkUriResolver`) from `lib/main.dart` into `JustAudioSessionController` -> `MelodicaAudioHandler` (and `CarMediaBrowseCatalog`).
- Verify `JustAudioSessionController` (`lib/core/platform/audio_engine/just_audio_session_controller.dart`) and `AudioFocusManager` (`audio_session`) initialize cleanly on iOS without relying on Android notification channels or `androidBrowsableRootExtras`.
- Add unit tests covering `CarArtworkUriResolver` and `AudioSourceResolver` in iOS `file://` mode.

**How to verify:**
- Play a track with cached artwork on a physical iPhone (or Simulator Lock Screen), press the side button / background the app, and confirm uninterrupted playback plus Lock Screen & Control Center metadata, artwork, and scrubbing.
- Verify interruptions (e.g. another audio source or headphone disconnect) pause/duck cleanly via `audio_session`.

**Deliberately deferred:**
- CarPlay integration.

---

### Milestone 4: Native iOS Metadata & Artwork Extraction (`MetadataHandler.swift`)

**Observable outcome:** Imported and downloaded `.mp3`, `.m4a`, `.flac`, and `.wav` files populate accurate title, artist, album artist, album, track/disc numbers, duration, and embedded cover art automatically on iOS.

**Smallest implementation required:**
- Implement `MetadataHandler.swift` in `ios/Runner/` on `com.melodica.app/metadata`:
  - `readMetadata`: load `AVURLAsset(url:)` asynchronously off the main thread, extract `durationMs` from `asset.load(.duration)`, read `commonMetadata` (`title`, `artist`, `albumName`, `artwork`) plus format-specific metadata (`asset.load(.metadata)` for ID3 `TPE2`/`TRCK`/`TPOS` and MP4/iTunes `aART`/`trkn`/`disk`) for `albumArtist`, `trackNumber`, and `discNumber`, detect `artworkMimeType`, wrap cover art bytes in `FlutterStandardTypedData(bytes:)`, and return the exact map shape expected by `AndroidMetadataService.fromMap`.
  - `writeMetadata`: initially return `false` so `DownloadSaveCoordinator` gracefully persists `has_custom_metadata = true` in SQLite without failing the save flow.
- Reuse the existing `com.melodica.app/metadata` Dart client in `lib/main.dart` for `Platform.isIOS` (optionally extracting/renaming `AndroidMetadataService` to `PlatformChannelMetadataService` with a typealias or keeping it clean without duplicating Dart code).

**How to verify:**
- Import `.mp3`, `.m4a`, and `.flac` tracks with embedded tags (including album artist, track/disc numbers, and cover art), rescan, and verify Library, Album Detail, and Now Playing display all fields and extracted palettes accurately.
- Download a track, edit its tags in Review & Save, confirm save succeeds and custom metadata persists in the library across rescans.

**Deliberately deferred:**
- Writing edited tags back into `.mp3`/`.m4a` file bytes on iOS.

---

### Milestone 5: Audio Format Guardrails, Platform-Aware UI Copy, Tests, and Release Prep

**Observable outcome:** The iOS UI contains no Android-specific paths or instructions, downloads identify as iOS, unsupported iOS audio formats (`.ogg`, `.opus`) are rejected or handled gracefully with clear feedback, and automated tests cover the iOS-specific behaviors.

**Smallest implementation required:**
- Replace hardcoded `'Music/Melodica/'`, `'Internal Storage / Music / Melodica'`, and `'Open Android App Settings...'` strings with `MediaStorageGateway.watchedDirectoryLabel` and platform-aware copy across:
  - Library: `library_tab_screen.dart`, `widgets/library_state_views.dart`, `widgets/library_feedback.dart`, `widgets/import_local_audio_sheet.dart`, `widgets/delete_track_dialog.dart`.
  - Playlists & Settings: `playlist_detail_screen.dart`, `settings_screen.dart` (also hide `_AndroidAutoNoteBlock` on iOS).
  - Downloads: `downloads_tab_screen.dart`, `widgets/review_and_save_sheet.dart`, `download_save_coordinator.dart`, `direct_audio_download_manager.dart`, `live_download_task_backend.dart`.
- Update `HttpAudioDownloader` (`lib/features/downloads/http_audio_downloader.dart`) `User-Agent` to `'Melodica/1.0 (iOS)'` when `Platform.isIOS`.
- Restrict `.ogg` and `.opus` on iOS across `AudioSourceResolver`, `AudioUrlValidator`, `HttpAudioDownloader`, and empty-state format copy (since `AVPlayer` does not natively decode Ogg Vorbis or Opus in `.ogg`/`.opus` containers), showing clear unsupported-format feedback instead of failing silently.
- Add unit and widget tests for iOS format validation, iOS `User-Agent`, platform-aware UI copy, and hiding Android Auto settings on iOS.
- Configure App Icons (`ios/Runner/Assets.xcassets/AppIcon.appiconset`) and Launch Screen storyboard for iOS.

**How to verify:**
- Run `flutter analyze` and `flutter test` with all new and existing tests passing.
- Audit Settings, Library empty/permission views, Playlists empty picker, Import sheet, Delete dialog, and Downloads Review & Save / error states on iOS to confirm no `'Music/Melodica/'`, `'Internal Storage'`, or `'Android'` text appears.
- Attempt to play or download `.mp3`, `.m4a`, `.flac`, `.wav` (succeeds) and `.ogg` / `.opus` (shows clear unsupported-format feedback rather than hanging).
- Run `flutter build ipa` (with Xcode signing configured) and test on a physical iPhone via Xcode / TestFlight.

**Deliberately deferred:**
- `URLSession` background download tasks + `UNUserNotificationCenter` progress notifications for large downloads while the app is suspended.
- CarPlay (`CPTemplateApplicationSceneDelegate` + Apple entitlement).
