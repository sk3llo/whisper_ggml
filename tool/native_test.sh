#!/usr/bin/env bash
# Runs test_native/ against the real native library on macOS: builds the
# example app (and with it the plugin), fetches ggml-tiny.bin into a cache,
# checks its SHA-256, then runs `flutter test test_native`.
#   tool/native_test.sh [flutter test arguments]
#
# On Windows: `flutter build windows --debug` in example/, put
# example\build\windows\x64\runner\Debug first on PATH, set
# WHISPER_GGML_MODEL and WHISPER_GGML_WAV, then `flutter test test_native`.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cache="${WHISPER_GGML_TEST_CACHE:-$HOME/Library/Caches/whisper_ggml_test}"
model="$cache/ggml-tiny.bin"
model_sha256=be07e048e1e599ad46341c8d2a135645097a538221678b7acdd1b1919c6e1b21

mkdir -p "$cache"
if ! echo "$model_sha256  $model" | shasum -a 256 -c --status 2>/dev/null; then
  curl -fL --retry 3 -o "$model.download" \
    https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-tiny.bin
  echo "$model_sha256  $model.download" | shasum -a 256 -c --status
  mv "$model.download" "$model"
fi

(cd "$root/example" && flutter build macos --debug)
lib="$(find "$root/example/build/macos/Build/Products/Debug" \
  -path '*whisper_ggml.framework/Versions/A/whisper_ggml' -type f | head -n 1)"
if [ -z "$lib" ]; then
  echo "no whisper_ggml framework binary under example/build" >&2
  exit 1
fi

cd "$root"
WHISPER_GGML_LIB="$lib" WHISPER_GGML_MODEL="$model" \
  WHISPER_GGML_WAV="$root/example/assets/jfk.wav" \
  flutter test test_native "$@"
