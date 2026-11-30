#!/bin/bash
#
# Creates a free self-signed code signing certificate in the login keychain.
# Builds signed with it keep the same identity, so macOS keeps the app's
# Microphone and Accessibility permissions across updates (an ad-hoc signature
# changes with every build). Run once on the signing Mac, and keep a backup of
# the identity: builds signed with another certificate lose the permissions.
# The default certificate is shared by several apps. Where it already exists, restore
# it from the backup instead of creating a new one under the same name.
#
# Usage: Scripts/create-signing-cert.sh ["certificate name"]
# Prints the certificate's SHA-256, which the speak-to-paste installer pins.

set -euo pipefail

NAME="${1:-shacharPash Code Signing}"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"
DAYS=7300
OPENSSL=/usr/bin/openssl

die() { printf '\nError: %s\n' "$1" >&2; exit 1; }

if security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
  echo "Certificate '$NAME' is already in the login keychain."
else
  WORK="$(mktemp -d)"
  trap 'rm -rf "$WORK"' EXIT
  umask 077
  cat > "$WORK/cert.cnf" <<EOF
[req]
distinguished_name = dn
prompt = no
x509_extensions = ext
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
EOF
  "$OPENSSL" req -x509 -newkey rsa:3072 -nodes -sha256 -days "$DAYS" -config "$WORK/cert.cnf" \
    -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null || die "Could not create the certificate."
  P12_PASS="$("$OPENSSL" rand -hex 24)"
  export P12_PASS
  "$OPENSSL" pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -name "$NAME" \
    -passout env:P12_PASS -out "$WORK/identity.p12" || die "Could not package the certificate."
  security import "$WORK/identity.p12" -k "$KEYCHAIN" -f pkcs12 -P "$P12_PASS" -T /usr/bin/codesign >/dev/null \
    || die "Could not import the certificate into the login keychain."
  echo "Created '$NAME' in the login keychain (valid for $DAYS days)."
fi

KEY_LABEL="Imported Private Key"
partition_ok() {
  security dump-keychain -a "$KEYCHAIN" 2>/dev/null \
    | awk -v label="0x00000001 <blob>=\"$KEY_LABEL\"" 'BEGIN {RS="keychain: "} index($0, label) && /description: apple-tool:, ?apple:/ {found=1} END {exit !found}'
}
if ! partition_ok; then
  KEYS="$(security dump-keychain "$KEYCHAIN" 2>/dev/null | grep -c "0x00000001 <blob>=\"$KEY_LABEL\"" || true)"
  [ "$KEYS" = "1" ] || die "Expected one key labeled '$KEY_LABEL' in the login keychain, found $KEYS. Set its partition list by hand."
  echo "Letting codesign use the key without asking. Enter your login keychain password when asked."
  security set-key-partition-list -S apple-tool:,apple: -s -t private -l "$KEY_LABEL" "$KEYCHAIN" \
    || die "Could not update the key's partition list."
fi
partition_ok || die "The key's partition list was not updated."
echo "codesign can sign with '$NAME' without prompting."

security find-certificate -c "$NAME" -Z "$KEYCHAIN" | awk '/SHA-256 hash:/ {print "SHA-256: " $3}'
