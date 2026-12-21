#!/bin/bash
#
# Runs the Hebrew/English routing tests and the update policy tests. The unit tests always run. The model
# tests run when both models exist; they use clips rendered with macOS `say`
# into a temporary folder (no audio is committed to the repository).
#
# The test host is signed with the release certificate (SIGN_IDENTITY, - for
# ad hoc), so permission entries that macOS records during a run match the app.
#
# Usage: Scripts/test-he-en.sh [main-model.bin] [detector-model.bin]

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
MAIN_MODEL="${1:-$HOME/Library/Application Support/ru.starmel.OpenSuperWhisper/whisper-models/ggml-ivrit-large-v3-turbo.bin}"
DETECTOR_MODEL="${2:-$HOME/Library/Application Support/io.github.shacharpash.opensuperwhisper-he-en/language-id/ggml-large-v3-turbo-q8_0.bin}"
SIGN_IDENTITY="${SIGN_IDENTITY:-shacharPash Code Signing}"

if pgrep -f "/(Speak to Paste|OpenSuperWhisper HE-EN)\.app/Contents/MacOS/" >/dev/null 2>&1; then
  echo "Quit Speak to Paste first: the tests launch the app as their host, with the same settings."
  exit 1
fi

FIXTURES="$(mktemp -d "${TMPDIR:-/tmp}/osw-he-en.XXXXXX")"
trap 'rm -rf "$FIXTURES"' EXIT
HEBREW_WAV=""
ENGLISH_WAV=""
if [ -f "$MAIN_MODEL" ] && [ -f "$DETECTOR_MODEL" ]; then
  HEBREW_WAV="$FIXTURES/hebrew.wav"
  ENGLISH_WAV="$FIXTURES/english.wav"
  say -v Carmit --file-format=WAVE --data-format=LEI16@16000 -o "$HEBREW_WAV" "תזכיר לי מחר בבוקר לבדוק את הבדיקות"
  say -v Samantha --file-format=WAVE --data-format=LEI16@16000 -o "$ENGLISH_WAV" "Can you take a look at my pull request when you have a minute?"
  for f in "$HEBREW_WAV" "$ENGLISH_WAV"; do
    [ "$(stat -f %z "$f")" -gt 8192 ] || { echo "say produced an empty $(basename "$f")"; exit 1; }
  done
fi

[ -f libwhisper/build/libwhisper.xcodeproj/project.pbxproj ] || cmake -G Xcode -B libwhisper/build -S libwhisper >/dev/null

COMMON=(
  -scheme OpenSuperWhisper
  -destination "platform=macOS,arch=arm64"
  -derivedDataPath build
  -clonedSourcePackagesDirPath SourcePackages
  -skipPackagePluginValidation -skipMacroValidation
)

xcodebuild build-for-testing "${COMMON[@]}" CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= CODE_SIGN_IDENTITY=-

if [ "$SIGN_IDENTITY" != "-" ]; then
  codesign --force --deep --timestamp=none --preserve-metadata=entitlements --sign "$SIGN_IDENTITY" \
    build/Build/Products/Debug/OpenSuperWhisper.app
fi

TEST_RUNNER_OSW_TEST_MAIN_MODEL="$MAIN_MODEL" \
TEST_RUNNER_OSW_TEST_DETECTOR_MODEL="$DETECTOR_MODEL" \
TEST_RUNNER_OSW_TEST_HEBREW_WAV="$HEBREW_WAV" \
TEST_RUNNER_OSW_TEST_ENGLISH_WAV="$ENGLISH_WAV" \
xcodebuild test-without-building "${COMMON[@]}" \
  -only-testing:OpenSuperWhisperTests/HebrewEnglishRouterTests \
  -only-testing:OpenSuperWhisperTests/HebrewEnglishModelIntegrationTests \
  -only-testing:OpenSuperWhisperTests/TranscriptionRouteTests \
  -only-testing:OpenSuperWhisperTests/RecordingRouteStoreTests \
  -only-testing:OpenSuperWhisperTests/UpdatePolicyTests \
  -only-testing:OpenSuperWhisperTests/ClipboardBehaviorTests \
  -only-testing:OpenSuperWhisperTests/AudioAndMicrophoneTests
