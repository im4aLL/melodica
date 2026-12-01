import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'musicbrainz_lookup_models.dart';

export 'musicbrainz_lookup_models.dart';

/// Factory creating an [HttpClient] for MusicBrainz and Cover Art Archive calls.
typedef LookupHttpClientFactory = HttpClient Function();

/// Client for querying MusicBrainz WS v2 recordings and fetching cover art
/// from the Cover Art Archive.
class MusicBrainzLookupClient {
  /// Creates a [MusicBrainzLookupClient].
  ///
  /// Inject [httpClientFactory] in tests to stub HTTP responses without
  /// performing live network requests.
  MusicBrainzLookupClient({
    LookupHttpClientFactory? httpClientFactory,
    this.timeout = defaultTimeout,
    this.retryDelay = defaultRetryDelay,
    this.enableItunesFallback = true,
    this.userAgent = defaultUserAgent,
  }) : _httpClientFactory = httpClientFactory ?? HttpClient.new {
    if (timeout <= Duration.zero) {
      throw ArgumentError.value(
        timeout,
        'timeout',
        'Must be greater than zero.',
      );
    }
    if (retryDelay < Duration.zero) {
      throw ArgumentError.value(
        retryDelay,
        'retryDelay',
        'Must not be negative.',
      );
    }
  }

  /// Default `User-Agent` header sent to MusicBrainz and Cover Art Archive.
  static const String defaultUserAgent =
      'Melodica/1.0 (https://github.com/habibhadi/melodica)';

  /// Default request timeout for metadata and artwork lookups.
  static const Duration defaultTimeout = Duration(seconds: 10);

  /// Default delay before retrying a MusicBrainz 503/429 rate-limit response.
  static const Duration defaultRetryDelay = Duration(milliseconds: 1100);

  /// Request timeout applied to connection establishment and response reads.
  final Duration timeout;

  /// Delay waited before retrying once when MusicBrainz returns 503 or 429.
  final Duration retryDelay;

  /// Whether to fall back to iTunes Search API when MusicBrainz remains busy.
  final bool enableItunesFallback;

  /// `User-Agent` header value required by MusicBrainz API guidelines.
  final String userAgent;

  final LookupHttpClientFactory _httpClientFactory;

  /// Searches MusicBrainz WS v2 recordings matching [title] and optional
  /// [artist], retrying once on rate-limit responses and falling back to
  /// iTunes Search API if MusicBrainz remains busy.
  ///
  /// Returns an empty list when [title] is blank or no recordings match.
  /// Throws [MetadataLookupException] with a user-facing message on network,
  /// timeout, non-200 HTTP status, or malformed JSON errors.
  Future<List<MusicBrainzMatch>> searchRecordings({
    required String title,
    String? artist,
    int limit = 5,
  }) async {
    final String trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) {
      return const <MusicBrainzMatch>[];
    }

    final String? trimmedArtist = _nonEmptyOrNull(artist);
    final int clampedLimit = limit.clamp(1, 25);
    final String query = _buildRecordingQuery(
      title: trimmedTitle,
      artist: trimmedArtist,
    );
    final Uri uri = Uri.https(
      'musicbrainz.org',
      '/ws/2/recording',
      <String, String>{
        'query': query,
        'fmt': 'json',
        'limit': '$clampedLimit',
      },
    );

