# 15 - Direct URL Background Downloader & Staging

- **Status**: Todo
- **Phase**: Phase 2 - Functional
- **Depends On**: 09

## Goal

Implement direct HTTP/HTTPS audio URL validation and background downloading to an app-private staging directory, wired to the Downloads tab UI with live progress, cancel, retry, and dismiss.

## Scope / Tasks

- [ ] Implement URL validation (valid HTTP/HTTPS URL, optional extension check) and pre-flight / response inspection of `Content-Type` and `Content-Disposition` headers.
- [ ] Reject non-audio URLs (e.g., HTML web pages like YouTube or login walls) fail-fast with a clear, actionable error message stating only direct audio file URLs are supported.
- [ ] Implement a background HTTP download manager writing to an app-private staging folder, supporting multiple queued/concurrent downloads and persisting records in SQLite `downloads`.
- [ ] Stream live download progress (percentage, bytes downloaded/total) and status transitions (`downloading` -> `ready_to_save`, `cancelled`, `failed`) to the Downloads tab UI.
- [ ] Implement **Cancel** (abort request + delete partial staging file), **Retry** (re-run failed/cancelled URL), and **Dismiss** (remove completed/cancelled/failed entry from history and clean up any orphaned staging file).
- [ ] Show a clean Android notification while downloads are active in the background.

## Acceptance Criteria

- Pasting a direct `.mp3`/`.m4a`/`.flac`/`.ogg`/`.wav`/`.opus` URL downloads reliably in the background with live progress and transitions to `Ready to Save`.
- Pasting an HTML webpage URL fails cleanly with a clear error message.
- Cancelling, retrying, and dismissing downloads clean up staging files properly and survive app backgrounding.
