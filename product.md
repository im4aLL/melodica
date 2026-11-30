# Melodica - Product Specification (v1)

## 1. Product Overview & Goals

Melodica is a local-first Flutter music player built for personal audio libraries stored directly on the device, with no backend server, no user accounts, and no streaming service dependencies. Users listen to songs placed in a dedicated local folder, download new tracks directly from audio URLs into that same folder, organize music into playlists, browse a traditional Artists -> Albums -> Songs library, and play seamlessly in the car via Bluetooth and Android Auto.

### Core Product Goals

- Deliver a fast, reliable, offline-first personal music player on Android.
- Keep music files transparent and user-owned inside a single dedicated folder (`Music/Melodica/`).
- Provide an effortless direct-URL download workflow with reviewable metadata before saving.
- Match the smoothness and dependability of YouTube Music when connected in a car (Bluetooth AVRCP and Android Auto).
- Craft a distinctive, atmospheric, minimalist UI built on Flutter Material primitives that does not look or feel like stock Material Design.

---

## 2. Target Platform, Device & Distribution

- **Framework**: Flutter (Dart), using Material foundation widgets heavily customized with a dedicated design system.
- **v1 Target Platform**: Android APK only.
- **Minimum Android Version**: Android 10 (API 29).
- **Primary Reference Device**: Google Pixel 7 Pro (Android 13/14/15+, Scoped Storage, `READ_MEDIA_AUDIO`).
- **Distribution Model (v1)**: Personal sideloaded APK (GitHub Releases or Google Play Store optional later).
- **Android Auto Sideloading Note**: Because v1 is sideloaded rather than installed from Google Play, Android Auto requires enabling "Unknown sources" inside Android Auto Developer Settings on the phone in order for Melodica to appear on the car infotainment screen.
- **Future Platform (v2+)**: iOS (Files app `On My iPhone -> Melodica` directory + Bluetooth + Apple CarPlay). v1 must keep platform-specific storage and media-service logic behind clean Dart interfaces so iOS can be added without rewriting core app logic.

---

## 3. Navigation & Core User Flows

### Primary Navigation Structure

Melodica uses a custom 4-tab bottom navigation bar with a persistent floating/docked mini-player positioned directly above it whenever a track is loaded:

1. **Library**: Primary browsing hub with segmented/pill navigation across **Artists**, **Albums**, and **Songs**, plus quick access to **Recently Added** and **Recently Played**.
2. **Playlists**: User-created playlists plus built-in smart lists (**Favorites**, **Recently Added**, **Recently Played**).
3. **Search**: Instant local search across Songs, Artists, Albums, and Playlists with grouped results.
4. **Downloads**: Direct URL input, active/queued/completed/failed download list, and save-time metadata review flow.

### Persistent Mini-Player & Full-Screen Now Playing Sheet

- **Mini-Player**: Displays current track artwork, title, artist, play/pause toggle, next track button, and a subtle progress indicator. Tapping or swiping up expands the full-screen Now Playing view.
- **Now Playing Sheet**: Full-screen atmospheric player tinted dynamically from the active track's album artwork. Includes large artwork, track title/artist/album, Favorite (heart) toggle, interactive seek bar with elapsed/total time, Play/Pause, Previous/Next, Shuffle, Repeat (Off / All / One), and quick actions to open the **Up Next** queue or **Add to Playlist**.

### Core User Flows

1. **Listen to Local Songs**: Launch Melodica -> grant audio media permission -> app scans `Music/Melodica/` -> tap any song, album, or artist -> playback starts immediately with persistent mini-player and lock-screen/notification controls.
2. **Download a Song from URL**: Open Downloads tab -> paste a direct audio URL -> download runs in background with progress indicator -> once downloaded to staging, inspect auto-read metadata (Title, Artist, Album, Filename) and edit if desired -> tap Save -> file is committed to `Music/Melodica/` via MediaStore and immediately appears in the Library.
3. **Browse Traditional Library**: Open Library -> tap Artists -> select an Artist -> view their Albums at the top and All Songs below -> tap an Album to open its tracklist, or tap any song to play in context.
4. **Curate Playlists**: Open Playlists -> create a named playlist -> add songs from Library, Search, or Now Playing -> reorder or remove tracks inside the playlist -> play playlist in order or shuffled.
5. **Drive with Car Integration**: Connect phone to car via Bluetooth or Android Auto -> car resumes playback or user browses `Playlists`, `Artists`, `Albums`, or `Recent` on the car display -> steering-wheel and head-unit controls manage playback reliably.

