# Native tests

`flutter test` runs the unit tests in `test/`, which never load the native
library. The tests here do: batch transcription, language detection, live
sessions, a missing model, the one-session rule and long pauses, against a
real build of the plugin. Run them on macOS and Windows before every release.

- macOS: `tool/native_test.sh`
- Windows: `powershell -ExecutionPolicy Bypass -File tool\native_test.ps1`

Each script builds the example app (and with it the plugin), downloads
`ggml-tiny.bin` once into a cache, checks it against its SHA-256 and runs
`flutter test test_native`. Arguments are passed on to `flutter test`, for
example `--plain-name pause`. Set `WHISPER_GGML_TEST_CACHE` to keep the
model somewhere other than the default cache folder.

The tests run headless: on macOS the script loads the built framework into
the test process, on Windows it puts the built DLL first on `PATH`. The
Windows script tests the debug build on purpose, because its C runtime turns
allocator mistakes into crashes that a release build survives.

Audio conversion is not covered here: it needs FFmpegKit, which only runs
inside an app.

On Flutter 3.47, `flutter build macos` raises the example's macOS deployment
target to 12.0, and `pub get` adds an `analyzer` block to both
`analysis_options.yaml` files. Revert those before committing.
