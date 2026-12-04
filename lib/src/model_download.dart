import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart' as crypto;
import 'package:universal_io/io.dart';

/// Downloads [uri] to [target], replacing [target] only once the response
/// has arrived complete with HTTP 200, [size] bytes and the SHA-256
/// [sha256] (lowercase hex).
///
/// The body streams to `<target>.download` and is renamed over [target]
/// after the checks, so a failed or interrupted download never leaves a
/// file that looks finished, and calling again starts over. Throws an
/// [HttpException] when the server answers with another status or the file
/// fails a check.
Future<void> downloadVerified(
  Uri uri,
  File target, {
  required int size,
  required String sha256,
}) async {
  final File partial = File('${target.path}.download');
  final HttpClient client = HttpClient();
  try {
    final HttpClientResponse response =
        await (await client.getUrl(uri)).close();
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>();
      throw HttpException(
        'Model download failed: HTTP ${response.statusCode} '
        '${response.reasonPhrase}',
        uri: uri,
      );
    }
    // A captive portal or proxy page arrives as a short 200 response.
    if (response.contentLength >= 0 && response.contentLength != size) {
      await response.drain<void>();
      throw HttpException(
        'Model download failed: the server sent ${response.contentLength} '
        'bytes, expected $size',
        uri: uri,
      );
    }

    await target.parent.create(recursive: true);
    final _DigestSink digest = _DigestSink();
    final ByteConversionSink hasher =
        crypto.sha256.startChunkedConversion(digest);
    int received = 0;
    final IOSink sink = partial.openWrite();
    try {
      await sink.addStream(
        response.map((List<int> chunk) {
          hasher.add(chunk);
          received += chunk.length;
          return chunk;
        }),
      );
      await sink.close();
    } catch (_) {
      // Release the file handle before the cleanup below deletes the file:
      // Windows refuses to delete an open file.
      await sink.close().then<void>((_) {}, onError: (Object _) {});
      rethrow;
    }
    hasher.close();

    final String actual = digest.value.toString();
    if (received != size || actual != sha256) {
      throw HttpException(
        'Model download failed: got $received bytes with SHA-256 $actual, '
        'expected $size bytes with SHA-256 $sha256',
        uri: uri,
      );
    }
    await partial.rename(target.path);
  } catch (_) {
    if (partial.existsSync()) await partial.delete();
    rethrow;
  } finally {
    client.close(force: true);
  }
}

/// Runs [downloadVerified] unless [target] already holds [size] bytes.
/// Concurrent calls for the same [target] share one download.
Future<void> downloadIfMissing(
  Uri uri,
  File target, {
  required int size,
  required String sha256,
}) {
  if (target.existsSync() && target.lengthSync() == size) {
    return Future<void>.value();
  }
  return _inFlight[target.path] ??=
      downloadVerified(uri, target, size: size, sha256: sha256)
          .whenComplete(() {
    // A block body: whenComplete waits for a future its callback returns,
    // and remove() returns this very future, which then never completes.
    _inFlight.remove(target.path);
  });
}

final Map<String, Future<void>> _inFlight = <String, Future<void>>{};

class _DigestSink implements Sink<crypto.Digest> {
  crypto.Digest? value;

  @override
  void add(crypto.Digest data) => value = data;

  @override
  void close() {}
}
