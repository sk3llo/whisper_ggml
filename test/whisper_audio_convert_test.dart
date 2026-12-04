import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:whisper_ggml/whisper_ggml.dart';

void main() {
  group('WhisperAudioConvert.ffmpegArguments', () {
    const String dir = '/data/user/0/com.example/cache';
    const String output = '$dir/whisper_ggml_x/audio.wav';

    // Names that the old single command string split into several FFmpeg
    // arguments: spaces separated them, quotes swallowed what followed.
    for (final String name in <String>[
      'clip.m4a',
      'New Recording 2.m4a',
      "Mom's call.m4a",
      'say "hi" twice.m4a',
      '  leading and trailing spaces  .m4a',
    ]) {
      test('keeps "$name" as one argument', () {
        final String input = '$dir/$name';
        final WhisperAudioConvert converter = WhisperAudioConvert(
          audioInput: File(input),
          audioOutput: File(output),
        );

        expect(converter.ffmpegArguments, <String>[
          '-y',
          '-i',
          input,
          '-ar',
          '16000',
          '-ac',
          '1',
          '-c:a',
          'pcm_s16le',
          output,
        ]);
      });
    }
  });
}
