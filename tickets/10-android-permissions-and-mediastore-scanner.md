# 10 - Android Permissions & Music/Melodica MediaStore Scanner

- **Status**: Todo
- **Phase**: Phase 2 - Functional
- **Depends On**: 09

## Goal

Implement Android runtime media permissions and the Android `MediaStorageGateway` that scans ONLY `Music/Melodica/` via MediaStore, syncs discovered files into SQLite, and supports confirmed in-app file deletion.

## Scope / Tasks

- [ ] Configure `AndroidManifest.xml` permissions (`READ_MEDIA_AUDIO` and `POST_NOTIFICATIONS` for API 33+, `READ_EXTERNAL_STORAGE` maxSdkVersion 32 for API 29-32; no `MANAGE_EXTERNAL_STORAGE`).
- [ ] Implement runtime permission request flow connected to the custom Permission Needed / Permanently Denied screen (including deep-link to Android App Settings when permanently denied).
- [ ] Implement Android `MediaStorageGateway` querying Android MediaStore strictly filtered to relative path `Music/Melodica/` and supported formats (`.mp3`, `.m4a`, `.flac`, `.ogg`, `.wav`, `.opus`).
- [ ] Build the library sync engine: insert newly discovered files, update modified files, and remove externally deleted files from `tracks` and `playlist_tracks`.
- [ ] Trigger lightweight automatic sync on app launch and wire the manual **Rescan Library** button in Library header and Settings.
- [ ] Implement in-app file deletion via MediaStore (`Delete from Device` confirmation dialog -> remove file from device storage -> clean up SQLite track and playlist references).

## Acceptance Criteria

- Files placed in `Music/Melodica/` (via USB or file manager) are discovered and indexed in SQLite; audio files in `Download/`, `Music/` root, or WhatsApp folders are strictly ignored.
- Externally deleting a file from `Music/Melodica/` removes it cleanly on next launch or manual rescan.
- Deleting a track inside Melodica removes the physical file from `Music/Melodica/` and cleans up database records.