---

## 4. Functional Requirements

### 4.1 Local Library & Folder Scanning

- **Scoped Directory Only**: Melodica scans ONLY `Music/Melodica/`. Audio files in other directories (e.g., `Download/`, WhatsApp voice notes, call recordings, ringtones) are never scanned or shown.
- **External File Detection**: Any supported audio file copied into `Music/Melodica/` outside the app (via USB, file manager, etc.) is automatically discovered on app launch or manual rescan.
- **Supported Audio Formats**: `.mp3`, `.m4a` (AAC), `.flac`, `.ogg`, `.wav`, `.opus`.
- **Android Permissions**:
  - Android 13+ (API 33+): Request `READ_MEDIA_AUDIO` (and `POST_NOTIFICATIONS` for playback and download notifications).
  - Android 10-12 (API 29-32): Request `READ_EXTERNAL_STORAGE`.
  - Use Android MediaStore APIs to read from and write to `Music/Melodica/` without requiring `MANAGE_EXTERNAL_STORAGE`.
- **Rescan Triggers**:
  - Automatic lightweight sync on app launch (detect added, modified, or deleted files in `Music/Melodica/`).
  - Immediate library refresh after a downloaded track is saved or a track is deleted in-app.
  - Manual "Rescan Library" action accessible from Library header / Settings.
- **In-App File Deletion**: Users can delete a track from device storage via a track action menu. Deletion requires an explicit confirmation dialog, removes the file via MediaStore, cleans up playlist references and SQLite records, and skips gracefully if the deleted track is currently playing.

### 4.2 Library Hierarchy (Artists -> Albums -> Songs)

- **Metadata Grouping Rules**:
  - Group artists by the `Album Artist` tag first, falling back to the `Artist` tag if `Album Artist` is empty.
  - Missing metadata fallbacks: `"Unknown Artist"`, `"Unknown Album"`, and filename (without extension) as the Track Title.
  - Missing album artwork displays a refined, cohesive custom placeholder consistent with the app's visual identity.
- **Artist Detail View**:
  - Displays an **Albums** section at the top (for albums that contain at least one song by that artist).
  - Displays an **All Songs** section below (showing all songs by that artist, including loose songs that do not belong to an album).
  - Tapping an Album opens the **Album Detail View** with album artwork, artist name, track count, total duration, Play/Shuffle buttons, and ordered tracklist (sorted by disc number -> track number -> title).
- **Songs View**: Flat list of all tracks in `Music/Melodica/` with sort options (Title A-Z, Recently Added, Artist).
- **Read-Only Existing Metadata (v1)**: Existing library tracks display read-only metadata in v1; metadata editing is scoped strictly to the download-and-save flow.

### 4.3 URL Downloader & Save-Time Metadata Review

- **Supported URLs**: Direct HTTP/HTTPS URLs pointing to supported audio files (`.mp3`, `.m4a`, `.flac`, `.ogg`, `.wav`, `.opus`), validated by URL structure and/or HTTP `Content-Type` / file header inspection.
- **Download Workflow**:
  1. User pastes a direct audio URL in the **Downloads** tab and initiates download.
  2. File downloads in the background to an app-private staging directory, showing live progress (percentage, bytes downloaded/total) and a Cancel button.
  3. On download completion, Melodica automatically reads embedded metadata (Title, Artist, Album, Album Artist, artwork, duration) and derives a default filename from the URL or `Content-Disposition` header.
  4. User is presented with a **Review & Save** sheet (accessible immediately or by tapping the completed item in Downloads) where they can review and edit:
     - **Title**
     - **Artist**
     - **Album**
     - **Filename** (preserving the audio file extension)
  5. Tapping **Save** commits the audio file into `Music/Melodica/` via MediaStore, writes updated metadata tags into the file where supported, persists the finalized metadata in local SQLite, removes the staging file, and immediately surfaces the song in the Library.
