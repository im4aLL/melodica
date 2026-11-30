import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app/melodica_app.dart';
import 'core/artwork/artwork_cache_service.dart';
import 'core/database/melodica_database.dart';
import 'core/database/playback_state_repository.dart';
import 'core/database/playlist_repository.dart';
import 'core/database/track_repository.dart';
import 'core/platform/audio_engine/just_audio_session_controller.dart';
import 'core/platform/media_storage/android_media_storage_gateway.dart';
import 'core/platform/metadata/android_metadata_service.dart';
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
  final TrackRepository trackRepository = TrackRepository(database);
  final PlaylistRepository playlistRepository = PlaylistRepository(database);
  final PlaybackStateRepository playbackStateRepository =
      PlaybackStateRepository(database);
  final AndroidMediaStorageGateway mediaStorageGateway =
      AndroidMediaStorageGateway();
  final AndroidMetadataService metadataService = AndroidMetadataService();
  final ArtworkCacheService artworkCacheService = ArtworkCacheService();
  final LibrarySyncService syncService = LibrarySyncService(
    mediaStorageGateway: mediaStorageGateway,
    trackRepository: trackRepository,
    metadataService: metadataService,
    artworkCacheService: artworkCacheService,
  );
  final JustAudioSessionController audioSessionController =
      JustAudioSessionController();

  try {
    await audioSessionController.initialize();
  } catch (error) {
    debugPrint('AudioSessionController init deferred: $error');
  }

  final MockPlaybackController playbackController = MockPlaybackController.live(
    trackRepository: trackRepository,
    playlistRepository: playlistRepository,
    playbackStateRepository: playbackStateRepository,
    audioSessionController: audioSessionController,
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
    ),
  );
}
