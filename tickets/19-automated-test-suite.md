# 19 - Automated Unit, Widget & Integration Test Suite

- **Status**: Todo
- **Phase**: Phase 2 - Functional
- **Depends On**: 18

## Goal

Build comprehensive automated unit, widget, and integration tests covering core Melodica logic and user flows, ensuring zero analyzer warnings and reliable regression protection.

## Scope / Tasks

- [ ] Add unit tests for:
  - Metadata grouping (`Album Artist` -> `Artist` fallback, `"Unknown Artist"` / `"Unknown Album"` / filename title fallbacks).
  - Duplicate filename collision resolver (`track.mp3` -> `track (1).mp3`, illegal character sanitization).
  - URL & `Content-Type` direct-audio validator (accepting supported audio formats, rejecting HTML/invalid URLs).
  - Playlist CRUD, track reordering, and stale-track cleanup.
  - Up Next queue mutations (`Play Next`, `Add to Queue`, reorder, remove) and `playback_state` persistence serialization.
  - Android Auto browse tree generation (`Playlists`, `Artists`, `Albums`, `Recent`, including empty-category handling).
- [ ] Add widget tests for:
  - 4-tab navigation shell and mini-player -> Now Playing sheet interaction.
  - Instant grouped Search filtering and zero-results state.
  - Playlist creation and Add to Playlist flows.
  - Downloads Review & Save sheet validation.
- [ ] Run `flutter analyze` and `flutter test` and resolve every warning or flaky test.

## Acceptance Criteria

- `flutter test` passes 100% with deterministic, non-flaky tests covering all core domain logic and primary UI flows.
- `flutter analyze` reports zero errors and zero warnings.