- **Duplicate Filename Handling**: If a file with the target filename already exists in `Music/Melodica/`, Melodica automatically appends a numeric suffix (e.g., `track (1).mp3`, `track (2).mp3`) instead of overwriting existing user files.
- **Download Management**:
  - Support multiple queued/concurrent downloads with clear statuses: Downloading, Ready to Save, Saved, Cancelled, Failed.
  - Allow retrying failed downloads and dismissing completed/cancelled entries from the download history list.
  - Display clear, actionable errors for invalid URLs, unsupported content types (e.g., HTML web pages instead of direct audio files), network failures, or insufficient storage.

### 4.4 Audio Playback, Queue & Audio Focus

- **Playback Engine**: Reliable native-backed audio playback (e.g., `just_audio` + `audio_service`) supporting background execution as an Android foreground service.
- **Core Controls**:
  - Play / Pause
  - Next / Previous (Previous restarts the current track if elapsed time > 3 seconds; otherwise goes to previous track)
  - Interactive Seek Bar (scrubbing with live elapsed time preview)
  - Shuffle (Off / On)
  - Repeat (Off / Repeat All / Repeat One)
  - Gapless playback between consecutive tracks
- **Up Next Queue**:
  - View the current playback queue with the active track highlighted.
  - Drag-to-reorder upcoming tracks in the queue.
  - Remove individual tracks from the queue.
  - Contextual track actions throughout the app: **Play Next** (inserts immediately after current track) and **Add to Queue** (appends to end of queue).
- **Playback State Persistence**: Persist the active queue, current track ID, exact playback position, shuffle state, and repeat mode locally so reopening the app or resuming from a car restores playback seamlessly.
- **Audio Focus & Hardware Interruptions**:
  - Pause automatically on incoming/outgoing phone calls, Bluetooth disconnect, or wired headphone unplug ("becoming noisy").
  - Duck volume briefly during GPS navigation voice prompts or short system notifications, then restore volume.
  - Resume automatically after transient audio focus loss when appropriate.
  - Respond to Bluetooth headset, wired inline remote, lock-screen, and notification media controls.

### 4.5 Playlists & Smart Lists

- **User Playlists (Full CRUD)**:
  - Create a new playlist with a custom name.
  - Rename and delete existing playlists (deleting a playlist never deletes underlying audio files).
  - Add songs to one or more playlists from Library, Search, or Now Playing.
  - Remove songs from a playlist.
  - Drag-to-reorder songs within a playlist.
  - Play playlist from the beginning, from any selected song, or shuffled.
- **Built-In Smart Lists**:
  - **Favorites (Liked Songs)**: Toggleable via a heart button on Now Playing or any track menu.
  - **Recently Added**: Tracks sorted by date added to `Music/Melodica/` (newest first).
  - **Recently Played**: Tracks sorted by most recent playback timestamp (most recent first).
- **Storage**: Stored locally in SQLite. If an underlying audio file is deleted externally or in-app, stale playlist entries are cleaned up gracefully during sync.

### 4.6 Search

- **Instant Local Filtering**: Live results as the user types, powered by indexed local SQLite queries (no network dependency).
- **Grouped Results**: Displays clearly separated sections for matching **Songs**, **Artists**, **Albums**, and **Playlists** (case-insensitive substring matching across song title, artist, album, and playlist name).
- **Quick Actions**: Tapping a result navigates directly (Artist/Album/Playlist) or plays immediately (Song), with overflow menu actions for Play Next, Add to Queue, and Add to Playlist.
- **Empty & Zero-Result States**: Clean prompts when search input is empty or when no local matches exist.

### 4.7 Car Integration (Android Auto & Bluetooth AVRCP)

- **Unified MediaSession Foundation**: Implement Android `MediaBrowserService` / `MediaSession` (via `audio_service`) so lock-screen controls, notification shade, Bluetooth head units, and Android Auto share a single authoritative playback state.
- **Bluetooth AVRCP**:
  - Broadcast track title, artist, album, duration, playback state, and album artwork to car head units and Bluetooth receivers.
  - Handle steering-wheel and dash controls (Play, Pause, Next, Previous, Seek where supported).
- **Android Auto Browseable Library**:
  - Expose 4 top-level browse tabs on the car infotainment screen:
    1. **Playlists** (Favorites + user playlists)
    2. **Artists** (drill into Albums and Songs)
    3. **Albums** (drill into Album tracklist)
    4. **Recent** (Recently Played and Recently Added)
  - Support playing any browsed track, album, artist, or playlist directly from the car screen.
  - Provide crisp, car-safe monochrome/vector tab icons and cached album artwork URIs compatible with Android Auto's content provider requirements.
