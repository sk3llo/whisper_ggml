import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:whisper_ggml/src/model_download.dart';

void main() {
  final List<int> model = List<int>.generate(300000, (int i) => i * 7 % 256);
  final String modelSha256 = crypto.sha256.convert(model).toString();

  late HttpServer server;
  late Directory dir;
  late File target;
  late int status;
  late List<int> body;
  late int requests;

  setUp(() async {
    status = HttpStatus.ok;
    body = model;
    requests = 0;
    dir = await Directory.systemTemp.createTemp('whisper_ggml_download_');
    target = File('${dir.path}${Platform.pathSeparator}ggml-test.bin');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((HttpRequest request) {
      requests++;
      request.response
        ..statusCode = status
        ..contentLength = body.length
        ..add(body);
      request.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  Future<void> download() => downloadVerified(
        Uri.parse('http://127.0.0.1:${server.port}/ggml-test.bin'),
        target,
        size: model.length,
        sha256: modelSha256,
      );

  Future<void> downloadShared() => downloadIfMissing(
        Uri.parse('http://127.0.0.1:${server.port}/ggml-test.bin'),
        target,
        size: model.length,
        sha256: modelSha256,
      );

  // Turns a future that never completes into a failure.
  const Duration limit = Duration(seconds: 10);

  List<String> files() => dir
      .listSync()
      .map((FileSystemEntity e) => e.path.split(Platform.pathSeparator).last)
      .toList()
    ..sort();

  test('saves a verified download and leaves no temporary file', () async {
    await download();
    expect(target.readAsBytesSync(), model);
    expect(files(), <String>['ggml-test.bin']);
  });

  test('an HTTP error saves nothing, and calling again succeeds', () async {
    status = HttpStatus.serviceUnavailable;
    body = 'Service Unavailable'.codeUnits;
    await expectLater(download(), throwsA(isA<HttpException>()));
    expect(files(), isEmpty);

    status = HttpStatus.ok;
    body = model;
    await download();
    expect(target.readAsBytesSync(), model);
  });

  test('a body that fails the SHA-256 check is not kept', () async {
    body = List<int>.of(model)..[1234] ^= 0xff;
    await expectLater(download(), throwsA(isA<HttpException>()));
    expect(files(), isEmpty);
  });

  test('a short 200 response is not kept', () async {
    body = '<html>Sign in to the Wi-Fi</html>'.codeUnits;
    await expectLater(download(), throwsA(isA<HttpException>()));
    expect(files(), isEmpty);
  });

  test('a failed download leaves an existing file alone', () async {
    target.writeAsStringSync('Service Unavailable');
    status = HttpStatus.serviceUnavailable;
    await expectLater(download(), throwsA(isA<HttpException>()));
    expect(target.readAsStringSync(), 'Service Unavailable');
    expect(files(), <String>['ggml-test.bin']);
  });

  test('a verified download replaces an existing file', () async {
    target.writeAsStringSync('Service Unavailable');
    await download();
    expect(target.readAsBytesSync(), model);
    expect(files(), <String>['ggml-test.bin']);
  });

  test('concurrent calls share one download, and a complete file is kept',
      () async {
    await Future.wait(<Future<void>>[downloadShared(), downloadShared()])
        .timeout(limit);
    expect(requests, 1);
    expect(target.readAsBytesSync(), model);

    await downloadShared().timeout(limit);
    expect(requests, 1);
  });

  test('a failed shared download fails every caller, and the next call '
      'downloads again', () async {
    status = HttpStatus.serviceUnavailable;
    body = 'Service Unavailable'.codeUnits;
    final Future<void> first = downloadShared();
    final Future<void> second = downloadShared();
    await expectLater(first.timeout(limit), throwsA(isA<HttpException>()));
    await expectLater(second.timeout(limit), throwsA(isA<HttpException>()));
    expect(requests, 1);

    status = HttpStatus.ok;
    body = model;
    await downloadShared().timeout(limit);
    expect(requests, 2);
    expect(target.readAsBytesSync(), model);
  });

  test('a file of the wrong size is downloaded again', () async {
    target.writeAsStringSync('Service Unavailable');
    await downloadShared().timeout(limit);
    expect(requests, 1);
    expect(target.readAsBytesSync(), model);
  });
}
