# Runs test_native/ against the real native library on Windows: builds the
# example app in debug, fetches ggml-tiny.bin into a cache, checks its
# SHA-256, then runs `flutter test test_native` with the built DLL first on
# PATH. Keep the debug build: its C runtime turns allocator mistakes into
# crashes that a release build survives.
#   powershell -ExecutionPolicy Bypass -File tool\native_test.ps1 [flutter test arguments]

$root = Split-Path -Parent $PSScriptRoot
$cache = if ($env:WHISPER_GGML_TEST_CACHE) { $env:WHISPER_GGML_TEST_CACHE } else { Join-Path $env:LOCALAPPDATA 'whisper_ggml_test' }
$model = Join-Path $cache 'ggml-tiny.bin'
$modelSha256 = 'be07e048e1e599ad46341c8d2a135645097a538221678b7acdd1b1919c6e1b21'

function Test-Model([string] $path) {
  (Test-Path $path) -and (Get-FileHash $path -Algorithm SHA256).Hash.ToLower() -eq $modelSha256
}

New-Item -ItemType Directory -Force $cache | Out-Null
if (-not (Test-Model $model)) {
  # Windows PowerShell's progress bar slows the download down several times.
  $ProgressPreference = 'SilentlyContinue'
  Invoke-WebRequest -UseBasicParsing -OutFile "$model.download" `
    -Uri 'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-tiny.bin'
  if (-not (Test-Model "$model.download")) { throw 'ggml-tiny.bin failed its SHA-256 check' }
  Move-Item -Force "$model.download" $model
}

Push-Location (Join-Path $root 'example')
flutter build windows --debug
$built = $LASTEXITCODE
Pop-Location
if ($built -ne 0) { exit $built }

$env:PATH = (Join-Path $root 'example\build\windows\x64\runner\Debug') + ';' + $env:PATH
$env:WHISPER_GGML_MODEL = $model
$env:WHISPER_GGML_WAV = Join-Path $root 'example\assets\jfk.wav'
Push-Location $root
flutter test test_native @args
$tested = $LASTEXITCODE
Pop-Location
exit $tested
