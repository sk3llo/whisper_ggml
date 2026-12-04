import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:whisper_ggml/src/whisper_wav.dart';

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('whisper_wav_');
  });

  tearDown(() => dir.delete(recursive: true));

  Future<bool> check(Uint8List bytes) {
    final File file = File('${dir.path}${Platform.pathSeparator}input.wav')
      ..writeAsBytesSync(bytes);
    return isWhisperWav(file);
  }

  test('the example recording is read as it is', () async {
    expect(await isWhisperWav(File('example/assets/jfk.wav')), isTrue);
  });

  test('16 kHz 16-bit PCM is read as it is, mono or stereo', () async {
    expect(await check(_wav()), isTrue);
    expect(await check(_wav(channels: 2)), isTrue);
  });

  test('WAVE_FORMAT_EXTENSIBLE counts by its sub-format', () async {
    expect(await check(_wav(extensibleFormat: 1)), isTrue);
    expect(await check(_wav(extensibleFormat: 3, bits: 32)), isFalse);
  });

  test('chunks before fmt and data are skipped', () async {
    expect(
      await check(_wav(before: <String, int>{'LIST': 26, 'JUNK': 7})),
      isTrue,
    );
  });

  test('other rates, sample sizes, formats and layouts are converted',
      () async {
    expect(await check(_wav(rate: 44100)), isFalse);
    expect(await check(_wav(rate: 8000)), isFalse);
    expect(await check(_wav(bits: 24)), isFalse);
    expect(await check(_wav(format: 3, bits: 32)), isFalse);
    expect(await check(_wav(channels: 6)), isFalse);
  });

  test('a header the recorder never finished is converted', () async {
    expect(await check(_wav(dataSize: 0)), isFalse);
    expect(await check(_wav(dataSize: 0xFFFFFFFF)), isFalse);
  });

  test('other files are converted', () async {
    expect(await check(Uint8List(0)), isFalse);
    expect(
      await check(Uint8List.fromList('\x00\x00\x00\x20ftypM4A '.codeUnits)),
      isFalse,
    );
    expect(await isWhisperWav(File('${dir.path}/missing.wav')), isFalse);
  });
}

/// A WAV file holding 0.1 s of silence, with the given header fields.
Uint8List _wav({
  int format = 1,
  int channels = 1,
  int rate = 16000,
  int bits = 16,
  int? extensibleFormat,
  Map<String, int> before = const <String, int>{},
  int? dataSize,
}) {
  final BytesBuilder out = BytesBuilder();
  void id(String name) => out.add(name.codeUnits);
  void u16(int value) => out.add(
        (ByteData(2)..setUint16(0, value, Endian.little)).buffer.asUint8List(),
      );
  void u32(int value) => out.add(
        (ByteData(4)..setUint32(0, value, Endian.little)).buffer.asUint8List(),
      );

  final int bytes = rate ~/ 10 * channels * bits ~/ 8;
  final bool extensible = extensibleFormat != null;
  id('RIFF');
  u32(0); // patched below
  id('WAVE');
  before.forEach((String name, int size) {
    id(name);
    u32(size);
    out.add(Uint8List(size + size % 2));
  });
  id('fmt ');
  u32(extensible ? 40 : 16);
  u16(extensible ? 0xFFFE : format);
  u16(channels);
  u32(rate);
  u32(rate * channels * bits ~/ 8);
  u16(channels * bits ~/ 8);
  u16(bits);
  if (extensible) {
    u16(22); // cbSize
    u16(bits); // valid bits per sample
    u32(0); // channel mask
    u16(extensibleFormat); // first two bytes of the sub-format GUID
    out.add(Uint8List(14));
  }
  id('data');
  u32(dataSize ?? bytes);
  out.add(Uint8List(bytes));

  final Uint8List wav = out.takeBytes();
  ByteData.sublistView(wav).setUint32(4, wav.length - 8, Endian.little);
  return wav;
}
