#!/bin/bash
# Signs an app: scripts/sign.sh Some.app
# macOS ties permissions (camera, calendar, folders…) to an app's signature. Without a certificate, every build looks
# like a new app and macOS asks for all of them again. So the first build makes a certificate that only this Mac knows,
# in a keychain of its own, and every later build uses it. Your own keychains are not touched.
# SHAPESHIFT_SIGN signs with another identity; "-" signs without a certificate.
set -euo pipefail

APP=$1
FOLDER=${SHAPESHIFT_SIGNING:-$HOME/ShapeShift/.signing}
KEYCHAIN=$FOLDER/signing.keychain-db

create() {
  local new password
  mkdir -p "$(dirname "$FOLDER")"
  new=$(mktemp -d "$FOLDER.XXXXXX")
  password=$(uuidgen)
  printf '%s' "$password" > "$new/password"
  cat > "$new/config" <<'CONFIG'
[req]
distinguished_name = name
x509_extensions = use
prompt = no
[name]
CN = ShapeShift Local Signing
[use]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CONFIG
  if /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$new/config" -keyout "$new/key" -out "$new/cert" &&
    /usr/bin/openssl pkcs12 -export -inkey "$new/key" -in "$new/cert" -out "$new/both" -passout "file:$new/password" &&
    security create-keychain -p "$password" "$new/signing.keychain-db" &&
    security set-keychain-settings "$new/signing.keychain-db" &&
    security import "$new/both" -f pkcs12 -k "$new/signing.keychain-db" -P "$password" -T /usr/bin/codesign &&
    security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$new/signing.keychain-db"; then
    rm -f "$new/config" "$new/key" "$new/cert" "$new/both"
    mv "$new" "$FOLDER"
  else
    rm -rf "$new"
    return 1
  fi
}

sign_locally() {
  [[ -d "$FOLDER" ]] || create || return 1
  security unlock-keychain -p "$(cat "$FOLDER/password")" "$KEYCHAIN" || return 1
  local id
  id=$(security find-identity -p codesigning "$KEYCHAIN" | awk '/ShapeShift Local Signing/ { print $2; exit }')
  [[ -n "$id" ]] || return 1
  codesign --force --deep --sign "$id" --keychain "$KEYCHAIN" "$APP"
}

umask 077
if [[ -n "${SHAPESHIFT_SIGN:-}" ]]; then
  codesign --force --deep --sign "$SHAPESHIFT_SIGN" "$APP" 2>/dev/null
elif ! sign_locally >/dev/null 2>&1; then
  echo "Could not use the local signing certificate in $FOLDER. The app works, but macOS may ask for permissions again."
  codesign --force --deep --sign - "$APP" 2>/dev/null
fi
