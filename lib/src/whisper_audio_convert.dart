import 'dart:async';

import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_session.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';
import 'package:flutter/foundation.dart';
import 'package:universal_io/io.dart';

/// Class used to convert any audio file to wav
class WhisperAudioConvert {
  ///
  const WhisperAudioConvert({
    required this.audioInput,
    required this.audioOutput,
  });

  /// Input audio file
  final File audioInput;

  /// Output audio file
  /// Overwriten if already exist
  final File audioOutput;

  /// FFmpeg arguments that convert [audioInput] to a 16 kHz mono 16-bit WAV
  /// at [audioOutput]. Each path is one element, so spaces or quotes in a
  /// path never split it into several arguments.
  @visibleForTesting
  List<String> get ffmpegArguments => <String>[
        '-y',
        '-i',
        audioInput.path,
        '-ar',
        '16000',
        '-ac',
        '1',
        '-c:a',
        'pcm_s16le',
        audioOutput.path,
      ];

  /// convert [audioInput] to wav file
  Future<File?> convert() async {
    if (Platform.isWindows || Platform.isLinux) {
      return _convertWithFfmpegCli();
    }

    // Not FFmpegKit.execute: it re-splits one command string on spaces and
    // quotes, which breaks paths such as "New Recording 2.m4a" and lets a
    // file name add FFmpeg options.
    final FFmpegSession session = await FFmpegKit.executeWithArguments(
      ffmpegArguments,
    );

    final ReturnCode? returnCode = await session.getReturnCode();

    if (ReturnCode.isSuccess(returnCode)) {
      return audioOutput;
    } else if (ReturnCode.isCancel(returnCode)) {
      debugPrint('File convertion canceled');
    } else {
      debugPrint(
        'File convertion error with returnCode ${returnCode?.getValue()}',
      );
    }

    return null;
  }

  /// Windows and Linux convert with an `ffmpeg` executable from PATH.
  /// ffmpeg_kit_flutter_new_min 3.x builds for both, but its Linux build
  /// cannot load its own library in a Flutter app (fixed in 4.0, which needs
  /// macOS 11), so desktop keeps the PATH executable for now. Returns null
  /// when ffmpeg is missing or fails; callers then transcribe the original
  /// file, which works as long as it is already a 16 kHz mono WAV.
  Future<File?> _convertWithFfmpegCli() async {
    try {
      final ProcessResult result = await Process.run(
        'ffmpeg',
        ffmpegArguments,
      );
      if (result.exitCode == 0) {
        return audioOutput;
      }
      debugPrint(
        'File convertion error with exitCode ${result.exitCode}: '
        '${result.stderr}',
      );
    } on ProcessException {
      debugPrint(
        'ffmpeg not found on PATH; passing audio through unconverted. '
        'Input must be a 16 kHz mono WAV.',
      );
    }
    return null;
  }
}
