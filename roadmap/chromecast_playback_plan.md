# Chromecast Playback Implementation Plan

## Goal

Allow users to cast local tracks and queues from Melodica on Android to any Chromecast, Google TV, or Cast-enabled speaker on the same Wi-Fi network, with live transport controls, album artwork, seamless local-to-Cast handoff, and reliable screen-off playback.

## Mental Map & Architecture

Chromecast devices cannot read `file://` or Android `content://` URIs from a phone. Instead, the Cast receiver fetches audio and artwork over HTTP from a URL on the local network. Because Melodica is a local-first music player, Chromecast support has three cooperating parts:

1. **Local HTTP Media Server (Android / Kotlin):** Runs only while a Cast session is active. Serves audio bytes via `ContentResolver` (for `contentUri`) or direct file I/O (for `filePath`) with HTTP `Range` (`206 Partial Content`) support for seeking, plus downscaled artwork from `Track.artworkCachePath`. Protected by a per-session random URL token.
2. **Google Cast Sender Bridge (Android / Kotlin):** Wraps `com.google.android.gms:play-services-cast-framework` and `androidx.mediarouter:mediarouter` using Google's built-in Default Media Receiver (`CC1AD845`, no custom receiver hosting required). Exposes device discovery, connect/disconnect, `RemoteMediaClient` transport/queue commands, volume, and live status streams to Flutter via `MethodChannel` and `EventChannel`.
3. **Cast-Aware Playback Routing (Flutter / Dart):** Integrates at Melodica's existing `AudioSessionController` boundary (`lib/core/platform/audio_engine/audio_session_controller.dart`) so `PlaybackEngineBridge`, the Now Playing screen, mini-player, and queue UI work transparently whether output is local (`just_audio`) or remote (Chromecast).

### Key Architectural Decisions

- **Native Kotlin Cast SDK over third-party Flutter Cast plugins:** Melodica already has cohesive Kotlin platform plugins registered in `android/app/src/main/kotlin/com/melodica/app/MainActivity.kt`. Using the official Android Cast SDK directly avoids plugin lag, supports `RemoteMediaClient` queues reliably, and integrates cleanly with Android foreground services.
- **Melodica-styled device picker sheet:** Rather than forcing `MainActivity` (`AudioServiceActivity`) to migrate to `AppCompat`/`FragmentActivity` for the stock Android `MediaRouteChooserDialog`, expose discovered `MediaRouter.RouteInfo` devices over `EventChannel` and render the Cast picker in a `MelodicaBottomSheet` matching Melodica's visual design.
- **Kotlin HTTP server over Dart `HttpServer`:** Streaming from Kotlin allows direct `ContentResolver.openFileDescriptor` / `openInputStream` access for Scoped Storage `content://` URIs and runs directly inside an Android Foreground Service so Android does not kill sockets when the screen locks.
- **Default Media Receiver (`CC1AD845`):** Supports MP3, AAC/M4A, FLAC, WAV, and OGG/Opus audio, album art, metadata, and native receiver queues without maintaining a hosted web app.

### Proposed File Layout

**Android (`android/app/src/main/kotlin/com/melodica/app/`):**
- `CastOptionsProvider.kt` - Configures Cast SDK with Default Media Receiver (`CC1AD845`) and Cast notification options.
- `CastMediaHttpServer.kt` - Local HTTP server serving `/<token>/track/<trackId>` (with `Range` support and MIME types) and `/<token>/artwork/<trackId>`.
- `CastServerForegroundService.kt` - Foreground service (`mediaPlayback`) + `WifiManager.WifiLock` keeping `CastMediaHttpServer` alive while casting with the screen off.
- `CastSessionHandler.kt` - Platform channel handler (`com.melodica.app/cast`) bridging `MediaRouter`, `CastContext`, `SessionManager`, and `RemoteMediaClient` to Flutter.

**Flutter (`lib/core/platform/cast/` and `lib/features/player/`):**
- `lib/core/platform/cast/cast_models.dart` - Immutable models (`CastDevice`, `CastConnectionState`, `CastPlaybackStatus`).
- `lib/core/platform/cast/cast_gateway.dart` - Platform boundary interface for Cast discovery, connection, and remote media commands.
- `lib/core/platform/cast/android_cast_gateway.dart` - `MethodChannel` / `EventChannel` implementation talking to `CastSessionHandler`.
- `lib/core/platform/audio_engine/routed_audio_session_controller.dart` - Coordinates switching between `JustAudioSessionController` (local) and `AndroidCastGateway` (remote) behind `AudioSessionController`.
- `lib/features/player/widgets/cast_device_sheet.dart` - `MelodicaBottomSheet` showing discovered Chromecast devices, active device status, Cast volume slider, and Disconnect action.

---

## Incremental Milestones

Each milestone produces an independently runnable, observable result on a real Android device and Chromecast on the same Wi-Fi network.

### Milestone 1: Discover and Connect to a Chromecast Device

