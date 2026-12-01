import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:melodica/core/metadata_lookup/musicbrainz_lookup_client.dart';

/// Recorded HTTP request made through [_FakeHttpClient].
class _RecordedRequest {
  const _RecordedRequest({
    required this.uri,
    required this.headers,
  });

  final Uri uri;
  final Map<String, List<String>> headers;
}

/// Stubbed HTTP response or exception for [_FakeHttpClient].
class _StubResponse {
  const _StubResponse.bytes({
    required this.statusCode,
    required this.bytes,
  }) : error = null;

  _StubResponse.json(int statusCode, Object payload)
      : this.bytes(
          statusCode: statusCode,
          bytes: utf8.encode(jsonEncode(payload)),
        );

  _StubResponse.text(int statusCode, String text)
      : this.bytes(
          statusCode: statusCode,
          bytes: utf8.encode(text),
        );

  const _StubResponse.error(this.error)
      : statusCode = 0,
        bytes = const <int>[];

  final int statusCode;
  final List<int> bytes;
  final Object? error;
}

typedef _RequestHandler = FutureOr<_StubResponse> Function(Uri uri);

/// Minimal fake [HttpHeaders] capturing header values for assertions.
class _FakeHttpHeaders implements HttpHeaders {
  final Map<String, List<String>> values = <String, List<String>>{};

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    values[name.toLowerCase()] = <String>[value.toString()];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Minimal fake [HttpClientResponse] streaming fixed bytes.
class _FakeHttpClientResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _FakeHttpClientResponse({
    required this.statusCode,
    required this._bytes,
  });

  @override
  final int statusCode;

  final List<int> _bytes;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    final Stream<List<int>> stream = _bytes.isEmpty
        ? const Stream<List<int>>.empty()
        : Stream<List<int>>.value(_bytes);
    return stream.listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Minimal fake [HttpClientRequest] delegating `close()` to [_handler].
class _FakeHttpClientRequest implements HttpClientRequest {
  _FakeHttpClientRequest({
    required this.uri,
    required this._handler,
    required this._recordedRequests,
  });

  @override
  final Uri uri;

  @override
  final _FakeHttpHeaders headers = _FakeHttpHeaders();

  @override
  bool followRedirects = true;

  final _RequestHandler _handler;
  final List<_RecordedRequest> _recordedRequests;

