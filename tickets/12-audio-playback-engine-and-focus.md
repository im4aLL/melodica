# 12 - Audio Playback Engine, Notifications & Audio Focus

- **Status**: Todo
- **Phase**: Phase 2 - Functional
- **Depends On**: 11

## Goal

Integrate `just_audio` and `audio_service` as an Android foreground service, wiring real audio playback, gapless transitions, lock-screen/notification controls, and audio focus handling to the Mini-Player and Now Playing sheet.

## Scope / Tasks

- [ ] Configure `audio_service` foreground service and media notification in `AndroidManifest.xml` (including `FOREGROUND_SERVICE` and `FOREGROUND_SERVICE_MEDIA_PLAYBACK` for Android 14+).
- [ ] Implement `AudioSessionController` backed by `just_audio` + `audio_service` supporting `.mp3`, `.m4a`, `.flac`, `.ogg`, `.wav`, and `.opus` from MediaStore content URIs / file paths.
- [ ] Wire live controls on Mini-Player and Now Playing sheet: Play/Pause, Next, Previous (restart current track if position > 3 seconds, else skip to previous), interactive seek bar with live progress stream, Shuffle, Repeat (`Off` / `All` / `One`), and gapless playback (`ConcatenatingAudioSource` / playlist API).
- [ ] Configure `audio_session` for music playback focus: pause on phone calls, pause on Bluetooth disconnect or wired headphone unplug ("becoming noisy"), duck volume briefly for GPS navigation voice prompts and restore, and resume after transient focus loss where appropriate.
- [ ] Wire lock-screen, notification shade, and wired/Bluetooth headset media buttons to the live playback engine.
- [ ] Support contextual playback from Songs, Album Detail, Artist Detail, and Playlists (tapping a track loads that context as the active queue).

## Acceptance Criteria

- Tapping any real song plays audio cleanly in foreground and background (screen locked), with accurate lock-screen/notification controls and artwork.
- Previous button restarts track after 3 seconds and goes to previous track under 3 seconds; gapless transitions play without audible stutter.
- Unplugging headphones, disconnecting Bluetooth, or receiving a phone call pauses playback; GPS navigation prompts duck volume cleanly.
