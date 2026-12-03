#!/bin/bash
#
# Pins the release that Scripts/build-he-en.sh built into the installer: APP_VERSION and APP_ZIP_SHA256 in
# ../install.sh. Refuses an app signed ad hoc or with another certificate than the one install.sh pins (with a
# new certificate every Mac loses the Microphone and Accessibility permissions; set NEW_SIGNING_CERTIFICATE=1
# when that is the intent). Once install.sh with the new APP_VERSION is on main, every app that checks for
# updates offers it, so publish the release zip first and push install.sh last.
# Local only: never commits, tags, uploads or pushes.
#
# Usage: Scripts/pin-release.sh

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
INSTALL="$ROOT/../install.sh"
OUT="$ROOT/build/he-en"
APP="$OUT/Speak to Paste.app"

die()     { printf '\nError: %s\n' "$1" >&2; exit 1; }
setting() { sed -n "s/^$1=\"\([^\"]*\)\"\$/\1/p" "$INSTALL"; }

[ -d "$APP" ] || die "No build at $APP. Run Scripts/build-he-en.sh first."
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
ZIP="$OUT/Speak-to-Paste-$VERSION-macos-arm64.zip"
[ -f "$ZIP" ] || die "No release zip at $ZIP."

CERTS="$(mktemp -d "${TMPDIR:-/tmp}/speak-to-paste-pin.XXXXXX")"
trap 'rm -rf "$CERTS"' EXIT
codesign -d --extract-certificates="$CERTS/cert" "$APP" >/dev/null 2>&1 || true
[ -f "$CERTS/cert0" ] || die "$APP is signed ad hoc. A release is signed with the certificate (see Scripts/create-signing-cert.sh)."
CERT_SHA256="$(shasum -a 256 "$CERTS/cert0" | cut -d' ' -f1)"
PINNED_CERT="$(setting APP_CERT_SHA256)"
if [ "$CERT_SHA256" != "$PINNED_CERT" ] && [ "${NEW_SIGNING_CERTIFICATE:-}" != "1" ]; then
  die "$APP is signed with another certificate (sha256 $CERT_SHA256) than install.sh pins ($PINNED_CERT).
Every Mac would ask for the permissions again. Sign with the pinned one, or set NEW_SIGNING_CERTIFICATE=1."
fi

ZIP_SHA256="$(shasum -a 256 "$ZIP" | cut -d' ' -f1)"
sed -i '' -e "s/^APP_VERSION=\".*\"\$/APP_VERSION=\"$VERSION\"/" \
          -e "s/^APP_ZIP_SHA256=\".*\"\$/APP_ZIP_SHA256=\"$ZIP_SHA256\"/" \
          -e "s/^APP_CERT_SHA256=\".*\"\$/APP_CERT_SHA256=\"$CERT_SHA256\"/" "$INSTALL"
[ "$(setting APP_VERSION)" = "$VERSION" ] && [ "$(setting APP_ZIP_SHA256)" = "$ZIP_SHA256" ] \
  || die "Could not pin the release in install.sh."

echo "Pinned Speak to Paste $VERSION in install.sh:"
echo "  zip     $ZIP"
echo "  sha256  $ZIP_SHA256"
echo "  cert    $CERT_SHA256"
echo "Next: publish the zip as release $VERSION, then commit and push install.sh."
echo "Nothing was committed, tagged, uploaded or pushed."