**Observable outcome:** A Cast button appears in Melodica's player UI. Tapping it opens a `MelodicaBottomSheet` listing real Chromecast/Google TV/Nest devices on the Wi-Fi network. Tapping a device connects (Chime / Cast ready screen appears on the TV/speaker) and updates the Cast button to a connected state; tapping Disconnect ends the session.

**Smallest implementation required:**
- Add `com.google.android.gms:play-services-cast-framework` and `androidx.mediarouter:mediarouter` to `android/app/build.gradle.kts`, plus `ACCESS_NETWORK_STATE` and `ACCESS_WIFI_STATE` permissions and `OPTIONS_PROVIDER_CLASS_NAME` metadata to `android/app/src/main/AndroidManifest.xml`.
- Implement `CastOptionsProvider.kt` with `CastMediaControlIntent.DEFAULT_MEDIA_RECEIVER_APPLICATION_ID`.
- Implement minimal `CastSessionHandler.kt` with discovery (`MediaRouter.Callback`), `connect(routeId)`, `disconnect()`, and a connection-state `EventChannel`, registered in `MainActivity.kt`.
- Add `cast_models.dart`, `cast_gateway.dart`, `android_cast_gateway.dart`, and `cast_device_sheet.dart`.
- Add the Cast icon button to the Now Playing header.

**How to verify:**
- Install debug APK on a physical Android phone on the same Wi-Fi as a Chromecast device.
- Open Now Playing, tap the Cast button, confirm the Chromecast appears in the sheet, tap to connect, verify Cast icon highlights and the receiver launches the Default Media Receiver, then tap Disconnect and verify clean teardown.

**Deliberately deferred:**
- Audio playback, local HTTP server, foreground service, volume slider, and queue sync.

---

### Milestone 2: Cast a Single Local Track with Artwork

**Observable outcome:** While connected to a Chromecast, tapping Play on a local song in Melodica plays that song out of the Chromecast speaker/TV and displays the track's title, artist, album, and artwork on screen.

**Smallest implementation required:**
- Implement `CastMediaHttpServer.kt` bound to the active Wi-Fi IPv4 address on an ephemeral port (`0`) with a per-session random path token.
- Add track streaming route (`/<token>/track/<id>`) reading from `ContentResolver` or `File`, returning correct `Content-Type`, `Content-Length`, `Accept-Ranges: bytes`, and handling `Range: bytes=start-end` (`206 Partial Content`).
- Add artwork route (`/<token>/artwork/<id>`) serving `Track.artworkCachePath` as JPEG/PNG.
- Register the track URI/path mapping from Flutter when sending a load command, and call `RemoteMediaClient.load(MediaLoadRequestData)` with `MediaMetadata.MEDIA_TYPE_MUSIC_TRACK`.
- Start the HTTP server when a Cast session starts and stop it when the session ends.

**How to verify:**
- Connect to a Chromecast, play an MP3 and a FLAC track from Melodica, confirm audio plays on the Chromecast and title/artist/album/artwork appear on a Cast display (or Google Home app).
- Confirm `curl -I -H "Range: bytes=0-1023" http://<phone-ip>:<port>/<token>/track/<id>` returns `206 Partial Content` and an invalid token returns `403`/`404`.

**Deliberately deferred:**
- Full `AudioSessionController` routing, seeking, queue advancement, and screen-off background persistence.

---

### Milestone 3: Unified Transport Control and Local-to-Cast Handoff

**Observable outcome:** Connecting to a Chromecast while a track is already playing locally pauses phone audio and resumes that exact track and timestamp on the Chromecast. Play, pause, seek bar scrubbing, and Cast volume work seamlessly from Melodica's Now Playing screen and mini-player. Disconnecting stops Chromecast playback and hands the current track and position back to local playback (paused).

**Smallest implementation required:**
- Implement `RoutedAudioSessionController` wrapping `JustAudioSessionController` and `AndroidCastGateway` behind `AudioSessionController`.
- Wire `PlaybackEngineBridge` to use `RoutedAudioSessionController` without changing UI widgets' playback contract.
- Forward `RemoteMediaClient` playback status and approximate stream position updates over `EventChannel` into `stateStream` and `positionStream`.
- Implement `play()`, `pause()`, `seekTo(position)`, `stop()`, and Cast device volume control in `CastSessionHandler.kt` and `cast_device_sheet.dart`.
- Implement connect handoff (capture local queue + index + position -> pause local -> load remote at position) and disconnect handoff (capture remote position -> stop server -> seek local paused to position).

**How to verify:**
- Play a song locally to 0:45, tap Cast and connect -> phone audio stops, Chromecast starts playing at ~0:45, and Melodica's seek bar advances smoothly.
- Scrub forward and backward on the seek bar, pause/resume from both Now Playing and mini-player, adjust volume from the Cast sheet, then disconnect and verify local player is paused at the last Cast timestamp.

**Deliberately deferred:**
- Multi-track queue loading, next/previous track skipping on Cast, and screen-off foreground service.

---

### Milestone 4: Queue Playback and Next/Previous Navigation

