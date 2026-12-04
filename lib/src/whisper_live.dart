import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:math' show min;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:universal_io/io.dart';

/// Native streaming bindings.
typedef _StreamStartNative = Pointer<Utf8> Function(Pointer<Utf8> body);
typedef _StreamFeedNative = Pointer<Utf8> Function(
    Pointer<Float> pcm, Int32 nSamples);
typedef _StreamFeedDart = Pointer<Utf8> Function(Pointer<Float> pcm, int n);
typedef _StreamStopNative = Pointer<Utf8> Function();
typedef _FreeResponseNative = Void Function(Pointer<Utf8> response);
typedef _FreeResponseDart = void Function(Pointer<Utf8> response);

/// A running live transcription session.
///
/// Obtain one from `WhisperController.transcribeLive` or
/// [startWhisperLiveSession]. Listen to [partials] for progressively refined
/// transcripts while audio is being fed, and call [stop] to get the final
/// text and release the native context.
class WhisperLiveSession {
  WhisperLiveSession._(this._toWorker, this._partials);

  final SendPort _toWorker;
  final StreamController<String> _partials;
  final Completer<String> _final = Completer<String>();
  bool _stopped = false;

  // One batch is with the worker at a time; audio fed meanwhile waits here
  // and goes over as one batch, so a backlog after a slow decode costs one
  // decode instead of one per chunk.
  final Queue<Uint8List> _backlog = Queue<Uint8List>();
  int _backlogBytes = 0;
  int _inFlightBytes = 0;

  /// Progressively refined transcripts of the audio fed so far. Each event
  /// replaces the previous one (it is the full text, not a delta).
  Stream<String> get partials => _partials.stream;

  /// Completes with the final transcript once the session has ended, either
  /// through [stop] or because an error ended it early (that error is also
  /// delivered on [partials]).
  Future<String> get done => _final.future;

  /// How much of the audio passed to [feed] the session hasn't processed
  /// yet. It stays near zero while the device keeps up and grows when the
  /// model decodes slower than real time. Zero once the session has ended.
  Duration get lag => _final.isCompleted
      ? Duration.zero
      : Duration(
          microseconds: (_backlogBytes + _inFlightBytes) *
              Duration.microsecondsPerSecond ~/
              _bytesPerSecond,
        );

  /// Feed 16 kHz mono PCM16 (little-endian) audio bytes.
  void feed(Uint8List pcm16Bytes) {
    if (_stopped || _final.isCompleted || pcm16Bytes.isEmpty) return;
    // A copy: the caller may reuse its buffer while this one waits.
    _backlog.add(Uint8List.fromList(pcm16Bytes));
    _backlogBytes += pcm16Bytes.length;
    if (_inFlightBytes == 0) _sendBatch();
  }

  /// Finish the session: transcribe any remaining audio, release the native
  /// context, and return the final transcript.
  Future<String> stop() {
    if (!_stopped && !_final.isCompleted) {
      _stopped = true;
      while (_backlogBytes > 0) {
        _sendBatch();
      }
      _toWorker.send(const ['stop']);
    }
    return _final.future;
  }

  void _sendBatch() {
    final int size = min(_backlogBytes, _maxBatchBytes);
    final Uint8List batch = Uint8List(size);
    int filled = 0;
    while (filled < size) {
      final Uint8List chunk = _backlog.removeFirst();
      final int take = min(chunk.length, size - filled);
      batch.setRange(filled, filled + take, chunk);
      if (take < chunk.length) {
        _backlog.addFirst(Uint8List.sublistView(chunk, take));
      }
      filled += take;
    }
    _backlogBytes -= size;
    _inFlightBytes += size;
    _toWorker.send(['feed', batch]);
  }

  /// The worker has processed a batch of [bytes].
  void _onFed(int bytes) {
    _inFlightBytes -= bytes;
    if (_inFlightBytes == 0 &&
        _backlogBytes > 0 &&
        !_stopped &&
        !_final.isCompleted) {
      _sendBatch();
    }
  }
}

/// 16 kHz mono PCM16.
const int _bytesPerSecond = 16000 * 2;

/// The most audio the worker gets in one message.
const int _maxBatchBytes = 10 * _bytesPerSecond;

