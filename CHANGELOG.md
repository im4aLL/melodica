# Changelog

All notable changes to Melodica are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.1.0] - 2026-12-02

### Added
- Local audio import flow to copy or import audio files from device storage into `Music/Melodica/`.
- Discard confirmation dialog for staged downloads in the Downloads tab and Review & Save sheet.
- Static project website in `web/` with interactive folder-scope and Android Auto previews, CSS view-timeline animations, screenshots, and a GitHub Actions deployment workflow.
- Website and GitHub repository links in the Settings About section.

### Changed
- Refined Now Playing controls UI layout and interactions.
- Updated app version to `1.1.0+2` and added `?v=1.1.0` cache-busting query strings to web stylesheets.
- Updated `README.md` with APK build and website deployment details.

### Fixed
- Fixed Android Auto auto-play and third-party media control handling across `MediaSession` and audio focus transitions.

## [1.0.0] - 2026-12-01

### Added
- Initial release of Melodica for Android 10+ (API 29+).
- Scoped `Music/Melodica/` MediaStore library scanner with local SQLite indexing, metadata extraction, and artwork caching.
- Four-tab navigation (Library, Playlists, Search, Downloads) with persistent mini-player, Now Playing sheet, and Up Next queue.
- Gapless audio playback engine with notifications, audio focus handling, and playback state restoration.
- Custom playlists, smart lists (Favorites, Recently Added, Recently Played), and instant offline grouped search.
- Direct HTTP/HTTPS background audio downloader with staging, save-time metadata review, MusicBrainz lookup, and ID3v2 tag writing.
- Bluetooth AVRCP and Android Auto integration.
- Dark, Light, and System theme modes with persisted settings.
