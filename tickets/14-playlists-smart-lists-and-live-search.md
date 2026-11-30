# 14 - Live Playlists, Smart Lists & Indexed Search

- **Status**: Todo
- **Phase**: Phase 2 - Functional
- **Depends On**: 11, 13

## Goal

Connect Playlists CRUD, built-in Smart Lists (Favorites, Recently Added, Recently Played), and instant grouped Search to live SQLite data and live audio playback.

## Scope / Tasks

- [ ] Wire **Playlists** tab and **Playlist Detail** to `PlaylistRepository` (create, rename, delete playlist without touching audio files, add/remove tracks, drag-to-reorder persisting `position` in `playlist_tracks`).
- [ ] Wire the **Add to Playlist** bottom sheet (from Library, Search, and Now Playing) including inline "Create New Playlist" + immediate track insertion.
- [ ] Wire Favorite (heart) toggles across Now Playing and track overflow menus to `tracks.is_favorite`.
- [ ] Wire built-in Smart Lists to live SQLite queries: **Favorites**, **Recently Added** (`date_added DESC`), and **Recently Played** (`last_played_at DESC`).
- [ ] Wire **Search** tab to instant case-insensitive SQLite queries across **Songs** (title, artist, album), **Artists**, **Albums**, and **Playlists**, returning grouped results with live navigation and playback actions.
- [ ] Ensure deleting a track from device storage automatically updates playlists, smart lists, and search results.

## Acceptance Criteria

- Created/renamed/reordered playlists and favorited tracks persist across app restarts.
- Smart lists immediately reflect newly added songs, newly played songs, and favorited songs.
- Typing in Search returns accurate grouped local results instantaneously with zero network dependency.
