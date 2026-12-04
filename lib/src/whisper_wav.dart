import 'dart:math';
import 'dart:typed_data';

import 'package:universal_io/io.dart';

/// Whether whisper.cpp's own WAV reader takes [file] as it is: a 16 kHz,
/// 16-bit PCM WAV, mono or stereo, whose data chunk fits in the file.
///
/// Anything else goes through FFmpeg first, including a WAV whose header
/// the recorder never finished (a data size of 0 or past the end of the
/// file), which FFmpeg reads but whisper.cpp would take as empty.
Future<bool> isWhisperWav(File file) async {
  RandomAccessFile? wav;
  try {
    wav = await file.open();
    final int length = await wav.length();
    final Uint8List riff = await wav.read(12);
    if (riff.length < 12 || _id(riff, 0) != 'RIFF' || _id(riff, 8) != 'WAVE') {
      return false;
    }
    bool pcm16k = false;
    int offset = 12;
    // Chunks such as LIST or JUNK may come before fmt and data.
    for (int chunk = 0; chunk < 64 && offset + 8 <= length; chunk++) {
      await wav.setPosition(offset);
      final Uint8List header = await wav.read(8);
      if (header.length < 8) return false;
      final int size =
          ByteData.sublistView(header).getUint32(4, Endian.little);
      final int body = offset + 8;
      switch (_id(header, 0)) {
        case 'fmt ':
          final Uint8List bytes = await wav.read(min(size, 40));
          if (bytes.length < 16) return false;
          final ByteData fmt = ByteData.sublistView(bytes);
          int format = fmt.getUint16(0, Endian.little);
          // WAVE_FORMAT_EXTENSIBLE: the real format leads the sub-format GUID.
          if (format == 0xFFFE && bytes.length >= 26) {
            format = fmt.getUint16(24, Endian.little);
          }
          final int channels = fmt.getUint16(2, Endian.little);
          pcm16k = format == 1 &&
              (channels == 1 || channels == 2) &&
              fmt.getUint32(4, Endian.little) == 16000 &&
              fmt.getUint16(14, Endian.little) == 16;
          if (!pcm16k) return false;
        case 'data':
          return pcm16k && size > 0 && body + size <= length;
      }
      offset = body + size + (size.isOdd ? 1 : 0);
    }
    return false;
  } on FileSystemException {
    return false;
  } finally {
    await wav?.close();
  }
}

String _id(Uint8List bytes, int offset) =>
    String.fromCharCodes(bytes, offset, offset + 4);