    try {
      final String responseBody = await _getJsonTextWithRateLimitRetry(uri);
      final List<MusicBrainzMatch> matches =
          _parseRecordingsResponse(responseBody);
      if (matches.isNotEmpty) {
        return matches;
      }

      if (enableItunesFallback) {
        final List<MusicBrainzMatch>? fallback = await _searchItunesWithTitleFallback(
          title: trimmedTitle,
          artist: trimmedArtist,
          limit: clampedLimit,
        );
        if (fallback != null && fallback.isNotEmpty) {
          return fallback;
        }
      }

      return const <MusicBrainzMatch>[];
    } on _RateLimitedException catch (error) {
      if (enableItunesFallback) {
        final List<MusicBrainzMatch>? fallback = await _searchItunesWithTitleFallback(
          title: trimmedTitle,
          artist: trimmedArtist,
          limit: clampedLimit,
        );
        if (fallback != null) {
          return fallback;
        }
      }
      throw MetadataLookupException(
        'MusicBrainz is temporarily busy. Please try again in a moment.',
        cause: error,
      );
    }
  }

  /// Fetches 500px front cover art bytes from [artworkUrl] (if present) or
  /// from the Cover Art Archive for [releaseId], falling back to
  /// [releaseGroupId] when the release returns HTTP 404.
  ///
  /// Returns `null` gracefully when no artwork exists or fetching fails.
  Future<Uint8List?> fetchCoverArt({
    String? releaseId,
    String? releaseGroupId,
    String? artworkUrl,
  }) async {
    final String? trimmedArtworkUrl = _nonEmptyOrNull(artworkUrl);
    if (trimmedArtworkUrl != null) {
      final Uri? parsed = Uri.tryParse(trimmedArtworkUrl);
      if (parsed != null) {
        final ({int statusCode, Uint8List? bytes}) directResponse =
            await _tryGetBytes(parsed);
        if (directResponse.bytes != null) {
          return directResponse.bytes;
        }
      }
    }

    final String? trimmedReleaseId = _nonEmptyOrNull(releaseId);
    final String? trimmedReleaseGroupId = _nonEmptyOrNull(releaseGroupId);

    if (trimmedReleaseId != null) {
      final ({int statusCode, Uint8List? bytes}) releaseResponse =
          await _tryGetBytes(
        Uri.https(
          'coverartarchive.org',
          '/release/$trimmedReleaseId/front-500',
        ),
      );
      if (releaseResponse.bytes != null) {
        return releaseResponse.bytes;
      }
      if (releaseResponse.statusCode != HttpStatus.notFound &&
          releaseResponse.statusCode != 0) {
        return null;
      }
    }

    if (trimmedReleaseGroupId != null) {
      final ({int statusCode, Uint8List? bytes}) groupResponse =
          await _tryGetBytes(
        Uri.https(
          'coverartarchive.org',
          '/release-group/$trimmedReleaseGroupId/front-500',
        ),
      );
      return groupResponse.bytes;
    }

    return null;
  }

  /// Builds a Lucene query string for MusicBrainz `/ws/2/recording`.
  static String _buildRecordingQuery({
    required String title,
    String? artist,
  }) {
    final String escapedTitle = _escapeLucenePhrase(title);
    if (artist == null || artist.isEmpty) {
      return 'recording:"$escapedTitle"';
    }

    final String escapedArtist = _escapeLucenePhrase(artist);
    return 'recording:"$escapedTitle" AND artist:"$escapedArtist"';
  }

  /// Escapes backslash and double-quote characters for Lucene quoted phrases.
  static String _escapeLucenePhrase(String value) {
    return value.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
  }

  /// Performs an HTTP GET request expecting a UTF-8 JSON body, retrying once
  /// after [retryDelay] when MusicBrainz responds with 503 or 429.
  Future<String> _getJsonTextWithRateLimitRetry(Uri uri) async {
    try {
      return await _getJsonText(uri);
    } on _RateLimitedException {
      if (retryDelay > Duration.zero) {
        await Future<void>.delayed(retryDelay);
      }
      return _getJsonText(uri);
    }
  }

  /// Performs an HTTP GET request expecting a UTF-8 JSON body.
  Future<String> _getJsonText(Uri uri) async {
    final HttpClient client = _httpClientFactory();
    client.connectionTimeout = timeout;

    try {
      final HttpClientRequest request = await client.getUrl(uri).timeout(timeout);
      request.headers.set(HttpHeaders.userAgentHeader, userAgent);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');

      final HttpClientResponse response = await request.close().timeout(timeout);
      final String body =
          await utf8.decoder.bind(response).join().timeout(timeout);

      if (response.statusCode == HttpStatus.serviceUnavailable ||
          response.statusCode == 429) {
        throw const _RateLimitedException();
      }

      if (response.statusCode != HttpStatus.ok) {
        throw MetadataLookupException(
          'MusicBrainz lookup failed (HTTP ${response.statusCode}).',
        );
      }

      return body;
    } on _RateLimitedException {
      rethrow;
    } on MetadataLookupException {
      rethrow;
    } on TimeoutException catch (error) {
      throw MetadataLookupException(
        'MusicBrainz lookup timed out. Please check your connection and try again.',
        cause: error,
      );
    } on SocketException catch (error) {
      throw MetadataLookupException(
        'Could not reach MusicBrainz. Please check your internet connection.',
        cause: error,
      );
    } on HttpException catch (error) {
      throw MetadataLookupException(
        'Network error while contacting MusicBrainz.',
        cause: error,
      );
    } on Object catch (error) {
      throw MetadataLookupException(
        'Could not complete MusicBrainz lookup.',
        cause: error,
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Performs an HTTP GET request for binary image bytes, returning status 0
  /// and `null` bytes if a network or timeout error occurs.
  Future<({int statusCode, Uint8List? bytes})> _tryGetBytes(Uri uri) async {
    final HttpClient client = _httpClientFactory();
    client.connectionTimeout = timeout;

    try {
      final HttpClientRequest request = await client.getUrl(uri).timeout(timeout);
      request.headers.set(HttpHeaders.userAgentHeader, userAgent);
      request.followRedirects = true;

      final HttpClientResponse response = await request.close().timeout(timeout);
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>().timeout(timeout);
        return (statusCode: response.statusCode, bytes: null);
      }

      final BytesBuilder builder = BytesBuilder(copy: false);
      await for (final List<int> chunk in response.timeout(timeout)) {
        builder.add(chunk);
      }

      final Uint8List bytes = builder.takeBytes();
      if (bytes.isEmpty) {
        return (statusCode: response.statusCode, bytes: null);
      }

      return (statusCode: response.statusCode, bytes: bytes);
    } on Object {
      return (statusCode: 0, bytes: null);
    } finally {
      client.close(force: true);
    }
  }

  /// Parses the JSON payload from MusicBrainz `/ws/2/recording`.
  static List<MusicBrainzMatch> _parseRecordingsResponse(String body) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException catch (error) {
      throw MetadataLookupException(
        'Received an unexpected response from MusicBrainz.',
        cause: error,
      );
    }

    if (decoded is! Map<String, dynamic>) {
      throw const MetadataLookupException(
        'Received an unexpected response from MusicBrainz.',
      );
    }

    final Object? rawRecordings = decoded['recordings'];
    if (rawRecordings == null) {
      return const <MusicBrainzMatch>[];
    }

    if (rawRecordings is! List<dynamic>) {
      throw const MetadataLookupException(
        'Received an unexpected response from MusicBrainz.',
      );
    }

    final List<({MusicBrainzMatch match, int score, int index})> scored =
        <({MusicBrainzMatch match, int score, int index})>[];
    for (int index = 0; index < rawRecordings.length; index++) {
      final Object? entry = rawRecordings[index];
      if (entry is! Map<String, dynamic>) {
        continue;
      }

      final ({MusicBrainzMatch match, int score})? parsed =
          _parseRecordingEntry(entry);
      if (parsed != null) {
        scored.add((match: parsed.match, score: parsed.score, index: index));
      }
    }

    scored.sort((a, b) {
      final int byScore = b.score.compareTo(a.score);
      return byScore != 0 ? byScore : a.index.compareTo(b.index);
    });

    return scored
        .map((({MusicBrainzMatch match, int score, int index}) e) => e.match)
        .toList(growable: false);
  }

  /// Parses a single recording map into a [MusicBrainzMatch] and quality score,
  /// returning `null` if the recording has no usable title.
  static ({MusicBrainzMatch match, int score})? _parseRecordingEntry(
    Map<String, dynamic> entry,
  ) {
    final String? title = _nonEmptyOrNull(entry['title'] as String?);
    if (title == null) {
      return null;
    }

    final String recordingId = entry['id'] as String? ?? '';
    final String artist = _parseArtistCredit(entry['artist-credit']);
    final ({
      String album,
      String? releaseId,
      String? releaseGroupId,
      String? releaseDate,
      int score,
    }) release = _parsePrimaryRelease(
      entry['releases'],
      fallbackDate: entry['first-release-date'] as String?,
    );

    int score = release.score;
    if (entry['video'] == true) {
      score -= 150;
    }

    final String disambiguation =
        (entry['disambiguation'] as String? ?? '').toLowerCase();
    if (_looksLikeLiveOrBootleg(disambiguation) ||
        _looksLikeLiveOrBootleg(title.toLowerCase())) {
      score -= 100;
    }

    return (
      match: MusicBrainzMatch(
        recordingId: recordingId,
        title: title,
        artist: artist,
        album: release.album,
        releaseId: release.releaseId,
        releaseGroupId: release.releaseGroupId,
        releaseDate: release.releaseDate,
      ),
      score: score,
    );
  }

  /// Formats a MusicBrainz `artist-credit` list into a display string.
  static String _parseArtistCredit(Object? rawCredits) {
    if (rawCredits is! List<dynamic> || rawCredits.isEmpty) {
      return 'Unknown Artist';
    }

    final StringBuffer buffer = StringBuffer();
    for (final Object? item in rawCredits) {
      if (item is! Map<String, dynamic>) {
        continue;
      }

      final String? directName = _nonEmptyOrNull(item['name'] as String?);
      final Map<String, dynamic>? artistMap =
          item['artist'] as Map<String, dynamic>?;
      final String? nestedName = _nonEmptyOrNull(artistMap?['name'] as String?);
      final String? name = directName ?? nestedName;
      if (name == null) {
        continue;
      }

      buffer.write(name);
      final String? joinPhrase = item['joinphrase'] as String?;
      if (joinPhrase != null && joinPhrase.isNotEmpty) {
        buffer.write(joinPhrase);
      }
    }

    final String resolved = buffer.toString().trim();
    return resolved.isEmpty ? 'Unknown Artist' : resolved;
  }

  /// Extracts the highest-quality album release (preferring official studio
  /// albums over live, tour, bootleg, or compilation releases).
  static ({
    String album,
    String? releaseId,
    String? releaseGroupId,
    String? releaseDate,
    int score,
  }) _parsePrimaryRelease(Object? rawReleases, {String? fallbackDate}) {
    if (rawReleases is! List<dynamic> || rawReleases.isEmpty) {
      return (
        album: '',
        releaseId: null,
        releaseGroupId: null,
        releaseDate: _nonEmptyOrNull(fallbackDate),
        score: -50,
      );
    }

    Map<String, dynamic>? selected;
    int bestScore = -100000;
    String bestDate = '9999-99-99';

    for (final Object? item in rawReleases) {
      if (item is! Map<String, dynamic>) {
        continue;
      }

      final int score = _scoreRelease(item);
      final String date =
          _nonEmptyOrNull(item['date'] as String?) ?? '9999-99-99';

      if (selected == null ||
          score > bestScore ||
          (score == bestScore && date.compareTo(bestDate) < 0)) {
        selected = item;
        bestScore = score;
        bestDate = date;
      }
    }

    if (selected == null) {
      return (
        album: '',
        releaseId: null,
        releaseGroupId: null,
        releaseDate: _nonEmptyOrNull(fallbackDate),
        score: -50,
      );
    }

    final Map<String, dynamic>? releaseGroup =
        selected['release-group'] as Map<String, dynamic>?;

    return (
      album: _nonEmptyOrNull(selected['title'] as String?) ?? '',
      releaseId: _nonEmptyOrNull(selected['id'] as String?),
      releaseGroupId: _nonEmptyOrNull(releaseGroup?['id'] as String?),
      releaseDate:
          _nonEmptyOrNull(selected['date'] as String?) ??
          _nonEmptyOrNull(fallbackDate),
      score: bestScore,
    );
  }

  /// Scores a MusicBrainz release object so official studio albums rank above
  /// live/tour releases, bootlegs, promos, and compilations.
  static int _scoreRelease(Map<String, dynamic> release) {
    int score = 0;

    final String? title = _nonEmptyOrNull(release['title'] as String?);
    if (title != null) {
      score += 10;
      if (_looksLikeLiveOrBootleg(title.toLowerCase())) {
        score -= 80;
      }
    }

    final String status =
        (release['status'] as String? ?? '').trim().toLowerCase();
    switch (status) {
      case 'official':
        score += 100;
      case 'promotion':
        score -= 40;
      case 'pseudo-release':
        score -= 80;
      case 'bootleg':
        score -= 120;
    }

    final Map<String, dynamic>? releaseGroup =
        release['release-group'] as Map<String, dynamic>?;
    if (releaseGroup != null) {
      final String primaryType =
          (releaseGroup['primary-type'] as String? ?? '').trim().toLowerCase();
      switch (primaryType) {
        case 'album':
          score += 60;
        case 'ep':
          score += 30;
        case 'single':
          score += 15;
        case 'broadcast':
        case 'other':
          score -= 30;
      }

      final Object? rawSecondary = releaseGroup['secondary-types'];
      if (rawSecondary is List<dynamic> && rawSecondary.isNotEmpty) {
        for (final Object? type in rawSecondary) {
          final String lower = type.toString().trim().toLowerCase();
          if (lower == 'live' ||
              lower == 'dj-mix' ||
              lower == 'interview' ||
              lower == 'audio drama' ||
              lower == 'spokenword') {
            score -= 90;
          } else if (lower == 'compilation' ||
              lower == 'remix' ||
              lower == 'mixtape/street') {
            score -= 60;
          } else {
            score -= 20;
          }
        }
      }
    }

    return score;
  }

  /// Returns `true` when [lowerText] contains common live, tour, or bootleg
  /// markers.
  static bool _looksLikeLiveOrBootleg(String lowerText) {
    if (lowerText.isEmpty) {
      return false;
    }

    return RegExp(
      r'\b(live|tour|concert|bootleg|unplugged|sessions? at)\b',
    ).hasMatch(lowerText);
  }

  /// Queries iTunes Search API with [title] and [artist], falling back to a
  /// title-only iTunes query when [artist] is provided and yields no matches.
  Future<List<MusicBrainzMatch>?> _searchItunesWithTitleFallback({
    required String title,
    String? artist,
    required int limit,
  }) async {
    final List<MusicBrainzMatch>? combined = await _trySearchItunes(
      title: title,
      artist: artist,
      limit: limit,
    );
    if (combined == null || combined.isNotEmpty || artist == null) {
      return combined;
    }

    return _trySearchItunes(
      title: title,
      limit: limit,
    );
  }

  /// Queries iTunes Search API as a best-effort fallback when MusicBrainz is
  /// rate-limited or temporarily unavailable, returning `null` on failure.
  Future<List<MusicBrainzMatch>?> _trySearchItunes({
    required String title,
    String? artist,
    required int limit,
  }) async {
    final String term = artist == null ? title : '$title $artist';
    final Uri uri = Uri.https(
      'itunes.apple.com',
      '/search',
      <String, String>{
        'term': term,
        'entity': 'song',
        'limit': '$limit',
      },
    );

    try {
      final String body = await _getJsonText(uri);
      return _parseItunesResponse(body);
    } on Object {
      return null;
    }
  }

  /// Parses the JSON payload from iTunes Search API `/search`.
  static List<MusicBrainzMatch> _parseItunesResponse(String body) {
    final Object? decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      return const <MusicBrainzMatch>[];
    }

    final Object? rawResults = decoded['results'];
    if (rawResults is! List<dynamic>) {
      return const <MusicBrainzMatch>[];
    }

    final List<({MusicBrainzMatch match, bool isLive, int index})> scored =
        <({MusicBrainzMatch match, bool isLive, int index})>[];
    for (int index = 0; index < rawResults.length; index++) {
      final Object? entry = rawResults[index];
      if (entry is! Map<String, dynamic>) {
        continue;
      }

      final String? title = _nonEmptyOrNull(entry['trackName'] as String?);
      final String? artist = _nonEmptyOrNull(entry['artistName'] as String?);
      if (title == null || artist == null) {
        continue;
      }

      final String album =
          _nonEmptyOrNull(entry['collectionName'] as String?) ?? '';
      final Object? trackId = entry['trackId'];
      final String? rawArtwork =
          _nonEmptyOrNull(entry['artworkUrl100'] as String?) ??
          _nonEmptyOrNull(entry['artworkUrl60'] as String?);
      final String? artworkUrl = rawArtwork?.replaceAll(
        RegExp(r'/\d+x\d+bb\.'),
        '/600x600bb.',
      );

      final bool isLive =
          _looksLikeLiveOrBootleg(title.toLowerCase()) ||
          _looksLikeLiveOrBootleg(album.toLowerCase());

      scored.add((
        match: MusicBrainzMatch(
          recordingId: 'itunes_${trackId ?? index}',
          title: title,
          artist: artist,
          album: album,
          releaseDate: _nonEmptyOrNull(entry['releaseDate'] as String?),
          artworkUrl: artworkUrl,
        ),
        isLive: isLive,
        index: index,
      ));
    }

    scored.sort((a, b) {
      if (a.isLive != b.isLive) {
        return a.isLive ? 1 : -1;
      }
      return a.index.compareTo(b.index);
    });

    return List<MusicBrainzMatch>.unmodifiable(
      scored.map((({MusicBrainzMatch match, bool isLive, int index}) e) => e.match),
    );
  }

  /// Returns the trimmed string when non-empty, or `null` otherwise.
  static String? _nonEmptyOrNull(String? value) {
    final String? trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return null;
    }
    return trimmed;
  }
}

/// Internal sentinel exception raised on HTTP 429 or 503 rate-limit replies.
class _RateLimitedException implements Exception {
  /// Creates a [_RateLimitedException].
  const _RateLimitedException();
}
