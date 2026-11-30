# 03 - Library Screens UI (Artists -> Albums -> Songs)

- **Status**: Done
- **Phase**: Phase 1 - UI
- **Depends On**: 02

## Goal

Build the complete Library browsing UI including the main Library tab (Artists, Albums, Songs), Artist Detail, Album Detail, track overflow menus, and non-populated states (empty folder and permission-needed screens) using mock data.

## Scope / Tasks

- [x] Build the **Library** tab with custom header (manual Rescan button + Settings icon), quick-access strip for Recently Added / Recently Played, and custom segmented/pill switcher for **Artists**, **Albums**, and **Songs**.
- [x] Implement the **Artists** list/grid view (grouped by Album Artist with Artist fallback in mock data) and **Albums** grid view.
- [x] Implement the **Songs** list view with a custom sort selector (`Title A-Z`, `Recently Added`, `Artist`) that sorts mock songs live.
- [x] Build the **Artist Detail** screen displaying an **Albums** section at the top and an **All Songs** section below (including loose songs without an album).
- [x] Build the **Album Detail** screen with artwork header, artist name, track count, total duration, Play/Shuffle buttons, and ordered tracklist.
- [x] Build the track overflow bottom sheet (`Play Next`, `Add to Queue`, `Add to Playlist`, `Favorite / Unfavorite`, `Delete from Device`) plus the delete confirmation dialog UI.
- [x] Build the empty `Music/Melodica/` state UI (with "Download from URL" CTA and folder instructions) and the Permission Needed / Permanently Denied explanation screen UI (accessible via a temporary dev state preview toggle in Phase 1).

## Acceptance Criteria

- User can navigate smoothly through Library -> Artists -> Artist Detail (Albums + All Songs) -> Album Detail, and tap any mock song to update the mini-player.
- Songs sort selector visibly reorders mock tracks; track overflow menu and delete confirmation dialog open and close cleanly.
- Empty library state and permission-denied screen are visually complete and reviewable.

## Out of Scope

- No real MediaStore scanning, runtime Android permissions, or file deletion.
