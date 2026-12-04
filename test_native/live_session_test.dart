@TestOn('mac-os || windows')
library;

// Live sessions against the real native library; see support.dart.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:whisper_ggml/whisper_ggml.dart';

import 'support.dart';

void main() {
  setUpAll(loadNativeLibrary);

  test(
    'a session whose model is missing fails promptly',
    () async {
      Object? error;
      try {
        await startWhisperLiveSession(modelPath: '/nonexistent/ggml-tiny.bin')
            .timeout(const Duration(seconds: 20));
      } on Object catch (e) {
        error = e;
      }
      expect(error, isNot(isA<TimeoutException>()));
      expect('$error', contains('failed to load model'));
    },
    skip: skipReason,
  );

  test(
    'one session runs at a time, and the next starts after stop',
    () async {
      final WhisperLiveSession first =
          await startWhisperLiveSession(modelPath: modelPath)
              .timeout(const Duration(minutes: 1));
      await expectLater(
        startWhisperLiveSession(modelPath: modelPath)
            .timeout(const Duration(minutes: 1)),
        throwsA(predicate((Object e) => '$e'.contains('already running'))),
      );

      feedChunks(first, speechPcm());
      final String text =
          await first.stop().timeout(const Duration(minutes: 2));
      expect(countOf('country', text), 2);

      final WhisperLiveSession next =
          await startWhisperLiveSession(modelPath: modelPath)
              .timeout(const Duration(minutes: 1));
      await next.stop().timeout(const Duration(minutes: 1));
    },
    skip: skipReason,
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'a long pause neither stalls the next utterance nor reaches the '
    'transcript',
    () async {
      final WhisperLiveSession session =
          await startWhisperLiveSession(modelPath: modelPath);
      feedChunks(session, speechPcm());
      feedChunks(session, roomTone(const Duration(minutes: 10)));
      feedChunks(session, speechPcm());

      final String text =
          await session.stop().timeout(const Duration(minutes: 2));
      printOnFailure('final text: $text');
      expect(text, isNot(contains('[BLANK_AUDIO]')));
      expect(countOf('country', text), 4);
    },
    skip: skipReason,
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'lag counts fed audio until the session has processed it',
    () async {
      final WhisperLiveSession session =
          await startWhisperLiveSession(modelPath: modelPath);
      feedChunks(session, speechPcm());
      expect(session.lag, greaterThan(const Duration(seconds: 10)));

      await session.stop().timeout(const Duration(minutes: 2));
      expect(session.lag, Duration.zero);
    },
    skip: skipReason,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
