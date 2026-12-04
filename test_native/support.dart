// Shared setup for the tests in this folder, which run against the real
// native library. They need:
//   WHISPER_GGML_LIB    the built whisper_ggml framework binary (macOS only;
//                       on Windows, put the folder holding the built
//                       whisper_ggml.dll first on PATH instead)
//   WHISPER_GGML_MODEL  a ggml model file, such as ggml-tiny.bin
//   WHISPER_GGML_WAV    a 16 kHz mono PCM16 WAV of speech that says
//                       "country" twice, such as example/assets/jfk.wav
// tool/native_test.sh (macOS) and tool/native_test.ps1 (Windows) set them.
import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:whisper_ggml/whisper_ggml.dart';

final Map<String, String> _env = Platform.environment;

/// Why the tests are skipped, or null when they can run.
final String? skipReason =
    _env['WHISPER_GGML_MODEL'] == null || _env['WHISPER_GGML_WAV'] == null
        ? 'needs WHISPER_GGML_MODEL and WHISPER_GGML_WAV, see '
            'test_native/README.md'
        : null;

/// The model file to transcribe with.
String get modelPath => _env['WHISPER_GGML_MODEL']!;

/// The speech recording, a 16 kHz mono PCM16 WAV.
String get wavPath => _env['WHISPER_GGML_WAV']!;

/// Loads the plugin binary into the process: Apple builds look its symbols
/// up there.
void loadNativeLibrary() {
  final String? lib = _env['WHISPER_GGML_LIB'];
  if (Platform.isMacOS && lib != null) DynamicLibrary.open(lib);
}

/// How many times [word] occurs in [text], ignoring case.
int countOf(String word, String text) =>
    word.allMatches(text.toLowerCase()).length;

/// The samples in the data chunk of [wavPath].
Uint8List speechPcm() {
  final Uint8List wav = File(wavPath).readAsBytesSync();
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
  throw StateError('no data chunk in $wavPath');
}

/// Feeds [pcm] in 100 ms chunks, the way a recorder delivers it.
void feedChunks(WhisperLiveSession session, Uint8List pcm) {
  for (int i = 0; i < pcm.length; i += 3200) {
    session.feed(Uint8List.sublistView(pcm, i, min(i + 3200, pcm.length)));
  }
}

/// Quiet noise, well below the speech gate.
Uint8List roomTone(Duration length) {
  final Random random = Random(1);
  final int samples = length.inMilliseconds * 16;
  final ByteData pcm = ByteData(samples * 2);
  for (int i = 0; i < samples; i++) {
    pcm.setInt16(i * 2, random.nextInt(59) - 29, Endian.little);
  }
  return pcm.buffer.asUint8List();
}
