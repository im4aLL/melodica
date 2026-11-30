# 17 - Bluetooth AVRCP & Android Auto Integration

- **Status**: Todo
- **Phase**: Phase 2 - Functional
- **Depends On**: 13, 14

## Goal

Complete car integration so Melodica works like YouTube Music in the car, exposing full Bluetooth AVRCP metadata/artwork/steering controls, the 4-tab Android Auto browseable library (`Playlists`, `Artists`, `Albums`, `Recent`), and automatic playback resume on car connect.

## Scope / Tasks

- [ ] Add Android Auto configuration (`res/xml/automotive_app_desc.xml`, `com.google.android.gms.car.application` metadata, and `MediaBrowserService` intent filter in `AndroidManifest.xml`).
- [ ] Configure a `FileProvider` / artwork `ContentProvider` with read URI permissions so Android Auto and Bluetooth AVRCP reliably load cached album artwork (with clean fallback artwork when a track has no cover).
- [ ] Implement the `MediaBrowserService` browse tree (`getChildren` / `playFromMediaId`) with the 4 top-level tabs:
  1. **Playlists** (Favorites + user playlists)
  2. **Artists** (drill into Albums and Songs)
  3. **Albums** (drill into Album tracklist)
  4. **Recent** (Recently Played and Recently Added)
- [ ] Supply crisp, car-safe monochrome vector icons for the 4 Android Auto top-level tabs and handle empty categories cleanly.
- [ ] Implement car auto-resume handling (`onPlay` / media-button resume intent when the queue is empty on cold start -> load persisted `playback_state` from SQLite and resume playback).
- [ ] Verify Bluetooth AVRCP track metadata, artwork, duration, and steering-wheel Play/Pause/Next/Previous commands.

## Acceptance Criteria

- Melodica appears in Android Auto (with "Unknown sources" enabled in Android Auto Developer Settings for sideloaded APKs) and displays the 4 top-level tabs (`Playlists`, `Artists`, `Albums`, `Recent`).
- User can browse and start playback of playlists, artists, albums, and recent tracks directly from the Android Auto screen or DHU.
- Connecting to a car via Bluetooth or Android Auto displays track info/artwork and responds to steering-wheel controls and auto-resume signals.
