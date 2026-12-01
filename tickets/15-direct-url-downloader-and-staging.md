# 15 - Direct URL Background Downloader & Staging

- **Status**: Done (Pending Device Verification in Ticket 20)
- **Phase**: Phase 2 - Functional
- **Depends On**: 09

## Goal

Implement direct HTTP/HTTPS audio URL validation and background downloading to an app-private staging directory, wired to the Downloads tab UI with live progress, cancel, retry, and dismiss.

## Scope / Tasks

- [x] Implement URL validation (valid HTTP/HTTPS URL, optional extension check) and pre-flight / response inspection of `Content-Type` and `Content-Disposition` headers.
- [x] Reject non-audio URLs (e.g., HTML web pages like YouTube or login walls) fail-fast with a clear, actionable error message stating only direct audio file URLs are supported.
- [x] Implement a background HTTP download manager writing to an app-private staging folder, supporting multiple queued/concurrent downloads and persisting records in SQLite `downloads`.
- [x] Stream live download progress (percentage, bytes downloaded/total) and status transitions (`downloading` -> `ready_to_save`, `cancelled`, `failed`) to the Downloads tab UI.
- [x] Implement **Cancel** (abort request + delete partial staging file), **Retry** (re-run failed/cancelled URL), and **Dismiss** (remove completed/cancelled/failed entry from history and clean up any orphaned staging file).
- [x] Show a clean Android notification while downloads are active in the background (backed by `DownloadForegroundService` with `FOREGROUND_SERVICE_DATA_SYNC` and `dataSync` foreground service type, falling back to a standard notification if `ForegroundServiceStartNotAllowedException` occurs on API 31+).

## Acceptance Criteria

- Pasting a direct `.mp3`/`.m4a`/`.flac`/`.ogg`/`.wav`/`.opus` URL downloads reliably in the background with live progress and transitions to `Ready to Save`.
- Pasting an HTML webpage URL fails cleanly with a clear error message.
- Cancelling, retrying, and dismissing downloads clean up staging files properly; active downloads retain foreground-service protection while the process/engine is alive, and interrupted downloads recover cleanly through startup reconciliation.

## Verification Notes

- Unit, integration, and widget tests cover URL validation, header inspection, HTTP streaming, stall/size limits, SQLite persistence, staging cleanup, and UI wiring.
- Download size is bounded by a 500 MiB (524.3 MB in decimal UI formatting via `formatDownloadBytes`) per-file cap rather than a pre-flight free-space query; disk-full writes surface as an actionable storage error and remove partial staging files.
- Downloads execute inside the shared `audio_service` FlutterEngine isolate; stopping playback before backgrounding can allow `AudioServicePlugin` to tear down the engine when no activity is attached, with startup reconciliation recovering any interrupted `downloading` rows as retryable failures on next launch.
- Android notification channel delivery is created on first activity attach and kept for the shared engine's lifetime via `DownloadNotificationPlugin` (`FlutterPlugin`), so progress updates and completion cancellations still reach Android after `MainActivity` teardown while the shared engine stays alive. `DownloadForegroundService` enforces a 60-second idle watchdog, handles API 35 `onTimeout` for `dataSync` time limits, posts fallback notifications under a distinct notification ID as dismissible (`setOngoing(false)`) with a 60-second `setTimeoutAfter` timeout, and `MelodicaShell` re-syncs notification state on `AppLifecycleState.resumed`.
- Notification scope decisions (F8 / N2): notifications are active-only ongoing progress indicators using the framework `android.R.drawable.stat_sys_download` icon, with no separate terminal completion/failure notification and no in-app banner when `POST_NOTIFICATIONS` is denied or fallback posting is used.
- Validation scope decision (T12): `AudioUrlValidator` relies on URL and HTTP response header inspection (`Content-Type`, `Content-Disposition`, and file extension) and does not inspect container magic bytes; playable audio validation happens at save time during Ticket 16 metadata extraction.
- Physical Android device verification of `DownloadForegroundService` background survival, activity teardown during an active download (e.g. "Don't keep activities", rotation, or backgrounding while the shared engine stays alive), playback-stopped engine teardown recovery, `POST_NOTIFICATIONS` behavior on API 33+, and notification lifecycle is deferred to device verification (Ticket 20).
