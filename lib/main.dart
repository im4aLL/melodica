import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app/melodica_app.dart';
import 'core/artwork/artwork_cache_service.dart';
import 'core/database/melodica_database.dart';
import 'core/database/playlist_repository.dart';
import 'core/database/track_repository.dart';
import 'core/models/playback_state.dart';
import 'core/models/playlist.dart';
import 'core/models/track.dart';
import 'core/platform/media_storage/android_media_storage_gateway.dart';
import 'core/platform/metadata/android_metadata_service.dart';
import 'features/library/library_controller.dart';
import 'features/library/library_sync_service.dart';
import 'features/player/mock_playback_controller.dart';

/// Application entry point for Melodica.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  final MelodicaDatabase database = MelodicaDatabase();
  final TrackRepository trackRepository = TrackRepository(database);
  final PlaylistRepository playlistRepository = PlaylistRepository(database);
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
  final MockPlaybackController playbackController = MockPlaybackController(
    tracks: const <Track>[],
    playlists: const <Playlist>[],
    trackRepository: trackRepository,
    initialState: const PlaybackQueueState(
      currentTrackId: null,
      queueTrackIds: <String>[],
      position: Duration.zero,
      isPlaying: false,
      isShuffleEnabled: false,
      repeatMode: PlaybackRepeatMode.off,
    ),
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
