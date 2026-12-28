#!/bin/bash
set -euo pipefail
NAME=${SCREAMSHOT_SIGN_IDENTITY:-"Screamshot Local Signing"}
KEYCHAIN=${SCREAMSHOT_SIGN_KEYCHAIN:-"$HOME/Library/Keychains/login.keychain-db"}
if security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
  echo "signing identity already present: $NAME"
  exit 0
fi
TMP=$(mktemp -d /tmp/screamshot-signing.XXXXXX)
trap 'rm -rf "$TMP"' EXIT
openssl req -x509 -newkey rsa:2048 -nodes -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -days 3650 \
  -subj "/CN=$NAME" \
  -addext "basicConstraints=critical,CA:FALSE" \
  -addext "keyUsage=critical,digitalSignature" \
  -addext "extendedKeyUsage=critical,codeSigning" \
  -addext "subjectKeyIdentifier=hash" 2>/dev/null
openssl pkcs12 -export -legacy -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -out "$TMP/id.p12" \
  -name "$NAME" -passout pass:screamshot-local 2>/dev/null
security import "$TMP/id.p12" -k "$KEYCHAIN" -P screamshot-local -T /usr/bin/codesign -T /usr/bin/security >/dev/null
echo "created signing identity: $NAME (untrusted self-signed certificate; stable TCC anchor)"