/// Start a live transcription session against the ggml model file at
/// [modelPath].
///
/// This is the low-level entry point behind
/// `WhisperController.transcribeLive`: it accepts any local model file and
/// leaves audio delivery to the caller — feed 16 kHz mono little-endian
/// PCM16 audio with [WhisperLiveSession.feed] and finish with
/// [WhisperLiveSession.stop]. A worker isolate owns the native stream, so
/// inference never blocks the calling isolate. Only one live session can
/// run at a time: starting another before the first has stopped throws.
///
/// Throws if the session cannot start, for example when [modelPath] is not
/// a loadable model.
///
/// The `gate*` parameters tune the native energy gate that keeps silence
/// away from the decoder; see `WhisperController.transcribeLive` for
/// details.
///
/// [keepModelLoaded] parks the session's model in native memory on
/// [WhisperLiveSession.stop] instead of freeing it, so the next session
/// (or one-shot transcription) with the same model file skips the
/// multi-second load — see `TranscribeRequest.keepModelLoaded` for the
/// memory trade-off. A session also borrows an already-parked model
/// automatically when the path matches, and returns it on stop.
Future<WhisperLiveSession> startWhisperLiveSession({
  required String modelPath,
  String lang = 'en',
  bool translate = false,
  String? initialPrompt,
  bool suppressNonSpeechTokens = false,
  bool keepModelLoaded = false,
  int threads = 4,
  double gateRmsMin = 0.0015,
  double gateVoiceRatio = 2.5,
  double gateNoiseFloorCap = 0.01,
}) async {
  final ReceivePort fromWorker = ReceivePort();
  final ReceivePort workerErrors = ReceivePort();
  final StreamController<String> partials = StreamController<String>();
  final Completer<SendPort> ready = Completer<SendPort>();
  final Completer<void> started = Completer<void>();
  WhisperLiveSession? session;
  String lastText = '';

  final Isolate worker = await Isolate.spawn(
    _liveWorker,
    fromWorker.sendPort,
    paused: true,
    onError: workerErrors.sendPort,
    debugName: 'whisper_ggml live',
  );
  // On the same port as the worker's own messages, so 'exit' always arrives
  // after whatever the worker sent last.
  worker
    ..addOnExitListener(fromWorker.sendPort, response: const ['exit'])
    ..resume(worker.pauseCapability!);

  // Settles the start, or ends a running session with the last partial so
  // stop() never hangs. [error] is null only for a normal 'final'.
  void finish(Object? error, {bool nativeSessionOpen = false}) {
    if (!ready.isCompleted) {
      ready.completeError(error!);
    } else if (!started.isCompleted) {
      started.completeError(error!);
    } else if (!session!._final.isCompleted) {
      if (!partials.isClosed) {
        if (error != null) partials.addError(error);
        // Not awaited: close() only completes once someone has listened.
        unawaited(partials.close());
      }
      session._final.complete(lastText);
      if (nativeSessionOpen) unawaited(_stopNativeStream());
    }
    fromWorker.close();
    workerErrors.close();
    worker.kill(priority: Isolate.immediate);
  }

  fromWorker.listen((dynamic message) {
    final List<dynamic> msg = message as List<dynamic>;
    switch (msg[0] as String) {
      case 'ready':
        ready.complete(msg[1] as SendPort);
      case 'started':
        started.complete();
      case 'partial':
        lastText = msg[1] as String;
        if (!partials.isClosed) partials.add(lastText);
      case 'fed':
        session!._onFed(msg[1] as int);
      case 'final':
        lastText = msg[1] as String;
        finish(null);
      case 'error':
        // The worker has already closed its native session.
        finish(Exception(msg[1] as String));
      case 'exit':
        finish(
          StateError('whisper_ggml: the live transcription worker exited'),
          nativeSessionOpen: started.isCompleted,
        );
    }
  });
  workerErrors.listen((dynamic message) {
    final List<dynamic> error = message as List<dynamic>;
    finish(
      StateError('whisper_ggml: the live transcription worker crashed: '
          '${error[0]}'),
      nativeSessionOpen: started.isCompleted,
    );
  });

  final SendPort toWorker = await ready.future;
  final WhisperLiveSession live = WhisperLiveSession._(toWorker, partials);
  session = live;

  toWorker.send([
    'start',
    json.encode({
      'model': modelPath,
      'language': lang,
      'is_translate': translate,
      'threads': threads,
      'suppress_non_speech_tokens': suppressNonSpeechTokens,
      'keep_model_loaded': keepModelLoaded,
      'gate_rms_min': gateRmsMin,
      'gate_voice_ratio': gateVoiceRatio,
      'gate_floor_cap': gateNoiseFloorCap,
      if (initialPrompt != null && initialPrompt.isNotEmpty)
        'initial_prompt': initialPrompt,
    }),
  ]);

  await started.future;
  return live;
}

/// The native library's streaming entry points.
class _StreamLib {
  _StreamLib(DynamicLibrary lib)
      : start = lib.lookupFunction<_StreamStartNative, _StreamStartNative>(
          'stream_start',
        ),
        feed = lib.lookupFunction<_StreamFeedNative, _StreamFeedDart>(
          'stream_feed',
        ),
        stop = lib.lookupFunction<_StreamStopNative, _StreamStopNative>(
          'stream_stop',
        ),
        _free = lib.lookupFunction<_FreeResponseNative, _FreeResponseDart>(
          'whisper_ggml_free_response',
        );

