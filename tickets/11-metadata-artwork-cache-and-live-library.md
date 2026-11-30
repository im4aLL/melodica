# 11 - Metadata Extraction, Artwork Cache & Live Library

- **Status**: Todo
- **Phase**: Phase 2 - Functional
- **Depends On**: 10

## Goal

Read real embedded metadata and album artwork from audio files in `Music/Melodica/`, cache downscaled artwork thumbnails on disk, extract dynamic artwork colors, and connect the entire Library UI (Artists -> Albums -> Songs) to live SQLite data.

## Scope / Tasks

- [ ] Implement `MetadataService` reading embedded tags (`title`, `artist`, `albumArtist`, `album`, `trackNumber`, `discNumber`, `duration`, embedded cover art) for `.mp3`, `.m4a`, `.flac`, `.ogg`, `.wav`, and `.opus`.
- [ ] Enforce grouping and fallback rules: group Artists by `Album Artist` with fallback to `Artist`; fallback missing fields to `"Unknown Artist"`, `"Unknown Album"`, and filename without extension as Title.
- [ ] Extract and cache downscaled album artwork thumbnails in app cache storage (deduplicated by hash/album) so list scrolling stays fast and artwork can later be shared with notifications and Android Auto.
- [ ] Extract real dominant/accent color palettes from cached artwork (with WCAG contrast guards) to drive dynamic tinting on Mini-Player and Now Playing.
- [ ] Replace Phase 1 mock fixtures in the Library tab (**Artists**, **Albums**, **Songs**, **Artist Detail**, **Album Detail**, Songs sort options, and empty `Music/Melodica/` state) with live SQLite queries.
- [ ] Verify Artist Detail shows Albums at the top (only albums containing songs by that artist) and All Songs below (including loose songs without an album), and Album Detail sorts by disc number -> track number -> title.

## Acceptance Criteria

- Real local songs in `Music/Melodica/` appear accurately across Artists, Albums, and Songs with embedded artwork and proper fallbacks for untagged files.
- Removing all songs from `Music/Melodica/` displays the custom empty folder state cleanly.
- Scrolling large track/album lists remains smooth with cached thumbnails.
