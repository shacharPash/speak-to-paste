#!/bin/bash
#
# Runs the Hebrew/English routing tests. The unit tests always run. The model
# tests run when both models exist; they use clips rendered with macOS `say`
# into a temporary folder (no audio is committed to the repository).
#
# Usage: Scripts/test-he-en.sh [main-model.bin] [detector-model.bin]

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
MAIN_MODEL="${1:-$HOME/Library/Application Support/ru.starmel.OpenSuperWhisper/whisper-models/ggml-ivrit-large-v3-turbo.bin}"
DETECTOR_MODEL="${2:-$HOME/Library/Application Support/io.github.shacharpash.opensuperwhisper-he-en/language-id/ggml-large-v3-turbo-q8_0.bin}"

if pgrep -f "/OpenSuperWhisper HE-EN\.app/Contents/MacOS/" >/dev/null 2>&1; then
  echo "Quit OpenSuperWhisper HE-EN first: the tests launch the app as their host, with the same settings."
  exit 1
fi

FIXTURES="$(mktemp -d "${TMPDIR:-/tmp}/osw-he-en.XXXXXX")"
trap 'rm -rf "$FIXTURES"' EXIT
say -v Carmit --file-format=WAVE --data-format=LEI16@16000 -o "$FIXTURES/hebrew.wav" "תזכיר לי מחר בבוקר לבדוק את הבדיקות"
say -v Samantha --file-format=WAVE --data-format=LEI16@16000 -o "$FIXTURES/english.wav" "Can you take a look at my pull request when you have a minute?"
for f in hebrew english; do
  [ "$(stat -f %z "$FIXTURES/$f.wav")" -gt 8192 ] || { echo "say produced an empty $f.wav"; exit 1; }
done

[ -f libwhisper/build/libwhisper.xcodeproj/project.pbxproj ] || cmake -G Xcode -B libwhisper/build -S libwhisper >/dev/null

TEST_RUNNER_OSW_TEST_MAIN_MODEL="$MAIN_MODEL" \
TEST_RUNNER_OSW_TEST_DETECTOR_MODEL="$DETECTOR_MODEL" \
TEST_RUNNER_OSW_TEST_HEBREW_WAV="$FIXTURES/hebrew.wav" \
TEST_RUNNER_OSW_TEST_ENGLISH_WAV="$FIXTURES/english.wav" \
xcodebuild test \
  -scheme OpenSuperWhisper \
  -destination "platform=macOS,arch=arm64" \
  -derivedDataPath build \
  -clonedSourcePackagesDirPath SourcePackages \
  -skipPackagePluginValidation -skipMacroValidation \
  CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= CODE_SIGN_IDENTITY=- \
  -only-testing:OpenSuperWhisperTests/HebrewEnglishRouterTests \
  -only-testing:OpenSuperWhisperTests/HebrewEnglishModelIntegrationTests
