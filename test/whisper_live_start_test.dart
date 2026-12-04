import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:whisper_ggml/whisper_ggml.dart';

void main() {
  test('startWhisperLiveSession fails promptly when the worker cannot start',
      () async {
    // `flutter test` runs without the plugin's native library, so the worker
    // isolate cannot look up stream_start and dies during startup.
    await expectLater(
      startWhisperLiveSession(modelPath: '/nonexistent/ggml-tiny.bin')
          .timeout(const Duration(seconds: 10)),
      throwsA(isNot(isA<TimeoutException>())),
    );
  });
}