- **Car Auto-Resume**: Respond properly to Android's media button / `onPlay` resume intents when the phone connects to a car via Bluetooth or Android Auto, resuming the persisted last track and queue just like YouTube Music.

### 4.8 Settings & App Utilities

Keep settings minimal and purposeful for v1:

- **Appearance**: Theme selector (`Dark` default, `Light`, `System`).
- **Library**: Display watched folder path (`Music/Melodica/`), track count, and a **Rescan Library** button.
- **About**: App version and a brief help note explaining Android Auto "Unknown sources" setup for sideloaded APKs.

---

## 5. Visual Design & Custom UI Direction

Melodica uses Flutter's Material package purely for reliable low-level primitives (text input, accessibility semantics, scrolling physics, platform integration), while overriding theming and components so the app has its own bespoke identity.

- **Aesthetic**: Atmospheric and minimalist. Dark-first design (deep charcoal/obsidian surfaces rather than harsh pure `#000000`) with a clean, balanced optional Light mode.
- **Dynamic Album-Art Tinting**: Extract dominant/accent tones from the currently playing track's artwork to subtly tint the Now Playing backdrop, mini-player surface, and active progress highlights, with guaranteed WCAG-safe text contrast.
- **Surfaces & Depth**: Flat and softly translucent surfaces (subtle blurred/tinted gradients, crisp 1px hairline borders, generous spacing) instead of heavy Material elevation shadows.
- **Typography**: Distinctive, modern sans-serif pairing (e.g., geometric display font for screen titles and track headers + clean readable body font for lists and metadata) with tight hierarchy and tabular figures for timestamps.
- **No Stock Material Chrome**:
  - No Material ink-splash ripples (`NoSplash.splashFactory`); use subtle opacity/scale press feedback instead.
  - No Floating Action Buttons (FABs).
  - No stock Material `AppBar` or `NavigationBar`; build custom editorial headers and a bespoke floating/docked bottom navigation bar.
  - Custom slider/scrubber for the seek bar, custom bottom sheets, and custom empty/loading states.
- **Design Tokens**: Centralize colors, spacing, radii, typography, and motion curves in a dedicated theme/tokens module from Milestone 1 so every screen stays visually cohesive.

---

## 6. Data & Storage Model (High-Level)

Melodica uses local **SQLite** as its fast queryable index and user-data store, while `Music/Melodica/` on device storage remains the source of truth for audio files.

### Core Entities

- **`tracks`**: `id`, `media_store_id` / `content_uri`, `file_path`, `file_name`, `title`, `artist`, `album_artist`, `album`, `track_number`, `disc_number`, `duration_ms`, `artwork_cache_path`, `date_added`, `last_played_at`, `play_count`, `is_favorite`, `file_size`, `last_modified`, `has_custom_metadata`.
- **`playlists`**: `id`, `name`, `created_at`, `updated_at`.
- **`playlist_tracks`**: `playlist_id`, `track_id`, `position`, `added_at`.
- **`playback_state`**: Single-row persisted state (`current_track_id`, `position_ms`, `shuffle_enabled`, `repeat_mode`, `queue_track_ids_json`, `updated_at`).
- **`downloads`**: `id`, `url`, `status` (`downloading`, `ready_to_save`, `saved`, `cancelled`, `failed`), `staging_path`, `suggested_file_name`, `progress`, `error_message`, `created_at`.

### Artwork Caching

- Extract embedded album artwork during scanning/downloading and cache downscaled thumbnails in app cache storage (deduplicated by album/hash) for fast scrolling and reliable URI exposure to Android Auto and system notifications.

---

## 7. Architecture & Platform Boundaries (Android v1 + iOS Future-Proofing)

Organize the Flutter codebase by feature with explicit platform-boundary interfaces so Android-specific implementation details stay isolated and iOS can be added cleanly later:

