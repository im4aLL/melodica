# 02 - App Shell, 4-Tab Navigation & Mini-Player UI

- **Status**: Done
- **Phase**: Phase 1 - UI
- **Depends On**: 01

## Goal

Build the main application shell with Melodica's custom 4-tab bottom navigation bar (`Library`, `Playlists`, `Search`, `Downloads`) and a persistent floating/docked mini-player above it that reacts to mock playback interactions.

## Scope / Tasks

- [x] Implement the custom 4-tab bottom navigation bar (`Library`, `Playlists`, `Search`, `Downloads`) with bespoke icons, active styling, and subtle press feedback (no stock Material `NavigationBar`).
- [x] Preserve navigation stack and scroll state independently per tab.
- [x] Build the persistent floating/docked mini-player positioned directly above the bottom navigation bar, tinted subtly from the active mock track's artwork palette.
- [x] Display active mock track artwork, title, artist, play/pause toggle, next track button, and thin progress indicator on the mini-player.
- [x] Support tapping or swiping up on the mini-player to trigger the Now Playing sheet (wired to a placeholder modal until Ticket 04).
- [x] Provide lightweight in-memory mock UI state controller so tapping play/pause, next, or any mock song updates the mini-player immediately across all tabs.

## Acceptance Criteria

- Switching between all 4 tabs is smooth, preserves tab state, and never obscures scrollable content behind the mini-player or bottom bar.
- Mini-player play/pause and next buttons visibly update mock track state and accent tint.
- Tapping or swiping up on the mini-player opens the Now Playing sheet transition cleanly.

## Out of Scope

- No real audio output, background service, or persisted playback state.