  @override
  Future<HttpClientResponse> close() async {
    _recordedRequests.add(
      _RecordedRequest(
        uri: uri,
        headers: Map<String, List<String>>.of(headers.values),
      ),
    );

    final _StubResponse stub = await _handler(uri);
    if (stub.error != null) {
      throw stub.error!;
    }

    return _FakeHttpClientResponse(
      statusCode: stub.statusCode,
      bytes: stub.bytes,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Minimal fake [HttpClient] for deterministic MusicBrainz/Cover Art tests.
class _FakeHttpClient implements HttpClient {
  _FakeHttpClient({
    required this._handler,
    required this._recordedRequests,
  });

  final _RequestHandler _handler;
  final List<_RecordedRequest> _recordedRequests;

  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    return _FakeHttpClientRequest(
      uri: url,
      handler: _handler,
      recordedRequests: _recordedRequests,
    );
  }

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('MusicBrainzLookupClient', () {
    test(
      'searchRecordings queries MusicBrainz with User-Agent and parses matches',
      () async {
        final List<_RecordedRequest> requests = <_RecordedRequest>[];
        final MusicBrainzLookupClient client = MusicBrainzLookupClient(
          httpClientFactory: () => _FakeHttpClient(
            recordedRequests: requests,
            handler: (Uri uri) {
              return _StubResponse.json(200, <String, Object?>{
                'recordings': <Object?>[
                  <String, Object?>{
                    'id': 'rec-1',
                    'title': 'Midnight City',
                    'artist-credit': <Object?>[
                      <String, Object?>{'name': 'M83', 'joinphrase': ''},
                    ],
                    'releases': <Object?>[
                      <String, Object?>{
                        'id': 'rel-1',
                        'title': "Hurry Up, We're Dreaming",
                        'date': '2011-10-18',
                        'release-group': <String, Object?>{'id': 'rg-1'},
                      },
                    ],
                  },
                  <String, Object?>{
                    'id': 'rec-2',
                    'title': 'Midnight City (Feat. Guest)',
                    'artist-credit': <Object?>[
                      <String, Object?>{
                        'artist': <String, Object?>{'name': 'M83'},
                        'joinphrase': ' feat. ',
                      },
                      <String, Object?>{'name': 'Guest'},
                    ],
                    'first-release-date': '2012',
                  },
                ],
              });
            },
          ),
        );

        final List<MusicBrainzMatch> matches = await client.searchRecordings(
          title: 'Midnight City',
          artist: 'M83',
        );

        expect(requests, hasLength(1));
        final _RecordedRequest req = requests.single;
        expect(req.uri.host, 'musicbrainz.org');
        expect(req.uri.path, '/ws/2/recording');
        expect(req.uri.queryParameters['fmt'], 'json');
        expect(req.uri.queryParameters['limit'], '5');
        expect(
          req.uri.queryParameters['query'],
          'recording:"Midnight City" AND artist:"M83"',
        );
        expect(
          req.headers['user-agent'],
          <String>[MusicBrainzLookupClient.defaultUserAgent],
        );

        expect(matches, hasLength(2));
        expect(matches[0].recordingId, 'rec-1');
        expect(matches[0].title, 'Midnight City');
        expect(matches[0].artist, 'M83');
        expect(matches[0].album, "Hurry Up, We're Dreaming");
        expect(matches[0].releaseId, 'rel-1');
        expect(matches[0].releaseGroupId, 'rg-1');
        expect(matches[0].releaseDate, '2011-10-18');
        expect(matches[0].releaseYear, '2011');

        expect(matches[1].artist, 'M83 feat. Guest');
        expect(matches[1].album, '');
        expect(matches[1].releaseDate, '2012');
        expect(matches[1].releaseYear, '2012');
      },
    );

    test(
      'searchRecordings returns empty list for blank title without HTTP call',
      () async {
        final List<_RecordedRequest> requests = <_RecordedRequest>[];
        final MusicBrainzLookupClient client = MusicBrainzLookupClient(
          httpClientFactory: () => _FakeHttpClient(
            recordedRequests: requests,
            handler: (_) => _StubResponse.json(200, <String, Object?>{}),
          ),
        );

        final List<MusicBrainzMatch> matches = await client.searchRecordings(
          title: '   ',
          artist: 'Artist',
        );

        expect(matches, isEmpty);
        expect(requests, isEmpty);
      },
    );

    test('searchRecordings returns empty list when recordings array is empty',
        () async {
      final MusicBrainzLookupClient client = MusicBrainzLookupClient(
        httpClientFactory: () => _FakeHttpClient(
          recordedRequests: <_RecordedRequest>[],
          handler: (_) => _StubResponse.json(200, <String, Object?>{
            'recordings': <Object?>[],
          }),
        ),
      );

      final List<MusicBrainzMatch> matches = await client.searchRecordings(
        title: 'Unknown Song',
      );

      expect(matches, isEmpty);
    });

    test('searchRecordings throws MetadataLookupException on non-200 status',
        () async {
      final MusicBrainzLookupClient client = MusicBrainzLookupClient(
        httpClientFactory: () => _FakeHttpClient(
          recordedRequests: <_RecordedRequest>[],
          handler: (_) => _StubResponse.text(500, 'Server Error'),
        ),
      );

      await expectLater(
        () => client.searchRecordings(title: 'Test'),
        throwsA(
          isA<MetadataLookupException>().having(
            (MetadataLookupException e) => e.message,
            'message',
            contains('HTTP 500'),
          ),
        ),
      );
    });

    test(
      'searchRecordings throws friendly MetadataLookupException on 503 when fallback is disabled',
      () async {
        final MusicBrainzLookupClient client = MusicBrainzLookupClient(
          retryDelay: Duration.zero,
          enableItunesFallback: false,
          httpClientFactory: () => _FakeHttpClient(
            recordedRequests: <_RecordedRequest>[],
            handler: (_) => _StubResponse.text(503, 'Service Unavailable'),
          ),
        );

        await expectLater(
          () => client.searchRecordings(title: 'Test'),
          throwsA(
            isA<MetadataLookupException>().having(
              (MetadataLookupException e) => e.message,
              'message',
              contains('temporarily busy'),
            ),
          ),
        );
      },
    );

    test('searchRecordings retries once on 503 and returns matches on 200',
        () async {
      int attempts = 0;
      final MusicBrainzLookupClient client = MusicBrainzLookupClient(
        retryDelay: Duration.zero,
        httpClientFactory: () => _FakeHttpClient(
          recordedRequests: <_RecordedRequest>[],
          handler: (_) {
            attempts++;
            if (attempts == 1) {
              return _StubResponse.text(503, 'Service Unavailable');
            }
            return _StubResponse.json(200, <String, Object?>{
              'recordings': <Object?>[
                <String, Object?>{
                  'id': 'rec-retry',
                  'title': 'Midnight City',
                  'artist-credit': <Object?>[
                    <String, Object?>{'name': 'M83'},
                  ],
                  'releases': <Object?>[
                    <String, Object?>{
                      'id': 'rel-1',
                      'title': "Hurry Up, We're Dreaming",
                      'date': '2011-10-18',
                    },
                  ],
                },
              ],
            });
          },
        ),
      );

      final List<MusicBrainzMatch> matches = await client.searchRecordings(
        title: 'Midnight City',
      );

      expect(attempts, 2);
      expect(matches, hasLength(1));
      expect(matches.first.title, 'Midnight City');
    });

    test(
      'searchRecordings falls back to iTunes Search when MusicBrainz stays 503 and fetches artworkUrl',
      () async {
        final List<_RecordedRequest> requests = <_RecordedRequest>[];
        final Uint8List fakeArtwork = Uint8List.fromList(<int>[1, 2, 3, 4]);
        final MusicBrainzLookupClient client = MusicBrainzLookupClient(
          retryDelay: Duration.zero,
          httpClientFactory: () => _FakeHttpClient(
            recordedRequests: requests,
            handler: (Uri uri) {
              if (uri.host == 'musicbrainz.org') {
                return _StubResponse.text(503, 'Service Unavailable');
              }
              if (uri.host == 'itunes.apple.com') {
                return _StubResponse.json(200, <String, Object?>{
                  'results': <Object?>[
                    <String, Object?>{
                      'trackId': 42,
                      'trackName': 'Starlight',
                      'artistName': 'Muse',
                      'collectionName': 'Black Holes and Revelations',
                      'releaseDate': '2006-07-03T07:00:00Z',
                      'artworkUrl100':
                          'https://is1-ssl.mzstatic.com/image/thumb/Music/100x100bb.jpg',
                    },
                  ],
                });
              }
              if (uri.toString() ==
                  'https://is1-ssl.mzstatic.com/image/thumb/Music/600x600bb.jpg') {
                return _StubResponse.bytes(
                  statusCode: 200,
                  bytes: fakeArtwork,
                );
              }
              return _StubResponse.text(404, 'Not Found');
            },
          ),
        );

        final List<MusicBrainzMatch> matches = await client.searchRecordings(
          title: 'Starlight',
          artist: 'Muse',
        );

        expect(matches, hasLength(1));
        expect(matches.first.title, 'Starlight');
        expect(matches.first.artist, 'Muse');
        expect(matches.first.album, 'Black Holes and Revelations');
        expect(matches.first.releaseYear, '2006');
        expect(
          matches.first.artworkUrl,
          'https://is1-ssl.mzstatic.com/image/thumb/Music/600x600bb.jpg',
        );
        expect(matches.first.hasCoverArtCandidate, isTrue);

        final Uint8List? fetched = await client.fetchCoverArt(
          artworkUrl: matches.first.artworkUrl,
        );
        expect(fetched, fakeArtwork);
      },
    );

    test(
      'searchRecordings falls back to title-only iTunes search when MusicBrainz returns empty recordings',
      () async {
        final List<_RecordedRequest> requests = <_RecordedRequest>[];
        final MusicBrainzLookupClient client = MusicBrainzLookupClient(
          retryDelay: Duration.zero,
          httpClientFactory: () => _FakeHttpClient(
            recordedRequests: requests,
            handler: (Uri uri) {
              if (uri.host == 'musicbrainz.org') {
                return _StubResponse.json(200, <String, Object?>{
                  'recordings': <Object?>[],
                });
              }
              if (uri.host == 'itunes.apple.com') {
                final String term = uri.queryParameters['term'] ?? '';
                if (term.contains('Wrong Artist')) {
                  return _StubResponse.json(200, <String, Object?>{
                    'results': <Object?>[],
                  });
                }
                return _StubResponse.json(200, <String, Object?>{
                  'results': <Object?>[
                    <String, Object?>{
                      'trackId': 99,
                      'trackName': '3 Libras',
                      'artistName': 'A Perfect Circle',
                      'collectionName': 'Mer de Noms',
                      'releaseDate': '2000-05-23T07:00:00Z',
                    },
                  ],
                });
              }
              return _StubResponse.text(404, 'Not Found');
            },
          ),
        );

        final List<MusicBrainzMatch> matches = await client.searchRecordings(
          title: '3 Libras',
          artist: 'Wrong Artist',
        );

        expect(matches, hasLength(1));
        expect(matches.first.title, '3 Libras');
        expect(matches.first.artist, 'A Perfect Circle');
        expect(matches.first.album, 'Mer de Noms');
      },
    );

    test(
      'searchRecordings prefers official studio albums over live, tour, and bootleg releases',
      () async {
        final MusicBrainzLookupClient client = MusicBrainzLookupClient(
          httpClientFactory: () => _FakeHttpClient(
            recordedRequests: <_RecordedRequest>[],
            handler: (_) => _StubResponse.json(200, <String, Object?>{
              'recordings': <Object?>[
                <String, Object?>{
                  'id': 'rec-live',
                  'title': '3 Libras (Live)',
                  'video': true,
                  'disambiguation': 'live tour recording',
                  'artist-credit': <Object?>[
                    <String, Object?>{'name': 'A Perfect Circle'},
                  ],
                  'releases': <Object?>[
                    <String, Object?>{
                      'id': 'rel-tour',
                      'title': '2011 Tour Bootleg',
                      'status': 'Bootleg',
                      'date': '2011-06-01',
                      'release-group': <String, Object?>{
                        'id': 'rg-tour',
                        'primary-type': 'Album',
                        'secondary-types': <String>['Live'],
                      },
                    },
                  ],
                },
                <String, Object?>{
                  'id': 'rec-studio',
                  'title': '3 Libras',
                  'artist-credit': <Object?>[
                    <String, Object?>{'name': 'A Perfect Circle'},
                  ],
                  'releases': <Object?>[
                    <String, Object?>{
                      'id': 'rel-live-official',
                      'title': 'Stone and Echo: Live at Red Rocks',
                      'status': 'Official',
                      'date': '2013-11-26',
                      'release-group': <String, Object?>{
                        'id': 'rg-live',
                        'primary-type': 'Album',
                        'secondary-types': <String>['Live'],
                      },
                    },
                    <String, Object?>{
                      'id': 'rel-studio',
                      'title': 'Mer de Noms',
                      'status': 'Official',
                      'date': '2000-05-23',
                      'release-group': <String, Object?>{
                        'id': 'rg-studio',
                        'primary-type': 'Album',
                        'secondary-types': <String>[],
                      },
                    },
                  ],
                },
              ],
            }),
          ),
        );

        final List<MusicBrainzMatch> matches = await client.searchRecordings(
          title: '3 Libras',
        );

        expect(matches, hasLength(2));
        expect(matches.first.recordingId, 'rec-studio');
        expect(matches.first.album, 'Mer de Noms');
        expect(matches.first.releaseId, 'rel-studio');
      },
    );

    test('searchRecordings throws MetadataLookupException on malformed JSON',
        () async {
      final MusicBrainzLookupClient client = MusicBrainzLookupClient(
        httpClientFactory: () => _FakeHttpClient(
          recordedRequests: <_RecordedRequest>[],
          handler: (_) => _StubResponse.text(200, '{not valid json'),
        ),
      );

      await expectLater(
        () => client.searchRecordings(title: 'Test'),
        throwsA(
          isA<MetadataLookupException>().having(
            (MetadataLookupException e) => e.message,
            'message',
            contains('unexpected response'),
          ),
        ),
      );
    });

    test(
      'searchRecordings throws MetadataLookupException on network and timeout errors',
      () async {
        final MusicBrainzLookupClient socketErrorClient =
            MusicBrainzLookupClient(
          httpClientFactory: () => _FakeHttpClient(
            recordedRequests: <_RecordedRequest>[],
            handler: (_) => const _StubResponse.error(
              SocketException('No route to host'),
            ),
          ),
        );

        await expectLater(
          () => socketErrorClient.searchRecordings(title: 'Test'),
          throwsA(
            isA<MetadataLookupException>().having(
              (MetadataLookupException e) => e.message,
              'message',
              contains('internet connection'),
            ),
          ),
        );

        final MusicBrainzLookupClient timeoutClient = MusicBrainzLookupClient(
          timeout: const Duration(milliseconds: 50),
          httpClientFactory: () => _FakeHttpClient(
            recordedRequests: <_RecordedRequest>[],
            handler: (_) => _StubResponse.error(TimeoutException('Timed out')),
          ),
        );

        await expectLater(
          () => timeoutClient.searchRecordings(title: 'Test'),
          throwsA(
            isA<MetadataLookupException>().having(
              (MetadataLookupException e) => e.message,
              'message',
              contains('timed out'),
            ),
          ),
        );
      },
    );

    test(
      'fetchCoverArt returns release artwork and falls back to release-group on 404',
      () async {
        final List<_RecordedRequest> requests = <_RecordedRequest>[];
        final Uint8List expectedBytes = Uint8List.fromList(<int>[1, 2, 3, 4]);

        final MusicBrainzLookupClient client = MusicBrainzLookupClient(
          httpClientFactory: () => _FakeHttpClient(
            recordedRequests: requests,
            handler: (Uri uri) {
              if (uri.path == '/release/rel-404/front-500') {
                return _StubResponse.text(404, 'Not found');
              }
              if (uri.path == '/release-group/rg-ok/front-500') {
                return _StubResponse.bytes(statusCode: 200, bytes: expectedBytes);
              }
              return _StubResponse.text(404, 'Not found');
            },
          ),
        );

        final Uint8List? art = await client.fetchCoverArt(
          releaseId: 'rel-404',
          releaseGroupId: 'rg-ok',
        );

        expect(art, expectedBytes);
        expect(requests, hasLength(2));
        expect(requests[0].uri.path, '/release/rel-404/front-500');
        expect(requests[1].uri.path, '/release-group/rg-ok/front-500');
      },
    );

    test('fetchCoverArt returns null gracefully on 404s or network error',
        () async {
      final MusicBrainzLookupClient notFoundClient = MusicBrainzLookupClient(
        httpClientFactory: () => _FakeHttpClient(
          recordedRequests: <_RecordedRequest>[],
          handler: (_) => _StubResponse.text(404, 'Not found'),
        ),
      );

      expect(
        await notFoundClient.fetchCoverArt(
          releaseId: 'rel-1',
          releaseGroupId: 'rg-1',
        ),
        isNull,
      );

      final MusicBrainzLookupClient errorClient = MusicBrainzLookupClient(
        httpClientFactory: () => _FakeHttpClient(
          recordedRequests: <_RecordedRequest>[],
          handler: (_) => const _StubResponse.error(SocketException('Offline')),
        ),
      );

      expect(
        await errorClient.fetchCoverArt(
          releaseId: 'rel-1',
          releaseGroupId: 'rg-1',
        ),
        isNull,
      );
    });
  });
}
