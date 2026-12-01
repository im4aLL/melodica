# 18 - Settings Persistence & Edge-Case Hardening

- **Status**: Done
- **Phase**: Phase 2 - Functional
- **Depends On**: 14, 16, 17

## Goal

Persist user settings across restarts and systematically harden every edge case and failure mode defined in `product.md` Section 9 so Melodica is dependable in daily use.

## Scope / Tasks

- [x] Persist Theme preference (`Dark` default, `Light`, `System`) locally and apply immediately on cold start without theme flash.
- [x] Wire live track count and working **Rescan Library** (with brief completion feedback) in Settings.
- [x] Harden corrupted/unreadable audio file playback: catch player errors, show a brief non-intrusive notice, and advance cleanly to the next track without stalling or crashing.
- [x] Harden external file deletion or renaming mid-session and permission revocation while backgrounded.
- [x] Harden network drops, timeouts, and low-storage conditions during downloads and MediaStore commits.
- [x] Remove any Phase 1 temporary dev preview toggles (e.g., mock state switches) and dead mock fixture code not used by tests.

## Acceptance Criteria

- Theme setting persists cleanly across app restarts with no dark/light flash.
- Corrupted audio files, external deletions, permission revocations, non-audio URLs, and network drops are all handled gracefully with clear feedback and zero crashes.
- No leftover Phase 1 mock wiring remains in production code paths.
