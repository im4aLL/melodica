import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app/melodica_app.dart';
import 'core/artwork/artwork_cache_service.dart';
import 'core/database/app_settings_repository.dart';
import 'core/database/download_repository.dart';
import 'core/database/melodica_database.dart';
import 'core/database/playback_state_repository.dart';
import 'core/database/playlist_repository.dart';
import 'core/database/track_repository.dart';
import 'core/platform/audio_engine/car_media_browse_catalog.dart';
import 'core/platform/audio_engine/just_audio_session_controller.dart';
import 'core/platform/downloads/android_download_notification_service.dart';
import 'core/platform/media_storage/android_media_storage_gateway.dart';
import 'core/platform/metadata/android_metadata_service.dart';
import 'features/downloads/direct_audio_download_manager.dart';
import 'features/downloads/download_staging_store.dart';
import 'features/downloads/downloads_controller.dart';
import 'features/library/library_controller.dart';
import 'features/library/library_sync_service.dart';
import 'features/player/mock_playback_controller.dart';

/// Application entry point for Melodica.
///
/// [JustAudioSessionController] is intentionally owned for the full process
/// lifetime so the Android foreground `AudioService` continues serving lock
/// screen and notification controls while the UI is backgrounded.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  final MelodicaDatabase database = MelodicaDatabase();
  final AppSettingsRepository settingsRepository = AppSettingsRepository(
    database,
  );
  final TrackRepository trackRepository = TrackRepository(database);
  final PlaylistRepository playlistRepository = PlaylistRepository(database);
  final PlaybackStateRepository playbackStateRepository =
      PlaybackStateRepository(database);
  final DownloadRepository downloadRepository = DownloadRepository(database);
  final JustAudioSessionController audioSessionController =
      JustAudioSessionController();
  final CarMediaBrowseCatalog carBrowseCatalog = CarMediaBrowseCatalog(
    trackRepository: trackRepository,
    playlistRepository: playlistRepository,
    playbackStateRepository: playbackStateRepository,
    sessionController: audioSessionController,
  );

  // Start AudioService initialization as early as possible so queued cold-start
  // Android Auto commands (`getChildren("recent")`, `prepare`, `play`) flush
  // without waiting on unrelated UI startup work.
  final Future<void> audioInitFuture = audioSessionController
      .initialize(browseDelegate: carBrowseCatalog)
      .catchError((Object error) {
        debugPrint('AudioSessionController init deferred: $error');
      });

  ThemeMode initialThemeMode = ThemeMode.dark;

  try {
    initialThemeMode = await settingsRepository.loadThemeMode();
  } catch (error) {
    debugPrint('Failed to hydrate persisted theme mode: $error');
  }

  final AndroidMediaStorageGateway mediaStorageGateway =
      AndroidMediaStorageGateway();
  final AndroidMetadataService metadataService = AndroidMetadataService();
  final AndroidDownloadNotificationService downloadNotificationService =
      AndroidDownloadNotificationService();
  final ArtworkCacheService artworkCacheService = ArtworkCacheService();
  final DownloadStagingStore downloadStagingStore = DownloadStagingStore();
  final DirectAudioDownloadManager downloadManager = DirectAudioDownloadManager(
    downloadRepository: downloadRepository,
    stagingStore: downloadStagingStore,
    notificationService: downloadNotificationService,
    metadataService: metadataService,
    mediaStorageGateway: mediaStorageGateway,
    trackRepository: trackRepository,
    artworkCacheService: artworkCacheService,
  );
  final DownloadsController downloadsController = DownloadsController.live(
    downloadManager: downloadManager,
  );
  final LibrarySyncService syncService = LibrarySyncService(
    mediaStorageGateway: mediaStorageGateway,
    trackRepository: trackRepository,
    metadataService: metadataService,
    artworkCacheService: artworkCacheService,
  );

  await audioInitFuture;

  final MockPlaybackController playbackController = MockPlaybackController.live(
    trackRepository: trackRepository,
    playlistRepository: playlistRepository,
    playbackStateRepository: playbackStateRepository,
    audioSessionController: audioSessionController,
    artworkCacheService: artworkCacheService,
  );
  final LibraryController libraryController = LibraryController(
    mediaStorageGateway: mediaStorageGateway,
    syncService: syncService,
    trackRepository: trackRepository,
    playlistRepository: playlistRepository,
    playbackController: playbackController,
  );

  runApp(
    MelodicaApp(
      playbackController: playbackController,
      libraryController: libraryController,
      downloadsController: downloadsController,
      settingsRepository: settingsRepository,
      initialThemeMode: initialThemeMode,
    ),
  );
}
