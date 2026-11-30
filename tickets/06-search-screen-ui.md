# 06 - Search Screen UI (Grouped Local Results)

- **Status**: Todo
- **Phase**: Phase 1 - UI
- **Depends On**: 02, 03, 05

## Goal

Build the Search tab with a custom instant search bar, grouped results across Songs, Artists, Albums, and Playlists, and clean empty and zero-result states backed by mock fixtures.

## Scope / Tasks

- [ ] Build the **Search** tab with a custom-styled search input field, focus state, and clear button.
- [ ] Implement instant live filtering over mock fixtures as the user types (case-insensitive substring matching).
- [ ] Display clearly separated result sections for **Songs**, **Artists**, **Albums**, and **Playlists**, hiding sections with zero matches.
- [ ] Wire result taps: Artist -> Artist Detail, Album -> Album Detail, Playlist -> Playlist Detail, Song -> updates mock mini-player; include song overflow menu (`Play Next`, `Add to Queue`, `Add to Playlist`, `Favorite`).
- [ ] Build the idle/empty-query prompt state and the zero-results state.

## Acceptance Criteria

- Typing in the search bar immediately displays grouped results across Songs, Artists, Albums, and Playlists.
- Clearing the query restores the idle state; unmatched queries display the zero-results state.
- Tapping any result navigates or triggers the expected mock action cleanly.

## Out of Scope

- No SQLite FTS or database queries yet.