**Observable outcome:** Casting an album, playlist, or library queue loads the full queue onto Chromecast so tracks automatically advance from one song to the next, and Melodica's Next, Previous, and Jump-to-Queue-Index controls work while casting.

**Smallest implementation required:**
- Register all tracks in the active queue with `CastMediaHttpServer.kt` so any queued track and its artwork can be fetched on demand.
- Build `MediaQueueItem[]` in `CastSessionHandler.kt` and load via `RemoteMediaClient.queueLoad(...)` starting at `initialIndex` and `initialPosition`.
- Wire `skipToNext()`, `skipToPrevious()` (preserving Melodica's > 3s restart rule), and `skipToQueueIndex(index)` to `RemoteMediaClient` queue commands.
- Map `RemoteMediaClient` `currentItemId` changes back to Melodica's `currentTrackId` and `currentIndex` so Now Playing artwork, atmospheric palette, and play-count tracking update automatically when Chromecast advances to the next track.

**How to verify:**
- Start an album locally, connect to Chromecast, skip to the next track, skip back (< 3s and > 3s), tap a track in the Queue sheet, and let a track finish naturally to confirm automatic transition to the next song.

**Deliberately deferred:**
- Live queue mutations while casting (reorder, play next, add to queue, remove, shuffle/repeat toggle) and background service hardening.

---

### Milestone 5: Background Reliability & Session Resume

**Observable outcome:** Locking the phone screen or switching to other apps does not interrupt Chromecast playback or prevent track-to-track transitions. Reopening Melodica while Chromecast is still playing re-attaches cleanly to the active Cast session and reflects live playback state.

**Smallest implementation required:**
- Implement `CastServerForegroundService.kt` (`foregroundServiceType="mediaPlayback"`) holding `CastMediaHttpServer` and a `WifiManager.WifiLock` (`WIFI_MODE_FULL_HIGH_PERF` / `WIFI_MODE_FULL_LOW_LATENCY` based on API level), started when a Cast session begins and stopped when it ends.
- Show a lightweight Cast notification with track title, target device name, and quick Stop Casting action (or coordinate with `CastOptionsProvider` notification options to avoid duplicate notifications).
- On Flutter engine / `MainActivity` attach, query `CastContext.sessionManager.currentCastSession` so reopening the app restores connected UI state and live position/track streams.
- Handle Wi-Fi IP changes gracefully (re-bind server or surface a clear recoverable failure if Wi-Fi drops).

**How to verify:**
- Cast a 3-track queue, lock the phone screen for 5+ minutes, verify playback continues smoothly across at least two track transitions.
- Swipe Melodica away or background it, reopen it, and confirm the Cast button, Now Playing screen, and seek bar re-sync with the Chromecast.

**Deliberately deferred:**
- Live queue editing while casting and unsupported-format edge cases.

---

### Milestone 6: Full Queue Parity, Hardening & Tests

**Observable outcome:** All Melodica queue operations (play next, add to queue, reorder, remove, shuffle, repeat) work consistently while casting, unsupported audio formats fail gracefully without stalling the queue, and automated tests cover the core routing and HTTP server logic.

**Smallest implementation required:**
- Implement `playNext`, `addToQueue`, `reorderQueueItem`, `removeQueueItemAt`, `setRepeatMode` (`REPEAT_MODE_REPEAT_OFF`, `REPEAT_MODE_REPEAT_ALL`, `REPEAT_MODE_REPEAT_SINGLE`), and `setShuffleEnabled` on the Cast path.
- Pre-check track MIME types / extensions against Chromecast-supported audio formats (MP3, AAC/M4A, FLAC, WAV, OGG/Opus) and emit `AudioPlaybackFailure` with a clear message if a track is unsupported instead of hanging.
- Add ProGuard keep rules in `android/app/proguard-rules.pro` for `CastOptionsProvider` and Cast SDK classes so release APKs (`./build_apk.sh`) work without class-stripping crashes.
- Write unit tests for `RoutedAudioSessionController` (connect/disconnect handoff, command routing, state/position forwarding) using a fake `CastGateway`.
- Write JUnit tests for `CastMediaHttpServer` (token validation, `Content-Type` resolution, full response, and `Range` `206 Partial Content` byte slicing).

**How to verify:**
- Run `flutter test` and `flutter analyze` with zero errors.
- Build a release APK with `./build_apk.sh` and smoke-test casting on a real device to verify ProGuard rules and release permissions.

---

## Prerequisites & Risks

- **Hardware requirement:** Testing requires a physical Android device and a physical Chromecast / Google TV / Nest speaker on the same Wi-Fi network (Android emulators cannot reliably discover LAN Cast receivers).
- **Cleartext LAN HTTP:** Chromecast fetches local LAN URLs over `http://`. Ensure Android network security config does not block loopback/LAN binding, and keep the HTTP server strictly scoped to the active session token and currently registered queue tracks.
- **Audio focus & Android Auto coexistence:** While casting, `JustAudioSessionController` must remain paused and not hold local audio focus, while local playback and Android Auto browsing continue working normally once disconnected.