```text
lib/
  app/                # App entry, custom theme/tokens, routing, shell (bottom nav + mini-player)
  core/
    database/         # SQLite schema, migrations, DAOs
    platform/         # Platform abstraction interfaces & Android implementations
      media_storage/  # Scan Music/Melodica, save via MediaStore, delete file (iOS later: App Documents/Files)
      audio_engine/   # Playback engine + MediaBrowserService / Android Auto handler (iOS later: CarPlay/AVAudioSession)
      metadata/       # Read embedded audio tags & artwork; write tags on download save
  features/
    library/          # Artists -> Albums -> Songs views & state
    player/           # Mini-player, Now Playing sheet, Up Next queue, persistence
    playlists/        # User playlists CRUD + Favorites / Recent smart lists
    search/           # Instant local grouped search
    downloads/        # URL input, background download manager, Review & Save sheet
    settings/         # Theme, library rescan, about/car setup note
```

### Platform Boundaries

1. **`MediaStorageGateway`**: Abstracts listing audio files in the watched music directory, committing a staged download file into the music directory with collision-safe naming, and deleting a file. Android v1 uses MediaStore (`Music/Melodica/`); future iOS uses the app's Files-exposed `Documents/` directory.
2. **`AudioSessionController` / `MediaBrowseHandler`**: Abstracts playback control, audio focus, queue management, and car media browsing. Android v1 bridges to `audio_service` + Android Auto `MediaBrowserService`; future iOS bridges to `AVAudioSession` + `MPPlayableContentManager` / CarPlay.
3. **`MetadataService`**: Abstracts reading embedded tags/artwork and writing tags during the download save flow.

---

## 8. Phased Delivery Plan (Observable-First Milestones)

Each milestone produces a runnable, independently verifiable Android APK slice that builds on the previous milestone.

### Milestone 1: App Shell, Custom Design System & Local Playback Slice
- **Observable Outcome**: Installable Android APK with Melodica's custom dark-first UI shell (4-tab navigation, custom headers, no stock Material look), permission prompt, `Music/Melodica/` scanner, Songs list, and working playback with mini-player and lock-screen notification controls.
- **Key Tickets**: Flutter bootstrap (`com.melodica.app`), custom design tokens & theme, SQLite setup, Android MediaStore scanner for `Music/Melodica/`, basic Songs list, `just_audio` + `audio_service` playback, persistent mini-player.

### Milestone 2: Traditional Library Hierarchy & Full Now Playing Experience
- **Observable Outcome**: Browse Artists -> Albums -> Songs (with Artist showing Albums at top and All Songs below), expand the swipe-up Now Playing sheet with dynamic album-art tinting, seek, shuffle, repeat, and gapless playback.
- **Key Tickets**: Artist & Album aggregation queries (`Album Artist` -> `Artist`), Artwork extraction & caching, Artist Detail & Album Detail screens, dynamic color extraction, full Now Playing sheet, gapless playback + audio focus handling.

### Milestone 3: Up Next Queue & Playback Persistence
- **Observable Outcome**: Manage the Up Next queue (view, drag-to-reorder, remove, Play Next, Add to Queue), force-close and reopen the app to verify exact track, queue, and timestamp restoration.
- **Key Tickets**: Queue state model & persistence in SQLite, Up Next bottom sheet with drag reorder, track overflow menus ("Play Next", "Add to Queue", "Delete from Device").

### Milestone 4: Playlists, Smart Lists & Instant Search
- **Observable Outcome**: Create/rename/delete playlists, add/remove/reorder songs, toggle Favorites, browse Recently Added and Recently Played, and search instantly across Songs, Artists, Albums, and Playlists with grouped results.
- **Key Tickets**: Playlist SQLite tables & CRUD UI, drag-to-reorder playlist tracks, Favorites / Recently Added / Recently Played smart lists, instant local grouped Search screen.

### Milestone 5: Direct URL Downloader & Save-Time Metadata Review
- **Observable Outcome**: Paste a direct audio URL, watch background download progress (with cancel/retry), inspect auto-read metadata, edit Title/Artist/Album/Filename, and save directly into `Music/Melodica/` with immediate appearance in the Library.
- **Key Tickets**: URL validator & background HTTP downloader, Downloads tab UI, embedded metadata reader/writer for staging files, Review & Save bottom sheet, MediaStore commit with auto-rename duplicate handling.

