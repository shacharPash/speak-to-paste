#!/bin/bash
#
# Writes THIRD_PARTY_LICENSES.md with the full license texts of the components
# bundled in the app. Needs the submodules, the resolved Swift packages
# (SourcePackages) and the libomp source from Scripts/build-libomp.sh.
#
# Usage: Scripts/make-third-party-licenses.sh

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
OUT="THIRD_PARTY_LICENSES.md"

license_file() {
  local dir="$1" name
  name="$(ls "$dir" 2>/dev/null | grep -iE '^licen[cs]e' | head -1 || true)"
  [ -n "$name" ] || { echo "No license file in $dir" >&2; exit 1; }
  printf '%s/%s' "$dir" "$name"
}

section() {
  local title="$1" url="$2" file="$3"
  [ -f "$file" ] || { echo "Missing $file" >&2; exit 1; }
  printf '\n## %s\n\nSource: %s\n\n```text\n' "$title" "$url"
  cat "$file"
  printf '\n```\n'
}

{
  printf '# Third-party licenses\n\n'
  printf 'OpenSuperWhisper HE-EN bundles the components below. Each one is used under its own license, reproduced in full.\n'
  section "whisper.cpp and ggml" "https://github.com/ggml-org/whisper.cpp" libwhisper/whisper.cpp/LICENSE
  section "LLVM OpenMP runtime (libomp)" "https://github.com/llvm/llvm-project" build/llvm-project/openmp/LICENSE.TXT
  section "AutoCorrect" "https://github.com/huacnlee/autocorrect" asian-autocorrect/LICENSE
  section "FluidAudio" "https://github.com/FluidInference/FluidAudio" "$(license_file SourcePackages/checkouts/FluidAudio)"
  section "GRDB.swift" "https://github.com/groue/GRDB.swift" "$(license_file SourcePackages/checkouts/GRDB.swift)"
  section "KeyboardShortcuts" "https://github.com/sindresorhus/KeyboardShortcuts" "$(license_file SourcePackages/checkouts/KeyboardShortcuts)"
  section "Swift Collections" "https://github.com/apple/swift-collections" "$(license_file SourcePackages/checkouts/swift-collections)"
  section "swift-jinja" "https://github.com/huggingface/swift-jinja" "$(license_file SourcePackages/checkouts/swift-jinja)"
  section "swift-transformers" "https://github.com/huggingface/swift-transformers" "$(license_file SourcePackages/checkouts/swift-transformers)"
} > "$OUT"

echo "Wrote $OUT"
