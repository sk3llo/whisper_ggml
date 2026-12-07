## 2.14.1

* **Fixed: on iOS and macOS, `language: 'auto'` failed with `error: unknown language`** ([#35](https://github.com/sk3llo/whisper_ggml/pull/35)). The Apple shims check the language code against whisper.cpp's language table before transcribing. The plugin had added `auto` to that table in 1.6.0, and the whisper.cpp update in 2.0.0 dropped it, so from then on the check rejected `auto` and the language was never detected there. `auto` and an empty language now detect it, as they already did on Android, Linux and Windows. The default, `en`, was not affected. Contributed by @SiwonP
* Verified: a new native test transcribes the JFK sample with `auto` and with an empty language. It fails on 2.14.0 with `error: unknown language` and passes on this release, along with the other six, through `tool/native_test.sh` on macOS. On the iOS simulator (iOS 26.5), the example app's JFK sample, which uses `auto`, transcribes correctly. Android, Linux and Windows are unchanged and were not run again

## 2.14.0

* **A WAV that whisper.cpp reads is no longer converted.** A 16 kHz 16-bit PCM WAV, mono or stereo, goes straight to whisper.cpp, with no FFmpeg run and no temporary copy (115 MB per hour of audio). That covers recordings from the `record` package with `AudioEncoder.wav` and `sampleRate: 16000`. Any other file, including a WAV whose header the recorder never finished, is converted as before
* **Windows converts with the bundled FFmpeg.** It used the `ffmpeg` executable on `PATH`, and without one only 16 kHz WAVs worked, even though `ffmpeg_kit_flutter_new_min` already ships FFmpeg with every Windows app. m4a, mp3 and other formats now work there out of the box. Linux still uses the `ffmpeg` on `PATH`
* **Native tests are part of every release.** `test_native/` runs batch transcription and live sessions against a real build of the plugin, now including a missing model (batch and live) and the one-session rule as well as long pauses. `tool/native_test.ps1` runs it on Windows like `tool/native_test.sh` on macOS, and `test_native/README.md` asks for both before a release
* Verified: all six native tests pass through `tool/native_test.sh` on macOS and through `tool/native_test.ps1` on Windows, which downloaded the model into a fresh cache and checked it first. Their batch test, a 16 kHz WAV with no FFmpegKit or path_provider available, fails on 2.13.0, and unit tests cover the WAV check. On the iOS simulator a 16 kHz WAV runs no FFmpeg session and an m4a runs one, and the m4a files with spaces and quotes in their names still convert. On Windows 10 x64 (Flutter 3.41.5), in a release build on a machine with no `ffmpeg` on `PATH`, the 16 kHz WAV transcribes without FFmpeg, and `New Recording 2.m4a` and a 44.1 kHz stereo WAV each convert in one FFmpegKit run (FFmpeg n8.1.2) and transcribe correctly, leaving no temporary folder. Not run on Android or Linux

## 2.13.0

* **Fixed: a pause in a live session stalled the next words and put `[BLANK_AUDIO]` in the transcript.** The native buffer kept every sample of silence, so the first speech after a pause decoded the whole pause in one blocking call. With the tiny model on an M3 Max, a 10-minute pause cost 10 s and 20 `[BLANK_AUDIO]` markers, a 30-minute pause 26 s and 60 markers, and memory grew by about 10 MB a minute of silence. An utterance now ends after 2 s of silence: its text is committed and its samples dropped, keeping half a second of lead-in for the next one, so a pause costs nothing however long it lasts. Text before such a pause is final: later partials keep it as it is
* The energy gate measures every 100 ms of audio on its own, so a large chunk keeps its pauses instead of averaging them away
* **Live sessions catch up after a slow decode.** Audio fed while the model decodes waits in the session and reaches the worker as one batch of up to 10 s, which costs one decode instead of one per chunk. The new `WhisperLiveSession.lag` says how much fed audio hasn't been processed yet
* `test_native/` holds tests that run against the real native library; `tool/native_test.sh` builds it and runs them on macOS
* Verified: the new pause test fails on 2.12.0's native library and passes on this one (`tool/native_test.sh`, macOS). Against the real macOS library, 10 or 30 minutes of quiet between two utterances now leaves memory flat (352 MB, against 437 and 661 MB before), the slowest feed after the pause takes 0.22 s (against 10.5 and 25.7 s), and the transcript holds both utterances with no `[BLANK_AUDIO]`. On the iOS simulator the live-session checks pass, and 10 minutes 22 seconds of audio fed at once shows as exactly that much lag and is processed about a second after `stop()`. The Android build (arm64, armv7, x86_64) compiles. On Windows 10 x64 (Flutter 3.41.5, Visual Studio 2022), the unit tests pass, the example builds in debug and release, the native tests pass against both builds of the DLL, and a 10-minute pause leaves memory flat, with the slowest feed after it at 0.4 s

## 2.12.0

* **Fixed: a live session that could not start never said so.** With a missing model, `transcribeLive` and `startWhisperLiveSession` got the native error but their futures never completed, because the cleanup waited for a stream nobody was listening to yet. They now throw the native error right away (`stream_start: failed to load model …`). A worker isolate that can't load the native library, which used to hang the same way, now fails the start too, and a worker that dies mid-session ends the session instead of leaving `stop()` waiting
* **Only one live session runs at a time, as documented.** Starting a second one used to dispose the first session's native context while the first still fed it. It now throws `stream_start: a live session is already running; stop it first`. A hot restart doesn't stop a running session, so restart the app before starting the next one
* **`transcribeLive` stops listening to `pcm16Stream` when the session ends**, through `stop()` or an error. The new `WhisperLiveSession.done` completes at that point with the final transcript
* **Fixed: on Windows, Dart freed native responses with the wrong allocator.** The plugin allocates every response with the C runtime's `malloc`, but Dart freed them with package:ffi's `malloc.free`, which is `CoTaskMemFree` on Windows. In a debug build, which is what `flutter run` makes, that crashed the app with heap corruption (`0xC0000374`); release builds happened to survive it. The native library now exports `whisper_ggml_free_response`, and batch and live transcription free every response through it, on all platforms
* **Fixed: `downloadModel` could save an error page as the model.** It wrote whatever the server sent to the model path, so a `503` from Hugging Face became a broken model that every later call reused, and it held the whole file (up to 3 GB) in memory first. It now streams to `<model>.download`, checks the HTTP status, the size and the SHA-256 that Hugging Face publishes for the file, and only then renames it into place. A failed download throws an `HttpException` and leaves nothing behind, so calling again retries, and concurrent calls share one download. A file of the wrong size at the model path, such as an error page an earlier version saved, is downloaded again. `WhisperModel.sizeBytes` and `WhisperModel.sha256` hold the expected values, and `crypto` is now a dependency
* README: the quick start and the live example download their model first. `transcribe` and `transcribeLive` have never downloaded it, so the quick start failed on a fresh install
* Verified end to end on the iOS simulator through the public API, with the real native library and Hugging Face: a session whose model is missing fails its start in about 10 ms, a second session is refused while the first keeps transcribing, a new one starts once the first has stopped, `transcribeLive` stops listening when its session ends, and two concurrent `downloadModel` calls replace a saved `Service Unavailable` file with the verified model, which then transcribes. Every native response there is freed through `whisper_ggml_free_response`, which the Android (arm64) and macOS builds export too. On Windows 10 x64 (Flutter 3.41.5, Visual Studio 2022), the unit tests pass, the example builds in debug and release, and batch transcription and the same live-session checks pass through the Dart API against both builds of the DLL

## 2.11.0

* **Security: requires `ffmpeg_kit_flutter_new_min` 3.4.2 or later.** The previous constraint, `^2.1.0`, could only resolve to 2.1.0, which bundles FFmpeg 7.1.1 with the MagicYUV heap out-of-bounds write tracked as CVE-2026-8461 ([GHSA-f972-87hw-qv85](https://github.com/sk3llo/ffmpeg_kit_flutter/security/advisories/GHSA-f972-87hw-qv85)). 3.4.2 is the first release with the fixed FFmpeg 8.1.2 on Android, iOS and macOS (3.4.1 only fixed Windows). Run `flutter pub upgrade` to pick it up: Flutter 3.41 and later resolve 3.7.x, older versions 3.6.8
* **Fixed: on Android, iOS and macOS, audio files with spaces or quotes in their path failed to convert.** The plugin handed FFmpeg one command string, which ffmpeg_kit splits again on spaces and quotes, so `New Recording 2.m4a` reached FFmpeg as several arguments, and a file name could add FFmpeg options of its own. Transcription then fell back to the original file, which only works for a 16 kHz mono WAV. The arguments are now passed as a list, as Windows and Linux already did
* **The converted WAV now goes to a private folder in the app's temporary directory and is deleted after transcription.** It used to be written next to the input as `<input>.wav` and kept: that replaced any file of that name, left a copy of the audio behind, and failed in folders the app can only read. Concurrent transcriptions of the same file no longer share one output file either
* **Desktop builds:** `ffmpeg_kit_flutter_new_min` 3.x builds for Windows and Linux too, so apps that use this plugin now build it there, although transcription on those platforms still converts with the `ffmpeg` on `PATH`. The build downloads a prebuilt FFmpeg from GitHub (on Windows, about 23 MB of DLLs in the app), and Linux builds need `libjson-glib-dev` (Fedora: `json-glib-devel`). Its Linux build is x64-only: to build for Linux on arm64, add `ffmpeg_kit_flutter_new_min: 3.5.5`, the newest release without a Linux build, to your app's dependencies
* Verified end to end on the iOS simulator through the public API: `New Recording 2.m4a`, `Mom's call.m4a` and `say "hi" twice.m4a`, in a folder whose name has a space, convert to 16 kHz mono WAV and transcribe correctly, with no WAV left beside the input and the temporary folder removed, on FFmpeg n8.1.2. Android (arm64) and macOS builds bundle FFmpeg n8.1.2, and so does a Windows x64 release build of the example app (Flutter 3.41.5, Visual Studio 2022), where the unit tests also pass

## 2.10.0

* Swift Package Manager support on iOS and macOS ([#34](https://github.com/sk3llo/whisper_ggml/issues/34)). Apps with SPM enabled (the default since Flutter 3.44) now build the plugin as a Swift package instead of falling back to CocoaPods; CocoaPods keeps working. Both build the same sources with the same settings (C++20, `-O3`, Accelerate) into a dynamic `whisper-ggml` / `whisper_ggml` framework. The native sources moved from `ios/Classes` and `macos/Classes` to `ios/whisper_ggml/Sources/whisper_ggml` and `macos/whisper_ggml/Sources/whisper_ggml`, the layout SPM requires
* Verified with SPM: end-to-end transcription on macOS and an unsigned iOS arm64 device build; with CocoaPods: the same macOS run and iOS build

## 2.9.0

* Upgraded the vendored whisper.cpp from v1.9.1 to **v1.9.5** (ggml 0.26.0) on all five platforms. No API changes: transcripts, segment timestamps, VAD and diarization output are identical to 2.8.1 in side-by-side runs, and transcription is as fast or up to ~8% faster on x64 (Windows, Linux)
* Fixed a heap out-of-bounds read when transcribing extremely short audio (a WAV with a single sample), reproduced on 2.8.1 under AddressSanitizer through `transcribe` (upstream [whisper.cpp#3956](https://github.com/ggml-org/whisper.cpp/pull/3956))
* Other upstream fixes that reach this plugin: the decoder RNG is re-seeded on every call, so a model kept resident with `keepModelLoaded` behaves like a freshly loaded one when decoding falls back to sampling ([whisper.cpp#4025](https://github.com/ggml-org/whisper.cpp/pull/4025)); an uninitialized read in the mel spectrogram is gone; malformed or truncated model files are rejected instead of overflowing memory; and on Android, ggml's CPU affinity mask is now actually applied
* Build: the Android, Linux and Windows CMake files compile the new ggml CPU `tiled/` kernels and whisper.cpp's ANEForge encoder hook, which compiles to a stub everywhere except Apple arm64 and stays inactive unless the `ANEFORGE_ENCODER` environment variable is set. Android now defines `_GNU_SOURCE`, which ggml's thread-affinity code needs
* Verified end to end through the public Dart API on macOS, the iOS simulator, the Android emulator, a physical Android phone and Linux x64, with an iOS arm64 device build and a native MSVC build on Windows x64

## 2.8.1

* Fixed the iOS podspec overriding the host app's build settings ([#32](https://github.com/sk3llo/whisper_ggml/issues/32)): it declared `IPHONEOS_DEPLOYMENT_TARGET = 15.6` and `CLANG_CXX_LANGUAGE_STANDARD = c++20` in `s.xcconfig`, which CocoaPods applies to the app's `Pods-Runner` xcconfig as well as to the plugin. On iOS that xcconfig outranks project-level build settings, and Flutter's template sets the deployment target at the project level. An app targeting iOS 16 or later this way was built for 15.6 and failed to compile wherever it called iOS 16 APIs without `#available` checks. Both settings now apply only to the plugin's own target, which still builds for iOS 15.6 with C++20. Thanks @TechupBusiness for the report and the suggested fix
* If your Xcode project's iOS deployment target is below 15.6, raise it to 15.6 (Runner → General → Minimum Deployments): the leaked setting used to raise it silently. Such an app still builds, but the linker warns that `whisper_ggml.framework` was built for a newer iOS version, and the app would claim to support iOS versions the plugin doesn't
* macOS: `CLANG_CXX_LANGUAGE_STANDARD` moved out of `s.xcconfig` the same way. Flutter's macOS template already overrode the leaked value with its own project setting

## 2.8.0

* Opt-in cap on how much earlier text conditions each window of `transcribe` ([#31](https://github.com/sk3llo/whisper_ggml/pull/31)): pass `maxContext` (controller and low-level API) to set whisper.cpp's `n_max_text_ctx`, the CLI's `--max-context` / `-mc`. `maxContext: 0` decodes every 30-second window without the text decoded before it — the closest match to Python whisper's `condition_on_previous_text=False` — which stops one hallucinated phrase from repeating window after window on long recordings. On a ~3 h recording with `ggml-base-q5_1`, the share of segments inside runs of five or more identical segments fell from 71% to 1.4%. whisper.cpp feeds `initialPrompt` through the same budget, so `0` also disables it. Off by default; implemented in all three native shims. Contributed by @TechupBusiness
* Corrected the `noContext` docs: it clears text that an earlier transcription left on the model context, but never stopped the windows of one recording from conditioning on each other, so it was not equivalent to `condition_on_previous_text=False` as previously documented
* README: the decoding-options table now says which options `transcribeLive` accepts (it never took `noContext`)

## 2.7.1

* Fixed Android builds failing at `checkDebugAarMetadata` on newer toolchains ([#30](https://github.com/sk3llo/whisper_ggml/issues/30)): the plugin compiled against `compileSdk 34` while its own dependency `ffmpeg_kit_flutter_new_min` 2.1.0 requires consumers to compile against 35 or later, and an app cannot override a plugin's `compileSdk`. The plugin now uses `compileSdk 36`, Flutter's own default. Thanks @d4kr for the report
* Corrected the Android minimum to **API 24** (`minSdkVersion` 21 → 24, README updated). ffmpeg-kit already required API 24, so apps below it never built; the plugin's declaration now says so instead of advertising API 21
* Example app: bumped the Android Gradle Plugin from 8.4.0 to 8.7.0 (Flutter 3.44 rejects AGP below 8.6.0, so the example no longer built for Android)

## 2.7.0

* Opt-in Silero voice-activity detection for `transcribe` ([#29](https://github.com/sk3llo/whisper_ggml/issues/29)): pass `vadModelPath` (controller and low-level API) to run whisper.cpp's built-in VAD before decoding, so only detected speech is transcribed — the standard defence against whisper hallucinating or looping over the leading/trailing silence of push-to-talk recordings. `vadSpeechPadMs` optionally overrides the padding kept around speech. Off by default; implemented in all three native shims. Contributed by @Ranjan-Bhagat
* Segment timestamps keep referring to the original recording; speech-free audio returns an empty transcript; a VAD model path that cannot be opened fails the request with `failed to open VAD model …` instead of a generic error
* Composes with `keepModelLoaded`: whisper.cpp keeps VAD state on the model context and only resets it when VAD runs again, so a parked model that has run VAD is only reused by requests with the same VAD model. Without that guard, a non-VAD request on such a context got its timestamps remapped through the previous request's speech map, and a request with a different VAD model silently used the first one
* Fixed `keepModelLoaded` / `releaseModel` being silently ignored on **macOS**: the 2.6.0 resident-model support never reached the macOS shim, so macOS callers still reloaded the model on every request and live sessions never borrowed a parked model. The macOS shim now matches the iOS one
* Verified on host builds of all three native shims (21 scenarios each: VAD, resident model, live sessions borrowing a VAD-used model, concurrent requests) with zero leaked bytes under `leaks --atExit`, plus an end-to-end run of the macOS example app through the public Dart API

## 2.6.0

* Opt-in resident model between transcriptions ([#26](https://github.com/sk3llo/whisper_ggml/issues/26)): pass `keepModelLoaded: true` to `transcribe` (controller and low-level API) and the loaded `whisper_context` is parked in the native layer instead of freed, so the next request with the same model file skips the multi-second load — the difference between usable and not for push-to-talk dictation. Free it with the new `releaseModel()` (controller and `Whisper`), or by transcribing once more with the flag off. Implemented on all five platforms (the Android/Windows/Linux shim and the iOS/macOS shim)
* Warm requests are guaranteed independent: a reused context force-clears whisper's rolling text history (`no_context`) before decoding, so a warm transcription is byte-identical to a cold one and one request's output can never condition (or leak a hallucination into) the next. `initialPrompt` still applies per request
* The cache uses checkout semantics — the parked context is *taken* while in use and parked again afterwards — so the lock is never held during a decode and concurrent transcriptions keep running in parallel, each on its own context, exactly as before. Error paths (bad WAV, failed inference) park the model too: a bad recording doesn't cost the next request a reload
* Live sessions join the same scheme: `transcribeLive` / `startWhisperLiveSession` accept `keepModelLoaded`, which parks the session's model on `stop()` so session-per-utterance callers skip the per-session load too. A session also *borrows* an already-parked model automatically when the path matches — and always returns it on stop, so a one-shot caller that parked a model never silently loses it to a live session. Cross-session independence needs nothing extra: every stream decode already runs with `no_context`
* Verified on a host build of the native layer: warm requests skip the load with byte-identical output, the parked model survives failed requests, `releaseModel` frees it (and is a safe no-op when nothing is parked), and 3 rounds of concurrent transcriptions pass `leaks --atExit` with zero leaked bytes

## 2.5.0

* Live transcription now works with locally provided model files ([#25](https://github.com/sk3llo/whisper_ggml/issues/25)): `WhisperController.transcribeLive` accepts `modelPath` as an alternative to `model`, and `startWhisperLiveSession` is now part of the public API — it takes a `modelPath` and leaves audio delivery to the caller via `WhisperLiveSession.feed`
* Raised the declared SDK floor to what the package already required in practice: `sdk: '>=3.7.0 <4.0.0'` and `flutter: '>=3.29.0'`. Since 2.4.0, `ffi ^2.1.4` has needed Dart 3.7, but the stale `>=3.1.0` constraint made `pub get` fail with a version-solving error on older SDKs instead of a clear SDK-requirement message. Verified on the floor (Flutter 3.29.3 / Dart 3.7.2) and on current stable (3.44.8)

## 2.4.0

* Added transcription progress reporting ([#6](https://github.com/sk3llo/whisper_ggml/issues/6)): `transcribe` (controller and low-level API) takes an optional `onProgress` callback invoked with whisper.cpp's inference progress as a 0–100 percentage (coarse steps). Implemented via a `NativeCallable.listener` handed to `whisper_full_params.progress_callback`, so events arrive on the calling isolate without blocking inference

## 2.3.0

* `WhisperController.transcribe` now exposes `withSegments` and `splitOnWord` ([#14](https://github.com/sk3llo/whisper_ggml/issues/14)): pass `withSegments: true` to get per-segment timestamps in `result.transcription.segments` (`fromTs`/`toTs` as `Duration`), and add `splitOnWord: true` for one segment per word. Previously segments were only reachable through the low-level `Whisper.transcribe` API
* The `diarize` parameter now actually does something ([#13](https://github.com/sk3llo/whisper_ggml/issues/13)): it enables whisper.cpp's tinydiarize speaker-turn detection. Use the new `WhisperModel.smallEnTdrz` model (English only) together with `diarize: true` and `withSegments: true` — segments after which the speaker changes carry `speakerTurnNext == true`. With regular (non-tdrz) models the flag remains a no-op, as it silently was since 1.7.0

## 2.2.0

* Added **Linux support** (x64): the vendored whisper.cpp v1.9.1 builds into `libwhisper_ggml.so` through the standard Flutter Linux CMake toolchain — both one-shot (`transcribe`) and live (`transcribeLive`) transcription work
* Removed the stale prebuilt `libggml*.so` binaries from `linux/` — leftovers that never constituted a working implementation (no whisper code, wrong bundling variable) and only inflated the package
* Like Windows, Linux x64 targets AVX2 by default (`-DWHISPER_GGML_AVX2=OFF` for baseline SSE2) and uses an `ffmpeg` executable from `PATH` for non-WAV input
* Example app: added the Linux runner; the Record button captures 16 kHz WAV directly on Linux
* Fixed a native crash (SIGSEGV) on **all platforms** when the model file is missing or corrupt: `transcribe` called `whisper_full` with a null context instead of returning an error response (found by the new Linux test suite)
* Fixed a native memory leak on all platforms: error paths in `transcribe` (unreadable/wrong-format WAV, failed inference) returned without freeing the loaded model — ~150 MB leaked per failed call with the `base` model

## 2.1.0

* Added **Windows support** (x64): the vendored whisper.cpp v1.9.1 now also builds into `whisper_ggml.dll` through the standard Flutter Windows CMake toolchain — both one-shot (`transcribe`) and live (`transcribeLive`) transcription work
* Windows builds target AVX2 by default (matching upstream whisper.cpp's standard x64 binaries); pass `-DWHISPER_GGML_AVX2=OFF` to the plugin CMake for a baseline SSE2 build
* Audio conversion on Windows uses an `ffmpeg` executable from `PATH` when available (ffmpeg_kit has no Windows implementation); without it, input must already be 16 kHz mono WAV
* Native inference stays optimized (`/O2`) in Windows debug builds, matching the iOS/macOS behaviour
* Example app: added the Windows runner; the Record button captures 16 kHz WAV directly on Windows so no ffmpeg is needed

## 2.0.0

* Upgraded the vendored whisper.cpp from a 2023-era snapshot to **v1.9.1** — roughly **15× faster** transcription (an 11-second clip takes ~0.4 s with the `base` model on Apple Silicon), with Accelerate enabled on iOS/macOS
* The model-loading code that crashed on some physical iPhones was rewritten upstream ([#22](https://github.com/sk3llo/whisper_ggml/issues/22)); verified working on the iOS simulator
* Removed the `-march=armv8.2-a+fp16` Android compile flags that caused SIGILL crashes on armv8.0 devices ([#15](https://github.com/sk3llo/whisper_ggml/issues/15))
* Native code now compiles with `-O3` in debug builds on iOS/macOS, so development-time transcription is no longer unusably slow
* Rewrote the README
* Note: while the Dart API is unchanged, the native engine swap is significant — hence the major version bump

## 1.9.2

* Removed the `windows` and `linux` platform declarations — neither has a native whisper implementation, and pub.dev advertised support that failed at runtime. Unsupported platforms now throw a clear `UnsupportedError` ([#20](https://github.com/sk3llo/whisper_ggml/issues/20))
* Ship consumer ProGuard rules so Android release builds no longer strip the bundled ffmpeg-kit classes, which broke plugin registration and surfaced as `channel-error` on unrelated plugins like path_provider ([#16](https://github.com/sk3llo/whisper_ggml/issues/16))

## 1.9.1

* Fixed a native crash (SIGABRT) when whisper emits text containing invalid UTF-8 — e.g. a token boundary splitting a multi-byte character, common with non-English audio. Invalid bytes are now replaced with U+FFFD instead of aborting the app ([#21](https://github.com/sk3llo/whisper_ggml/issues/21))

## 1.9.0

* Added live (streaming) transcription: `WhisperController.transcribeLive` takes a stream of 16 kHz mono PCM16 audio and returns a `WhisperLiveSession` that emits progressively refined partial transcripts while the user speaks; `stop()` returns the final text
* Live sessions load the model once and keep it in memory (new native `stream_start` / `stream_feed` / `stream_stop` API on Android, iOS, and macOS); inference runs on a dedicated isolate and never blocks the UI
* Adaptive energy gate keeps silence — digital or room tone — away from the decoder, preventing `[BLANK_AUDIO]` markers and hallucinated repetition; tunable per session via `gateRmsMin`, `gateVoiceRatio`, and `gateNoiseFloorCap`
* Added `suppressNonSpeechTokens` parameter (`whisper_full_params.suppress_non_speech_tokens`) to `TranscribeRequest`, `transcribe`, and `transcribeLive`
* Fixed a native memory leak: FFI response buffers were never freed — one small leak per one-shot transcription, unbounded growth for streaming
* Example app: redesigned UI with dedicated Live and Record microphone buttons and a JFK sample button; live transcripts update on screen while speaking
* Fixed macOS example: added the missing microphone entitlement

## 1.8.0

* Added `initialPrompt` parameter to `TranscribeRequest` and `WhisperController.transcribe`
* Wired `initial_prompt` through to `whisper_full_params.initial_prompt` on Android, iOS, and macOS to bias decoding toward domain-specific vocabulary, names, and punctuation
* Added `noContext` parameter (`whisper_full_params.no_context`, equivalent to Python whisper's `condition_on_previous_text=False`) on Android, iOS, and macOS to disable cross-segment text conditioning — helps against hallucinated repetition on short utterances
* Empty / null prompt and `noContext: false` leave whisper.cpp defaults, so existing callers see no behaviour change
* Removed unused `flutter_riverpod` dependency, which was constraining consumers to riverpod 2.x even though the package never imported it
* Fixed example app crash on macOS when transcribing the bundled jfk.wav (temporary directory did not exist)

## 1.7.0

* Connected `diarize` transcribe parameter to the underlying whisper C++ code
* Added `diarize` parameter to the `transcribe` method

## 1.6.0

* Fixed iOS issues
* Added `auto` language support for iOS
* Fixed `example` project
* Increased NDK version in order to support Google 16 KB requirement

## 1.5.0

* Switched main FFmpeg from **heavy** `ffmpeg_kit_flutter_new: ^1.6.1` to **lightweight** `ffmpeg_kit_flutter_new_min: ^2.1.0`
* Upgraded `recorder` dependency for `example` project from `v5.2.1` to `v6.0.0`
* Updated main code files

## 1.4.0

* Added ability to use "auto" [language detection](https://github.com/ggml-org/whisper.cpp/blob/b175baa665bc35f97a2ca774174f07dfffb84e19/examples/cli/README.md?plain=1#L51)
* Upgraded `pubspec.yaml` dependencies

## 1.3.0

* Upgraded Android bindings to work with Flutter 3.29
* Added new FFmpeg kit dependency

## 1.2.0

* Fixed Android v1 embedding issue by adding override for ffmpeg_kit_flutter_full_gpl 
* Upgraded dependencies 

## 1.1.1

* Cleaned up code

## 1.1.0

* Added support for MacOS

## 1.0.0

* Added support for Android and iOS

