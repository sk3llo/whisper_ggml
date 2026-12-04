@TestOn('mac-os || windows')
library;

// Live sessions against the real native library; tool/native_test.sh runs
// these on macOS. They need:
//   WHISPER_GGML_LIB    the built whisper_ggml framework binary (macOS only;
//                       on Windows, put the folder holding the built
//                       whisper_ggml.dll first on PATH instead)
//   WHISPER_GGML_MODEL  a ggml model file, such as ggml-tiny.bin
//   WHISPER_GGML_WAV    a 16 kHz mono PCM16 WAV of speech that says
//                       "country" twice, such as example/assets/jfk.wav
import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:whisper_ggml/whisper_ggml.dart';

void main() {
  final Map<String, String> env = Platform.environment;
  final String? model = env['WHISPER_GGML_MODEL'];
  final String? wav = env['WHISPER_GGML_WAV'];
  final String? skip = model == null || wav == null
      ? 'needs WHISPER_GGML_MODEL and WHISPER_GGML_WAV, see tool/native_test.sh'
      : null;

  setUpAll(() {
    final String? lib = env['WHISPER_GGML_LIB'];
    // Apple builds look the plugin's symbols up in the process.
    if (Platform.isMacOS && lib != null) DynamicLibrary.open(lib);
  });

  test(
    'a long pause neither stalls the next utterance nor reaches the '
    'transcript',
    () async {
      final Uint8List speech = _pcmOf(File(wav!).readAsBytesSync());
      final WhisperLiveSession session =
          await startWhisperLiveSession(modelPath: model!);
      _feed(session, speech);
      _feed(session, _roomTone(const Duration(minutes: 10)));
      _feed(session, speech);

      final String text =
          await session.stop().timeout(const Duration(minutes: 2));
      printOnFailure('final text: $text');
      expect(text, isNot(contains('[BLANK_AUDIO]')));
      expect('country'.allMatches(text.toLowerCase()), hasLength(4));
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'lag counts fed audio until the session has processed it',
    () async {
      final Uint8List speech = _pcmOf(File(wav!).readAsBytesSync());
      final WhisperLiveSession session =
          await startWhisperLiveSession(modelPath: model!);
      _feed(session, speech);
      expect(session.lag, greaterThan(const Duration(seconds: 10)));

      await session.stop().timeout(const Duration(minutes: 2));
      expect(session.lag, Duration.zero);
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}

/// Feeds [pcm] in 100 ms chunks, the way a recorder delivers it.
void _feed(WhisperLiveSession session, Uint8List pcm) {
  for (int i = 0; i < pcm.length; i += 3200) {
    session.feed(Uint8List.sublistView(pcm, i, min(i + 3200, pcm.length)));
  }
}

/// Quiet noise, well below the speech gate.
Uint8List _roomTone(Duration length) {
  final Random random = Random(1);
  final int samples = length.inMilliseconds * 16;
  final ByteData pcm = ByteData(samples * 2);
  for (int i = 0; i < samples; i++) {
    pcm.setInt16(i * 2, random.nextInt(59) - 29, Endian.little);
  }
  return pcm.buffer.asUint8List();
}

/// The samples of a PCM16 WAV file's data chunk.
Uint8List _pcmOf(Uint8List wav) {
  final ByteData bytes = ByteData.sublistView(wav);
  int offset = 12;
  while (offset + 8 <= wav.length) {
    final String id = String.fromCharCodes(wav.sublist(offset, offset + 4));
    final int size = bytes.getUint32(offset + 4, Endian.little);
    if (id == 'data') {
      return Uint8List.sublistView(wav, offset + 8, offset + 8 + size);
    }
    offset += 8 + size + (size.isOdd ? 1 : 0);
  }
  throw StateError('no data chunk');
}