  final _StreamStartNative start;
  final _StreamFeedDart feed;
  final _StreamStopNative stop;
  final _FreeResponseDart _free;

  /// Decodes a native response and frees it with the library's own `free`.
  /// Dart's `malloc.free` is a different allocator on Windows.
  Map<String, dynamic> take(Pointer<Utf8> response) {
    try {
      return json.decode(response.toDartString()) as Map<String, dynamic>;
    } finally {
      _free(response);
    }
  }
}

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

/// Closes a native session whose worker died before stopping it, so the
/// next [startWhisperLiveSession] isn't refused. stream_stop may decode the
/// remaining audio, so it runs off the calling isolate.
Future<void> _stopNativeStream() async {
  try {
    await Isolate.run(() {
      final _StreamLib native = _StreamLib(_openLib());
      native.take(native.stop());
    });
  } on Object {
    // Best effort: loading the library may be what failed in the first
    // place.
  }
}

/// Worker isolate: owns all FFI calls so whisper_full never blocks the UI
/// isolate. Every 'feed' is answered with 'fed' unless the session fails:
/// the session sends its next batch only after that answer.
void _liveWorker(SendPort toMain) {
  final _StreamLib native;
  try {
    native = _StreamLib(_openLib());
  } on Object catch (e) {
    toMain.send(['error', 'whisper_ggml: cannot load the native library: $e']);
    return;
  }

  final ReceivePort inbox = ReceivePort();
  toMain.send(['ready', inbox.sendPort]);

  String lastPartial = '';
  int pendingByte = -1; // odd trailing byte carried into the next chunk
  // Whether this worker holds the process-wide native stream. Only then may
  // it stop it: a refused start leaves another session's stream in place.
  bool holdsStream = false;

  void fail(String message) {
    if (holdsStream) {
      holdsStream = false;
      try {
        native.take(native.stop());
      } on Object {
        // Reporting the original error matters more.
      }
    }
    toMain.send(['error', message]);
    inbox.close();
  }

  inbox.listen((dynamic message) {
    final List<dynamic> msg = message as List<dynamic>;
    try {
      switch (msg[0] as String) {
        case 'start':
          final Pointer<Utf8> body = (msg[1] as String).toNativeUtf8();
          final Map<String, dynamic> result;
          try {
            result = native.take(native.start(body));
          } finally {
            malloc.free(body);
          }
          if (result['@type'] == 'error') {
            fail(result['message'] as String? ?? 'stream_start failed');
          } else {
            holdsStream = true;
            toMain.send(const ['started']);
          }
        case 'feed':
          final Uint8List batch = msg[1] as Uint8List;
          Uint8List bytes = batch;
          // Normalize the chunk: asInt16List needs an even byte offset, and
          // an odd-length chunk would shift every following sample by one
          // byte (silent corruption), so the trailing byte is carried into
          // the next chunk instead.
          if (pendingByte >= 0 ||
              bytes.offsetInBytes.isOdd ||
              bytes.length.isOdd) {
            final Uint8List merged =
                Uint8List(bytes.length + (pendingByte >= 0 ? 1 : 0));
            int offset = 0;
            if (pendingByte >= 0) merged[offset++] = pendingByte;
            merged.setRange(offset, offset + bytes.length, bytes);
            if (merged.length.isOdd) {
              pendingByte = merged.last;
              bytes = Uint8List.sublistView(merged, 0, merged.length - 1);
            } else {
              pendingByte = -1;
              bytes = merged;
            }
          }
          String? error;
          if (bytes.isNotEmpty) {
            final Int16List samples = bytes.buffer
                .asInt16List(bytes.offsetInBytes, bytes.length ~/ 2);
            final Pointer<Float> pcm = malloc.allocate<Float>(
              samples.length * sizeOf<Float>(),
            );
            final Map<String, dynamic> result;
            try {
              final Float32List dest = pcm.asTypedList(samples.length);
              for (int i = 0; i < samples.length; i++) {
                dest[i] = samples[i] / 32768.0;
              }
              result = native.take(native.feed(pcm, samples.length));
            } finally {
              malloc.free(pcm);
            }
            if (result['@type'] == 'error') {
              error = result['message'] as String? ?? 'stream_feed failed';
            } else {
              final String text = result['text'] as String? ?? '';
              if (text != lastPartial) {
                lastPartial = text;
                toMain.send(['partial', text]);
              }
            }
          }
          if (error != null) {
            fail(error);
          } else {
            toMain.send(['fed', batch.length]);
          }
        case 'stop':
          holdsStream = false;
          final Map<String, dynamic> result = native.take(native.stop());
          toMain.send([
            'final',
            result['@type'] == 'error'
                ? lastPartial
                : result['text'] as String? ?? lastPartial,
          ]);
          inbox.close();
      }
    } on Object catch (e) {
      fail('whisper_ggml: live transcription failed: $e');
    }
  });
}
