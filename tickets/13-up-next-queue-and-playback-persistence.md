# 13 - Up Next Queue Wiring & Playback State Persistence

- **Status**: Done
- **Phase**: Phase 2 - Functional
- **Depends On**: 12

## Goal

Connect the Up Next queue UI and track queue actions to the live playback engine, persist full playback state across app restarts, and track play history timestamps for Recently Played.

## Scope / Tasks

- [x] Wire the **Up Next Queue** bottom sheet to live `AudioSessionController` queue state (active track highlighted, drag-to-reorder updating live playback order, remove track from queue).
- [x] Wire track overflow actions across the app: **Play Next** (insert immediately after current track) and **Add to Queue** (append to end of queue).
- [x] Handle deleting the currently playing track in-app gracefully (advance to next track or stop cleanly if queue becomes empty).
- [x] Persist `current_track_id`, `position_ms` (throttled periodic save + save on pause/track change/lifecycle pause), `shuffle_enabled`, `repeat_mode`, and `queue_track_ids_json` in SQLite `playback_state`.
- [x] Restore persisted playback state on app cold start (silently dropping any tracks that were externally deleted from `Music/Melodica/`).
- [x] Update `last_played_at` and `play_count` in SQLite `tracks` when a track starts playing.

## Acceptance Criteria

- Reordering, removing, Play Next, and Add to Queue all mutate the actual playing queue seamlessly without interrupting the active track.
- Force-closing and reopening Melodica restores the exact last track, queue, shuffle/repeat settings, and playback timestamp.
- Playing tracks updates `last_played_at` accurately in SQLite.
