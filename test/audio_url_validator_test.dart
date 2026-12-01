import 'package:flutter_test/flutter_test.dart';
import 'package:melodica/features/downloads/audio_url_validator.dart';

/// Inspects response headers for [path] served from a fixed CDN host.
AudioResponseInspection _inspect({
  String path = '/audio/track.mp3',
  int statusCode = 200,
  String? contentType,
  String? contentDisposition,
}) {
  return AudioUrlValidator.inspectResponseHeaders(
    effectiveUri: Uri.parse('https://cdn.example.org$path'),
    statusCode: statusCode,
    contentType: contentType,
    contentDisposition: contentDisposition,
  );
}

const String _formats = '(.mp3, .m4a, .flac, .ogg, .wav, .opus)';

void main() {
  group('supportedAudioExtensions', () {
    test('lists the six direct audio formats from product.md', () {
      expect(supportedAudioExtensions, <String>[
        '.mp3',
        '.m4a',
        '.flac',
        '.ogg',
        '.wav',
        '.opus',
      ]);
    });
  });

  group('validateUrl input hygiene', () {
    test('rejects empty and whitespace-only input', () {
      expect(
        AudioUrlValidator.validateUrl(''),
        'Paste a direct audio URL to start downloading.',
      );
      expect(
        AudioUrlValidator.validateUrl('   \n\t '),
        'Paste a direct audio URL to start downloading.',
      );
    });

    test('rejects missing schemes, unsupported schemes, and host-less URLs', () {
      const String schemeError = 'Enter a valid http:// or https:// audio URL.';

      expect(AudioUrlValidator.validateUrl('not a url'), schemeError);
      expect(
        AudioUrlValidator.validateUrl('cdn.example.org/song.mp3'),
        schemeError,
      );
      expect(
        AudioUrlValidator.validateUrl('ftp://cdn.example.org/song.mp3'),
        schemeError,
      );
      expect(
        AudioUrlValidator.validateUrl('file:///storage/song.mp3'),
        schemeError,
      );
      expect(AudioUrlValidator.validateUrl('https:///song.mp3'), schemeError);
    });

    test('trims surrounding whitespace before validating', () {
      expect(
        AudioUrlValidator.validateUrl(
          '   https://cdn.example.org/audio/song.flac   ',
        ),
        isNull,
      );
    });
  });

  group('validateUrl audio extensions', () {
    test('accepts http and https URLs for every supported extension', () {
      for (final String extension in supportedAudioExtensions) {
        expect(
          AudioUrlValidator.validateUrl(
            'https://cdn.example.org/audio/song$extension',
          ),
          isNull,
          reason: extension,
        );
        expect(
          AudioUrlValidator.validateUrl('http://cdn.example.org/song$extension'),
          isNull,
          reason: extension,
        );
      }
    });

    test('matches extensions case-insensitively and ignores query and fragment', () {
      expect(
        AudioUrlValidator.validateUrl(
          'HTTPS://CDN.EXAMPLE.ORG/audio/SONG.MP3?token=abc#t=12',
        ),
        isNull,
      );
      expect(
        AudioUrlValidator.validateUrl(
          'https://cdn.example.org/audio/song.OPUS?ref=page.html',
        ),
        isNull,
      );
    });

    test('rejects known non-audio extensions in the URL path', () {
      for (final String extension in <String>[
        '.html',
        '.m3u8',
        '.mp4',
        '.zip',
        '.png',
      ]) {
        expect(
          AudioUrlValidator.validateUrl(
            'https://www.example.org/media/watch$extension?id=123',
          ),
          'Only direct audio file URLs $_formats are supported.',
          reason: extension,
        );
      }
    });

    test('requireAudioExtension gates extensionless URLs only', () {
      const String extensionless = 'https://cdn.example.org/stream/1234';

      expect(
        AudioUrlValidator.validateUrl(extensionless),
        isNull,
        reason: 'Content-Type is inspected over HTTP for extensionless URLs.',
      );
      expect(
        AudioUrlValidator.validateUrl(
          extensionless,
          requireAudioExtension: true,
        ),
        'URL must point to a direct audio file $_formats.',
      );
      expect(
        AudioUrlValidator.validateUrl(
          'https://cdn.example.org/audio/song.mp3',
          requireAudioExtension: true,
        ),
        isNull,
      );
      expect(
        AudioUrlValidator.validateUrl('https://cdn.example.org/watch.html'),
        isNotNull,
        reason: 'Known non-audio extensions stay rejected either way.',
      );
    });

    test('allows dynamic server endpoints such as .php, .asp, .aspx, and .jsp', () {
      for (final String url in <String>[
        'https://music.habibhadi.com/index.php?file=a.mp3&token=123456',
        'https://cdn.example.org/download.asp?id=42',
        'https://cdn.example.org/stream.aspx?track=sample.flac',
        'https://cdn.example.org/audio.jsp?name=mix.ogg',
      ]) {
        expect(
          AudioUrlValidator.validateUrl(url),
          isNull,
          reason: url,
        );
      }
    });
  });

  group('inspectResponseHeaders status handling', () {
    test('accepts audio responses within the 2xx range', () {
      final AudioResponseInspection inspection = _inspect(
        contentType: 'audio/mpeg',
      );

      expect(inspection.isAccepted, isTrue);
      expect(inspection.errorMessage, isNull);
      expect(inspection.extension, '.mp3');
      expect(inspection.mimeType, 'audio/mpeg');
      expect(inspection.suggestedFileName, 'track.mp3');
    });

    test('returns login-protected copy for 401 and 403 responses', () {
      for (final int status in <int>[401, 403]) {
        final AudioResponseInspection inspection = _inspect(
          statusCode: status,
          contentType: 'text/html',
        );

        expect(inspection.isAccepted, isFalse, reason: '$status');
        expect(
          inspection.errorMessage,
          'Access denied (HTTP $status). Login-protected pages are not '
          'supported; use a direct audio file URL.',
          reason: '$status',
        );
        expect(inspection.mimeType, isNull);
        expect(inspection.extension, isNull);
        expect(inspection.suggestedFileName, isNull);
      }
    });

    test('reports missing files and generic server failures', () {
      expect(
        _inspect(statusCode: 404).errorMessage,
        'Audio file not found (HTTP 404). Check the URL and try again.',
      );
      expect(
        _inspect(statusCode: 500).errorMessage,
        'Server returned HTTP 500. Check the URL and try again.',
      );
      expect(_inspect(statusCode: 503).errorMessage, contains('HTTP 503'));

      for (final int status in <int>[301, 302, 304]) {
        expect(
          _inspect(statusCode: status).errorMessage,
          'Server returned HTTP $status. Check the URL and try again.',
          reason: '$status',
        );
      }
    });
  });

  group('inspectResponseHeaders accepted audio responses', () {
    test('accepts audio MIME types with a sanitized URL filename', () {
      final AudioResponseInspection inspection = _inspect(
        path: '/audio/bad%3Aname.mp3',
        contentType: 'audio/mpeg; charset=binary',
      );

      expect(inspection.isAccepted, isTrue);
      expect(inspection.mimeType, 'audio/mpeg');
      expect(inspection.extension, '.mp3');
      expect(inspection.suggestedFileName, 'bad_name.mp3');
    });

    test('maps supported audio MIME types to extensions without URL hints', () {
      const Map<String, String> expectations = <String, String>{
        'audio/mpeg': '.mp3',
        'audio/mp4': '.m4a',
        'audio/flac': '.flac',
        'audio/ogg': '.ogg',
        'application/ogg': '.ogg',
        'audio/wav': '.wav',
        'audio/opus': '.opus',
      };

      expectations.forEach((String mime, String extension) {
        final AudioResponseInspection inspection = _inspect(
          path: '/',
          contentType: mime,
        );

        expect(inspection.isAccepted, isTrue, reason: mime);
        expect(inspection.extension, extension, reason: mime);
        expect(
          inspection.suggestedFileName,
          'downloaded_track$extension',
          reason: mime,
        );
      });
    });

    test('keeps accepting allow-listed MIME types for extensionless URLs', () {
      const Map<String, String> allowListed = <String, String>{
        'audio/mpeg': '.mp3',
        'audio/mp4': '.m4a',
        'audio/flac': '.flac',
        'audio/ogg': '.ogg',
        'audio/wav': '.wav',
        'audio/opus': '.opus',
      };

      allowListed.forEach((String mime, String extension) {
        final AudioResponseInspection inspection = _inspect(
          path: '/stream/1234',
          contentType: mime,
        );

        expect(inspection.isAccepted, isTrue, reason: mime);
        expect(inspection.extension, extension, reason: mime);
        expect(inspection.suggestedFileName, '1234$extension', reason: mime);
      });
    });

    test('prefers the URL extension over the MIME fallback', () {
      final AudioResponseInspection inspection = _inspect(
        path: '/audio/harbor.ogg',
        contentType: 'audio/mpeg',
      );

      expect(inspection.extension, '.ogg');
      expect(inspection.suggestedFileName, 'harbor.ogg');
    });

    test('accepts missing and generic binary content types with an audio URL', () {
      final AudioResponseInspection missing = _inspect(
        path: '/audio/night_drive.m4a',
      );

      expect(missing.isAccepted, isTrue);
      expect(missing.mimeType, isNull);
      expect(missing.extension, '.m4a');
      expect(missing.suggestedFileName, 'night_drive.m4a');

      final AudioResponseInspection generic = _inspect(
        path: '/audio/night_drive.m4a',
        contentType: 'application/octet-stream',
      );

      expect(generic.isAccepted, isTrue);
      expect(generic.mimeType, 'application/octet-stream');
      expect(generic.extension, '.m4a');
      expect(generic.suggestedFileName, 'night_drive.m4a');
    });

    test('honors Content-Disposition filenames over the URL path', () {
      final AudioResponseInspection inspection = _inspect(
        path: '/download/9f2c',
        contentType: 'audio/mp4',
        contentDisposition: 'attachment; filename="Northern Lights Mix.m4a"',
      );

      expect(inspection.isAccepted, isTrue);
      expect(inspection.suggestedFileName, 'Northern Lights Mix.m4a');
      expect(inspection.extension, '.m4a');
    });

    test('appends the audio extension to extensionless disposition names', () {
      final AudioResponseInspection inspection = _inspect(
        path: '/audio/harbor.mp3',
        contentType: 'audio/mpeg',
        contentDisposition: 'attachment; filename="harbor_bells"',
      );

      expect(inspection.suggestedFileName, 'harbor_bells.mp3');
      expect(inspection.extension, '.mp3');
    });

    test(
      'resolves audio filenames from query parameters on dynamic endpoints',
      () {
        final Uri dynamicUri = Uri.parse(
          'https://music.habibhadi.com/index.php?file=a.mp3&token=123456',
        );

        final AudioResponseInspection audioMime =
            AudioUrlValidator.inspectResponseHeaders(
              effectiveUri: dynamicUri,
              statusCode: 200,
              contentType: 'audio/mpeg',
            );
        expect(audioMime.isAccepted, isTrue);
        expect(audioMime.extension, '.mp3');
        expect(audioMime.suggestedFileName, 'a.mp3');

        final AudioResponseInspection genericMime =
            AudioUrlValidator.inspectResponseHeaders(
              effectiveUri: dynamicUri,
              statusCode: 200,
              contentType: 'application/octet-stream',
            );
        expect(genericMime.isAccepted, isTrue);
        expect(genericMime.extension, '.mp3');
        expect(genericMime.suggestedFileName, 'a.mp3');

        final AudioResponseInspection htmlPage =
            AudioUrlValidator.inspectResponseHeaders(
              effectiveUri: dynamicUri,
              statusCode: 200,
              contentType: 'text/html; charset=utf-8',
            );
        expect(htmlPage.isAccepted, isFalse);
      },
    );
  });

  group('inspectResponseHeaders rejected non-audio responses', () {
    test('rejects HTML pages even when the URL ends with an audio extension', () {
      for (final String path in <String>['/audio/track.mp3', '/watch']) {
        final AudioResponseInspection inspection = _inspect(
          path: path,
          contentType: 'text/html; charset=utf-8',
        );

        expect(inspection.isAccepted, isFalse, reason: path);
        expect(
          inspection.errorMessage,
          startsWith('URL returned text/html instead of a direct audio file.'),
          reason: path,
        );
        expect(inspection.mimeType, 'text/html');
        expect(inspection.suggestedFileName, isNull);
        expect(inspection.extension, isNull);
      }
    });

    test('rejects JSON, image, video, and document responses', () {
      for (final String mime in <String>[
        'application/json',
        'image/png',
        'video/mp4',
        'application/pdf',
      ]) {
        final AudioResponseInspection inspection = _inspect(contentType: mime);

        expect(inspection.isAccepted, isFalse, reason: mime);
        expect(
          inspection.errorMessage,
          startsWith('URL returned $mime instead of a direct audio file.'),
          reason: mime,
        );
        expect(inspection.mimeType, mime, reason: mime);
      }
    });

    test('rejects generic binary payloads without an audio extension', () {
      final AudioResponseInspection inspection = _inspect(
        path: '/download/9f2c',
        contentType: 'application/octet-stream',
      );

      expect(inspection.isAccepted, isFalse);
      expect(
        inspection.errorMessage,
        startsWith('Unsupported content type (application/octet-stream).'),
      );
      expect(inspection.mimeType, 'application/octet-stream');
    });

    test('rejects playlist content types that are not direct audio files', () {
      const Map<String, String> playlistCopy = <String, String>{
        'audio/mpegurl':
            'URL returned audio/mpegurl instead of a direct audio file.',
        'audio/x-mpegurl':
            'URL returned audio/x-mpegurl instead of a direct audio file.',
        'audio/x-scpls':
            'URL returned audio/x-scpls instead of a direct audio file.',
      };

      playlistCopy.forEach((String mime, String copy) {
        final AudioResponseInspection inspection = _inspect(
          path: '/stream/playlist',
          contentType: mime,
        );

        expect(inspection.isAccepted, isFalse, reason: mime);
        expect(inspection.errorMessage, startsWith(copy), reason: mime);
        expect(inspection.mimeType, mime, reason: mime);
        expect(inspection.extension, isNull, reason: mime);
        expect(inspection.suggestedFileName, isNull, reason: mime);
      });
    });

    test('rejects unknown audio content types without a supported hint', () {
      for (final String mime in <String>[
        'audio/midi',
        'audio/aiff',
        'audio/webm',
      ]) {
        final AudioResponseInspection inspection = _inspect(
          path: '/stream/1234',
          contentType: mime,
        );

        expect(inspection.isAccepted, isFalse, reason: mime);
        expect(
          inspection.errorMessage,
          startsWith('Unsupported content type ($mime).'),
          reason: mime,
        );
        expect(inspection.extension, isNull, reason: mime);
        expect(inspection.suggestedFileName, isNull, reason: mime);
      }
    });

    test('accepts an unknown audio content type only with a supported hint', () {
      final AudioResponseInspection uriHint = _inspect(
        path: '/audio/bounce.wav',
        contentType: 'audio/aiff',
      );

      expect(uriHint.isAccepted, isTrue);
      expect(uriHint.extension, '.wav');
      expect(uriHint.suggestedFileName, 'bounce.wav');

      final AudioResponseInspection dispositionHint = _inspect(
        path: '/stream/1234',
        contentType: 'audio/aiff',
        contentDisposition: 'attachment; filename="bounce.flac"',
      );

      expect(dispositionHint.isAccepted, isTrue);
      expect(dispositionHint.extension, '.flac');
      expect(dispositionHint.suggestedFileName, 'bounce.flac');
    });

    test('rejects responses without Content-Type or audio extension', () {
      final AudioResponseInspection inspection = _inspect(path: '/watch/9f2c');

      expect(inspection.isAccepted, isFalse);
      expect(
        inspection.errorMessage,
        startsWith('Unsupported content type (unknown).'),
      );
      expect(inspection.mimeType, isNull);
      expect(inspection.suggestedFileName, isNull);
    });
  });

  group('parseContentDispositionFileName', () {
    test('decodes RFC 5987 filename* values', () {
      expect(
        AudioUrlValidator.parseContentDispositionFileName(
          "attachment; filename*=UTF-8''Harbor%20Bells%20%28Live%29.ogg",
        ),
        'Harbor Bells (Live).ogg',
      );
    });

    test('parses quoted and unquoted filename parameters', () {
      expect(
        AudioUrlValidator.parseContentDispositionFileName(
          'attachment; filename="Harbor Bells.flac"',
        ),
        'Harbor Bells.flac',
      );
      expect(
        AudioUrlValidator.parseContentDispositionFileName(
          'attachment; filename=harbor_bells.wav',
        ),
        'harbor_bells.wav',
      );
    });

    test('strips directories and path traversal segments', () {
      expect(
        AudioUrlValidator.parseContentDispositionFileName(
          'attachment; filename="../../etc/passwd.mp3"',
        ),
        'passwd.mp3',
      );
      expect(
        AudioUrlValidator.parseContentDispositionFileName(
          r'attachment; filename="C:\Users\me\song.wav"',
        ),
        'song.wav',
      );
      expect(
        AudioUrlValidator.parseContentDispositionFileName(
          'attachment; filename="/music/01 - intro.mp3"',
        ),
        '01 - intro.mp3',
      );
    });

    test('returns null for absent or unusable values', () {
      expect(AudioUrlValidator.parseContentDispositionFileName(null), isNull);
      expect(AudioUrlValidator.parseContentDispositionFileName(''), isNull);
      expect(AudioUrlValidator.parseContentDispositionFileName('   '), isNull);
      expect(
        AudioUrlValidator.parseContentDispositionFileName('attachment'),
        isNull,
      );
      expect(
        AudioUrlValidator.parseContentDispositionFileName('inline'),
        isNull,
      );
      expect(
        AudioUrlValidator.parseContentDispositionFileName(
          'attachment; filename=',
        ),
        isNull,
      );
    });

    test('uses filename* during header inspection', () {
      final AudioResponseInspection inspection = _inspect(
        path: '/dl/abc',
        contentType: 'audio/ogg',
        contentDisposition:
            "attachment; filename*=UTF-8''Harbor%20Bells%20%28Live%29.ogg",
      );

      expect(inspection.isAccepted, isTrue);
      expect(inspection.suggestedFileName, 'Harbor Bells (Live).ogg');
      expect(inspection.extension, '.ogg');
    });
  });

  group('normalizeMimeType', () {
    test('trims, lowercases, and drops parameters', () {
      expect(
        AudioUrlValidator.normalizeMimeType(' Audio/MPEG ; charset=utf-8'),
        'audio/mpeg',
      );
      expect(AudioUrlValidator.normalizeMimeType('text/html'), 'text/html');
      expect(AudioUrlValidator.normalizeMimeType('audio/flac'), 'audio/flac');
    });

    test('returns null for missing or blank headers', () {
      expect(AudioUrlValidator.normalizeMimeType(null), isNull);
      expect(AudioUrlValidator.normalizeMimeType(''), isNull);
      expect(AudioUrlValidator.normalizeMimeType('   '), isNull);
    });
  });

  group('supportedExtensionFor', () {
    test('matches supported extensions case-insensitively', () {
      expect(AudioUrlValidator.supportedExtensionFor('song.MP3'), '.mp3');
      expect(AudioUrlValidator.supportedExtensionFor('  song.opus  '), '.opus');
      expect(
        AudioUrlValidator.supportedExtensionFor('archive.tar.flac'),
        '.flac',
      );
    });

    test('returns null for missing or non-audio extensions', () {
      expect(AudioUrlValidator.supportedExtensionFor(null), isNull);
      expect(AudioUrlValidator.supportedExtensionFor(''), isNull);
      expect(AudioUrlValidator.supportedExtensionFor('page.html'), isNull);
      expect(AudioUrlValidator.supportedExtensionFor('song.mp3?token=1'), isNull);
    });
  });

  group('deriveInitialFileName', () {
    test('keeps a sanitized audio filename from the URL path', () {
      expect(
        AudioUrlValidator.deriveInitialFileName(
          Uri.parse('https://cdn.example.org/audio/harbor_lights.mp3'),
        ),
        'harbor_lights.mp3',
      );
      expect(
        AudioUrlValidator.deriveInitialFileName(
          Uri.parse('https://cdn.example.org/audio/bad%3Aname.mp3'),
        ),
        'bad_name.mp3',
      );
      expect(
        AudioUrlValidator.deriveInitialFileName(
          Uri.parse('https://cdn.example.org/audio/take%3Ftwo.flac'),
        ),
        'take_two.flac',
      );
      expect(
        AudioUrlValidator.deriveInitialFileName(
          Uri.parse(
            'https://music.habibhadi.com/index.php?file=a.mp3&token=123456',
          ),
        ),
        'a.mp3',
      );
      expect(
        AudioUrlValidator.deriveInitialFileName(
          Uri.parse(
            'https://music.habibhadi.com/index.php?file=..%2F..%2Fsub%2Fbad%3Aname.mp3',
          ),
        ),
        'bad_name.mp3',
      );
    });

    test('falls back for extensionless and traversal URLs', () {
      for (final String url in <String>[
        'https://cdn.example.org/',
        'https://cdn.example.org/audio/..',
        'https://cdn.example.org/audio/%2E%2E',
      ]) {
        expect(
          AudioUrlValidator.deriveInitialFileName(Uri.parse(url)),
          'downloading_track.mp3',
          reason: url,
        );
      }

      // A trailing dot segment normalizes to its parent directory, so the
      // placeholder reuses that segment instead of becoming ".".
      expect(
        AudioUrlValidator.deriveInitialFileName(
          Uri.parse('https://cdn.example.org/audio/.'),
        ),
        'audio',
      );

      expect(
        AudioUrlValidator.deriveInitialFileName(
          Uri.parse('https://cdn.example.org/'),
          fallbackFileName: 'placeholder.m4a',
        ),
        'placeholder.m4a',
      );
    });

    test('validateUrlBatch parses multiple lines, skips blanks, and deduplicates',
        () {
      final BatchUrlValidationResult result = AudioUrlValidator.validateUrlBatch(
        '\n  https://a.com/a.mp3  \r\n\nhttps://a.com/b.flac\nhttps://a.com/a.mp3\n',
        requireAudioExtension: true,
      );

      expect(result.isValid, isTrue);
      expect(result.errorMessage, isNull);
      expect(result.urls, <String>[
        'https://a.com/a.mp3',
        'https://a.com/b.flac',
      ]);
    });

    test('validateUrlBatch enforces all-or-nothing validation with line numbers',
        () {
      final BatchUrlValidationResult emptyResult =
          AudioUrlValidator.validateUrlBatch('   \n  \r\n  ');
      expect(emptyResult.isValid, isFalse);
      expect(emptyResult.errorMessage, isNotNull);

      final BatchUrlValidationResult singleInvalid =
          AudioUrlValidator.validateUrlBatch('not-a-url');
      expect(singleInvalid.isValid, isFalse);
      expect(singleInvalid.errorMessage, isNot(startsWith('Line ')));

      final BatchUrlValidationResult multiInvalid =
          AudioUrlValidator.validateUrlBatch(
        'https://a.com/a.mp3\n\nftp://a.com/b.mp3\nhttps://a.com/c.mp3',
        requireAudioExtension: true,
      );
      expect(multiInvalid.isValid, isFalse);
      expect(multiInvalid.urls, isEmpty);
      expect(multiInvalid.errorMessage, startsWith('Line 3: '));
    });
  });
}
