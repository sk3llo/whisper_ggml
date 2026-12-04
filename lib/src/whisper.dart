import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:universal_io/io.dart';
import 'package:whisper_ggml/src/models/whisper_model.dart';
import 'package:whisper_ggml/src/whisper_audio_convert.dart';

import 'models/requests/release_model_request.dart';
import 'models/requests/transcribe_request.dart';
import 'models/requests/transcribe_request_dto.dart';
import 'models/requests/version_request.dart';
import 'models/responses/whisper_transcribe_response.dart';
import 'models/responses/whisper_version_response.dart';
import 'models/whisper_dto.dart';
import 'whisper_wav.dart';

export 'models/_models.dart';
export 'whisper_audio_convert.dart';

/// Native request type
typedef WReqNative = Pointer<Utf8> Function(Pointer<Utf8> body);

typedef _FreeResponseNative = Void Function(Pointer<Utf8> response);
typedef _FreeResponseDart = void Function(Pointer<Utf8> response);

/// Entry point
class Whisper {
  /// [model] is required
  /// [modelDir] is path where downloaded model will be stored.
  /// Default to library directory
  const Whisper({required this.model, this.modelDir});

  /// model used for transcription
  final WhisperModel model;

  /// override of model storage path
  final String? modelDir;

  DynamicLibrary _openLib() {
    if (Platform.isAndroid) {
      return DynamicLibrary.open('libwhisper.so');
    } else if (Platform.isWindows) {
      return DynamicLibrary.open('whisper_ggml.dll');
    } else if (Platform.isLinux) {
      return DynamicLibrary.open('libwhisper_ggml.so');
    } else {
      return DynamicLibrary.process();
    }
  }

  Future<Map<String, dynamic>> _request({
    required WhisperRequestDto whisperRequest,
  }) async {
    return Isolate.run(() async {
      final DynamicLibrary lib = _openLib();
      final WReqNative request =
          lib.lookupFunction<WReqNative, WReqNative>('request');
      // Responses must go back to the library's own free: on Windows,
      // Dart's malloc.free is CoTaskMemFree, a different allocator.
      final _FreeResponseDart freeResponse =
          lib.lookupFunction<_FreeResponseNative, _FreeResponseDart>(
        'whisper_ggml_free_response',
      );

      final Pointer<Utf8> data =
          whisperRequest.toRequestString().toNativeUtf8();
      final Pointer<Utf8> res = request(data);
      malloc.free(data);
      try {
        return json.decode(res.toDartString()) as Map<String, dynamic>;
      } finally {
        freeResponse(res);
      }
    });
  }

  /// Transcribe audio file to text
  ///
  /// [onProgress] is invoked with whisper.cpp's transcription progress
  /// (0–100, coarse steps) while inference runs.
  Future<WhisperTranscribeResponse> transcribe({
    required TranscribeRequest transcribeRequest,
    required String modelPath,
    void Function(int percent)? onProgress,
  }) async {
    // A listener callable may be invoked from whisper's worker thread;
    // it delivers to this isolate. Kept open until the request finishes.
    final NativeCallable<Void Function(Int32)>? progressCallable =
        onProgress == null
            ? null
            : NativeCallable<Void Function(Int32)>.listener(onProgress);
    Directory? workDir;
    try {
      String audio = transcribeRequest.audio;
      if (!await isWhisperWav(File(audio))) {
        // The WAV goes in a private temp folder, never next to the input:
        // the input's folder may be read-only or already hold a file of that
        // name.
        workDir = await (await getTemporaryDirectory()).createTemp(
          'whisper_ggml_',
        );
        final File? converted = await WhisperAudioConvert(
          audioInput: File(audio),
          audioOutput: File(
            '${workDir.path}${Platform.pathSeparator}audio.wav',
          ),
        ).convert();
        audio = converted?.path ?? audio;
      }

      final Map<String, dynamic> result = await _request(
        whisperRequest: TranscribeRequestDto.fromTranscribeRequest(
          transcribeRequest.copyWith(audio: audio),
          modelPath,
          progressCallbackAddress: progressCallable?.nativeFunction.address,
        ),
      );

      if (result['text'] == null) {
        throw Exception(result['message']);
      }
      return WhisperTranscribeResponse.fromJson(result);
    } catch (e) {
      debugPrint(e.toString());
      rethrow;
    } finally {
      progressCallable?.close();
      if (workDir != null) {
        try {
          await workDir.delete(recursive: true);
        } on FileSystemException catch (e) {
          debugPrint('Could not delete ${workDir.path}: $e');
        }
      }
    }
  }

  /// Free the model parked in native memory by a transcription with
  /// `keepModelLoaded: true`. Safe to call when nothing is parked.
  ///
  /// A transcription still in flight keeps its model until it completes;
  /// one that was started with `keepModelLoaded: true` parks the model
  /// again when it finishes.
  Future<void> releaseModel() async {
    final Map<String, dynamic> result = await _request(
      whisperRequest: const ReleaseModelRequest(),
    );
    if (result['@type'] == 'error') {
      throw Exception(result['message']);
    }
  }

  /// Get whisper version
  Future<String?> getVersion() async {
    final Map<String, dynamic> result = await _request(
      whisperRequest: const VersionRequest(),
    );

    final WhisperVersionResponse response = WhisperVersionResponse.fromJson(
      result,
    );
    return response.message;
  }
}
