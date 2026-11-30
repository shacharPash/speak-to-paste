#!/bin/bash
#
# Builds Speak to Paste, signs it with the free self-signed certificate
# from Scripts/create-signing-cert.sh (SIGN_IDENTITY=- for ad-hoc) and packs a zip
# for a GitHub Release. Local only: never commits, tags, uploads or pushes.
#
# Needs: Xcode (license accepted), Homebrew cmake, rust and libomp (headers).
# Usage: Scripts/build-he-en.sh
# Output: build/he-en/Speak to Paste.app, build/he-en/<zip> and <zip>.sha256
# Prints the signing certificate SHA-256 that the speak-to-paste installer pins.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
APP_NAME="Speak to Paste"
OUT="$ROOT/build/he-en"
ENTITLEMENTS="OpenSuperWhisper/OpenSuperWhisper.entitlements"
LIBOMP="${LIBOMP:-$ROOT/build/libomp-macos14/lib/libomp.dylib}"
MIN_MACOS_MAJOR=14
SIGN_IDENTITY="${SIGN_IDENTITY:-shacharPash Code Signing}"

die() { printf '\nError: %s\n' "$1" >&2; exit 1; }

[ -d "$DEVELOPER_DIR" ] || die "Xcode not found at $DEVELOPER_DIR."
xcodebuild -license check >/dev/null 2>&1 || die "Accept the Xcode license first: sudo xcodebuild -license accept"
command -v cmake >/dev/null || die "cmake is required (brew install cmake)."
command -v cargo >/dev/null || die "cargo is required (brew install rust)."
[ -f /opt/homebrew/opt/libomp/include/omp.h ] || die "libomp headers are required (brew install libomp)."
[ -f libwhisper/whisper.cpp/CMakeLists.txt ] || die "Run: git submodule update --init --recursive"
if [ "$SIGN_IDENTITY" != "-" ]; then
  security find-certificate -c "$SIGN_IDENTITY" >/dev/null 2>&1 \
    || die "Signing certificate '$SIGN_IDENTITY' not found. Run Scripts/create-signing-cert.sh once, or set SIGN_IDENTITY=- for an ad-hoc build."
fi

echo "==> libwhisper"
cmake -G Xcode -B libwhisper/build -S libwhisper >/dev/null

echo "==> autocorrect"
mkdir -p build
RUSTFLAGS="--remap-path-prefix=$HOME/.cargo=/cargo --remap-path-prefix=$HOME/.rustup=/rustup --remap-path-prefix=$ROOT=/src" \
  cargo build -q -p autocorrect-swift --release --target aarch64-apple-darwin --manifest-path=asian-autocorrect/Cargo.toml
cp asian-autocorrect/target/aarch64-apple-darwin/release/libautocorrect_swift.dylib build/libautocorrect_swift.dylib
install_name_tool -id "@rpath/libautocorrect_swift.dylib" build/libautocorrect_swift.dylib
codesign --force --sign - build/libautocorrect_swift.dylib

echo "==> libomp (macOS $MIN_MACOS_MAJOR and newer)"
[ -f "$LIBOMP" ] || Scripts/build-libomp.sh
cp "$LIBOMP" build/libomp.dylib
chmod u+w build/libomp.dylib
install_name_tool -id "@rpath/libomp.dylib" build/libomp.dylib
codesign --force --sign - build/libomp.dylib

echo "==> app (Release)"
xcodebuild \
  -scheme OpenSuperWhisper \
  -configuration Release \
  -destination "platform=macOS,arch=arm64" \
  -derivedDataPath build \
  -clonedSourcePackagesDirPath SourcePackages \
  -skipPackagePluginValidation -skipMacroValidation \
  -quiet \
  CODE_SIGN_STYLE=Manual \
  DEVELOPMENT_TEAM= \
  CODE_SIGN_IDENTITY=- \
  CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
  CLANG_ENABLE_CODE_COVERAGE=NO CLANG_COVERAGE_MAPPING=NO \
  build

BUILT="build/Build/Products/Release/OpenSuperWhisper.app"
[ -d "$BUILT" ] || die "Build output not found at $BUILT."

rm -rf "$OUT"
mkdir -p "$OUT"
APP="$OUT/$APP_NAME.app"
ditto "$BUILT" "$APP"
cp LICENSE NOTICE THIRD_PARTY_LICENSES.md "$APP/Contents/Resources/"
/usr/libexec/PlistBuddy -c "Set :CFBundleName $APP_NAME" "$APP/Contents/Info.plist"
strip -S -x "$APP/Contents/MacOS/OpenSuperWhisper"
codesign --force --deep --timestamp=none --sign "$SIGN_IDENTITY" --entitlements "$ENTITLEMENTS" "$APP"
codesign --verify --deep --strict "$APP" || die "Signature check failed."
for bin in "$APP/Contents/MacOS/OpenSuperWhisper" "$APP"/Contents/Frameworks/*.dylib; do
  minos="$(vtool -show-build "$bin" | awk '/minos/ {print $2; exit}')"
  [ "${minos%%.*}" -le "$MIN_MACOS_MAJOR" ] || die "$(basename "$bin") needs macOS $minos, above the $MIN_MACOS_MAJOR.0 target."
done

if grep -rlaF "$HOME" "$APP" >&2; then die "The files above contain the path of your home folder."; fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
ZIP="Speak-to-Paste-$VERSION-macos-arm64.zip"
ditto -c -k --norsrc --noextattr --keepParent "$APP" "$OUT/$ZIP"
(cd "$OUT" && shasum -a 256 "$ZIP" > "$ZIP.sha256")

echo
CERT_SHA256="ad-hoc, no certificate"
if [ "$SIGN_IDENTITY" != "-" ]; then
  codesign -d --extract-certificates="$OUT/.cert" "$APP" >/dev/null 2>&1
  CERT_SHA256="$(shasum -a 256 "$OUT/.cert0" | cut -d' ' -f1)"
  rm -f "$OUT"/.cert*
fi
echo "Built $APP (version $VERSION, signed by: $SIGN_IDENTITY)"
echo "Zip:    $OUT/$ZIP"
echo "sha256: $(cut -d' ' -f1 "$OUT/$ZIP.sha256")"
echo "Signing certificate sha256: $CERT_SHA256"
echo "Nothing was committed, tagged, uploaded or pushed."