### Milestone 6: Car Integration (Android Auto & Bluetooth AVRCP)
- **Observable Outcome**: Connect Pixel 7 Pro to a car (or Android Auto Desktop Head Unit), verify Bluetooth AVRCP metadata/artwork/steering controls, browse `Playlists`, `Artists`, `Albums`, and `Recent` on Android Auto, and verify auto-resume on connect.
- **Key Tickets**: Android Auto manifest & `MediaBrowserService` browse tree (`Playlists`, `Artists`, `Albums`, `Recent`), artwork content provider exposure for Android Auto, auto-resume media-button handling, physical car & DHU verification.

### Milestone 7: Polish, Hardening & Automated Test Suite
- **Observable Outcome**: Light/Dark/System theme polish, Settings screen, graceful edge-case handling (permissions denied, corrupted files, offline/invalid URLs, external deletions), and automated unit/widget/integration tests passing cleanly.
- **Key Tickets**: Light mode refinement, Settings screen, edge-case hardening, unit tests (metadata, library grouping, playlist/queue logic, duplicate filename resolver), widget tests (navigation, search, playlist flows), release APK build verification.

---

## 9. Edge Cases & Error Handling

- **Permission Denied / Permanently Denied**: Show a clean custom explanation screen with a direct button to open Android App Settings; never crash or show an infinite spinner.
- **Empty `Music/Melodica/` Folder**: Show a welcoming empty state with quick actions to "Download from URL" or instructions on copying songs into `Music/Melodica/`.
- **Corrupted or Unreadable Audio Files**: Skip gracefully during playback (notify user briefly and advance to next track) without crashing the queue or scanner.
- **External File Deletion / Renaming**: On next launch or rescan, remove missing files from SQLite and playlists cleanly; if the persisted last-played track no longer exists, reset playback state safely.
- **Non-Audio Download URLs**: If a URL returns HTML (e.g., a YouTube page or login wall) or an unsupported MIME type, fail fast with a clear message stating only direct audio file URLs are supported.
- **Network Drop During Download**: Mark download as Failed, clean up partial staging file (or allow clean retry), and preserve the URL so the user can retry with one tap.
- **Low Storage Space**: Catch write/download storage errors gracefully and notify the user before committing to MediaStore.
- **Android Auto Artwork & Empty Tabs**: Serve valid fallback icons/artwork if a track has no embedded cover, and display clean empty-category states in Android Auto if no playlists or recent tracks exist yet.

---

## 10. Explicit v1 Non-Goals

The following are intentionally OUT of scope for v1 to keep the product focused, reliable, and fast to ship:

- User accounts, authentication, cloud sync, or any backend server.
- Streaming service integrations or web-page audio extraction (YouTube, Spotify, SoundCloud, etc.).
- Equalizer, audio effects/DSP, crossfade, sleep timer, playback speed controls, or lyrics display.
- Podcast or audiobook modes (chapter markers, per-book resume).
- General in-app ID3 tag editor for existing library tracks (metadata editing is limited to the download Review & Save flow).
- `.m3u` / `.m3u8` playlist file import/export (candidate for v2).
- Desktop (macOS/Windows/Linux) or Web builds.
- iOS build delivery (architecture stays iOS-ready, implementation ships in v2).

---

## 11. Completion Criteria for v1

v1 is complete when all of the following are verified on a real Android device (Pixel 7 Pro) and car/DHU environment:

1. Signed release/sideloadable APK installs cleanly as `com.melodica.app` on Android 10+ (verified on Pixel 7 Pro).
2. Local songs in `Music/Melodica/` (both pre-existing and newly copied) are discovered accurately, while audio outside `Music/Melodica/` is ignored.
3. Direct audio URLs download in the background, allow metadata & filename review/editing before saving, save into `Music/Melodica/` with collision-safe naming, and appear immediately in the library.
4. Artists -> Albums -> Songs hierarchy, Playlists CRUD, Smart Lists (Favorites, Recently Added, Recently Played), and instant grouped Search all work reliably offline.
5. Background playback, gapless transitions, Up Next queue management, playback state persistence, and audio-focus rules (calls, GPS ducking, headphone/Bluetooth disconnect) behave predictably.
6. Bluetooth AVRCP and Android Auto (`Playlists`, `Artists`, `Albums`, `Recent` tabs + auto-resume) work smoothly in a car / Android Auto DHU.
7. Visual design feels cohesive, responsive, and distinctly non-stock Material in both Dark and Light themes.
8. Automated unit and widget tests for core logic and flows pass with zero lint or build warnings.
