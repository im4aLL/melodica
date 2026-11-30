# 09 - SQLite Database Schema & Platform Interfaces

- **Status**: Done
- **Phase**: Phase 2 - Functional
- **Depends On**: 08

## Goal

Set up the local SQLite database schema, migration framework, and typed repositories for all Melodica entities, and define the clean platform-boundary interfaces (`MediaStorageGateway`, `AudioSessionController`, `MetadataService`) so Android v1 stays modular and future iOS support fits cleanly.

## Scope / Tasks

- [x] Add SQLite dependencies (`sqflite` / `path_provider`) and implement database initialization and versioned migrations under `lib/core/database/`.
- [x] Create tables and indexes matching `product.md` Section 6:
  - `tracks` (with indexes on `album_artist`, `artist`, `album`, `title`, `date_added`, `last_played_at`, `is_favorite`).
  - `playlists` and `playlist_tracks` (with foreign keys / cascade delete on playlist removal and ordered `position`).
  - `playback_state` (single-row state table).
  - `downloads` (tracking URL, status, staging path, suggested filename, progress, error message, timestamps).
- [x] Implement focused repository/DAO classes (`TrackRepository`, `PlaylistRepository`, `PlaybackStateRepository`, `DownloadRepository`).
- [x] Define abstract platform interfaces under `lib/core/platform/`:
  - `MediaStorageGateway` (scan watched folder, commit staged file with collision-safe naming, delete file).
  - `AudioSessionController` (playback, queue, focus, car media browse hooks).
  - `MetadataService` (read embedded tags/artwork, write tags on save).

## Acceptance Criteria

- Database initializes cleanly on first launch, creates all tables and indexes, and survives app restarts without schema errors.
- Repository CRUD operations are cleanly typed and isolated behind cohesive classes.
- App continues to launch and run cleanly with zero lint/analyzer warnings.
