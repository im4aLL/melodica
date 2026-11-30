# 04 - Now Playing Sheet & Up Next Queue UI

- **Status**: Todo
- **Phase**: Phase 1 - UI
- **Depends On**: 02

## Goal

Build the full-screen swipe-up Now Playing sheet with atmospheric dynamic album-art tinting and the Up Next queue bottom sheet using mock playback state.

## Scope / Tasks

- [ ] Build the full-screen **Now Playing** sheet with drag-down-to-dismiss gesture and smooth hero/sheet transition from the mini-player.
- [ ] Apply atmospheric background gradient and accent highlights dynamically tinted from the active mock track's artwork palette while maintaining readable contrast in both Dark and Light modes.
- [ ] Implement Now Playing controls: large artwork frame, track title/artist/album, Favorite (heart) toggle, custom interactive seek bar with live scrubbing preview and tabular elapsed/total timestamps, Play/Pause, Previous/Next, Shuffle toggle, Repeat cycle (`Off` -> `All` -> `One`), Add to Playlist button, and Up Next button.
- [ ] Build the **Up Next Queue** bottom sheet showing the currently playing track highlighted, upcoming tracks list, drag-to-reorder handles (reordering mock queue live), swipe or button to remove a track, and an empty queue state.

## Acceptance Criteria

- Expanding from mini-player opens Now Playing with dynamic artwork tinting; swiping down collapses cleanly back to the mini-player.
- All controls (seek scrubbing, play/pause, prev/next, shuffle, repeat, favorite) respond smoothly with mock state updates.
- Up Next sheet allows reordering and removing mock queue tracks without layout glitches.

## Out of Scope

- No real audio playback, real seek timing, or SQLite queue persistence.
