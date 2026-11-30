# 05 - Playlists, Smart Lists & Picker Sheets UI

- **Status**: Done
- **Phase**: Phase 1 - UI
- **Depends On**: 02, 03

## Goal

Build the Playlists tab, built-in Smart Lists views (Favorites, Recently Added, Recently Played), Playlist Detail screen with track reordering, and all playlist CRUD modals/sheets using mock data.

## Scope / Tasks

- [x] Build the **Playlists** tab displaying pinned smart-list cards (**Favorites**, **Recently Added**, **Recently Played**) above the user playlists list, plus a custom "+ New Playlist" header action (no FAB).
- [x] Build the **Playlist Detail** screen (shared layout for user playlists and smart lists) with header artwork collage/placeholder, track count, total duration, Play/Shuffle buttons, and track list.
- [x] Support drag-to-reorder tracks and remove-track action on user playlists (disabled on smart lists where order is automatic).
- [x] Build **Create Playlist**, **Rename Playlist**, and **Delete Playlist** (confirmation explaining audio files are not deleted) custom dialogs/sheets.
- [x] Build the **Add to Playlist** bottom sheet (multi-select existing playlists + inline "Create New Playlist" option) triggered from Library, Search, and Now Playing track menus.
- [x] Include empty states for zero user playlists and empty playlist tracklists.

## Acceptance Criteria

- User can create, rename, delete, reorder, and add/remove songs in mock playlists with immediate visual updates.
- Favorites, Recently Added, and Recently Played screens render cleanly with mock data and empty states.
- Add to Playlist sheet is reachable from Library and Now Playing.

## Out of Scope

- No SQLite persistence; changes live in memory for Phase 1 review.
