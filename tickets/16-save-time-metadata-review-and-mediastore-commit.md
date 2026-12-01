# 16 - Save-Time Metadata Review & MediaStore Commit

- **Status**: Done
- **Phase**: Phase 2 - Functional
- **Depends On**: 10, 11, 15

## Goal

Connect the Review & Save bottom sheet to staged downloaded files so Melodica auto-reads embedded metadata, lets the user edit Title, Artist, Album, and Filename, writes tags where supported, commits the file into `Music/Melodica/` via MediaStore with collision-safe naming, and refreshes the Library immediately.

## Scope / Tasks

- [x] When a download enters `Ready to Save`, read embedded metadata (Title, Artist, Album, Album Artist, artwork, duration) from the staging file and derive a clean default filename (from `Content-Disposition` or URL path, preserving extension).
- [x] Pre-populate the **Review & Save** bottom sheet with auto-read artwork preview and editable Title, Artist, Album, and Filename fields.
- [x] Implement collision-safe filename resolution for `Music/Melodica/` (if `track.mp3` exists, automatically resolve to `track (1).mp3`, `track (2).mp3`, etc.; sanitize illegal filename characters).
- [x] On **Save**:
  - Write user-edited metadata tags back into the staged audio file where supported by the format/tagger.
  - Commit the file into `Music/Melodica/` via Android MediaStore (`MediaStorageGateway`).
  - Persist finalized metadata (with `has_custom_metadata` flag if edited) into SQLite `tracks`, mark download as `saved`, delete the staging file, and immediately refresh Library & Search.
- [x] Handle low-storage or MediaStore write failures gracefully without losing the staging file or crashing.

## Acceptance Criteria

- Downloading a song and tapping Save places the file into `Music/Melodica/` (visible in Android Files app) with the chosen filename and auto-renamed suffix on collision.
- Edited Title, Artist, and Album appear immediately in Library (Artists -> Albums -> Songs) and survive a full library rescan.
- Staging files are removed after successful save.
