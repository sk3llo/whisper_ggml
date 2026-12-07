@TestOn('mac-os || windows')
library;

// Batch requests against the real native library; see support.dart.
import 'package:flutter_test/flutter_test.dart';
import 'package:whisper_ggml/whisper_ggml.dart';

import 'support.dart';

void main() {
  setUpAll(loadNativeLibrary);

  test(
    'a 16 kHz WAV is transcribed as it is',
    () async {
      // No FFmpegKit or path_provider here, so this only passes when the
      // WAV skips conversion.
      final WhisperTranscribeResponse response =
          await const Whisper(model: WhisperModel.tiny)
              .transcribe(
                transcribeRequest: TranscribeRequest(audio: wavPath),
                modelPath: modelPath,
              )
              .timeout(const Duration(minutes: 2));
      expect(countOf('country', response.text), 2);
    },
    skip: skipReason,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'language "auto" or "" detects the language',
    () async {
      for (final String language in <String>['auto', '']) {
        final WhisperTranscribeResponse response =
            await const Whisper(model: WhisperModel.tiny)
                .transcribe(
                  transcribeRequest: TranscribeRequest(
                    audio: wavPath,
                    language: language,
                  ),
                  modelPath: modelPath,
                )
                .timeout(const Duration(minutes: 2));
        expect(countOf('country', response.text), 2, reason: '"$language"');
      }
    },
    skip: skipReason,
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'a request whose model is missing fails',
    () async {
      await expectLater(
        const Whisper(model: WhisperModel.tiny).transcribe(
          transcribeRequest: TranscribeRequest(audio: wavPath),
          modelPath: '/nonexistent/ggml-tiny.bin',
        ),
        throwsA(
          predicate((Object e) => '$e'.contains('failed to load model')),
        ),
      );
    },
    skip: skipReason,
  );
}
