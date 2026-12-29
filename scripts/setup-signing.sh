#!/bin/zsh
# Creates a stable, self-signed code-signing identity named "Almost Local Signing"
# in a dedicated keychain so macOS TCC keeps granted permissions (Accessibility,
# Input Monitoring, Screen Recording) across rebuilds instead of invalidating them
# when the binary hash changes.
set -euo pipefail

IDENTITY="Almost Local Signing"
KC="$HOME/Library/Keychains/almost-signing.keychain-db"
KCPASS="almost-signing"

identity_can_sign() {
    local probe signed=1
    security unlock-keychain -p "$KCPASS" "$KC" 2>/dev/null || true
    probe="$(mktemp)"
    cp /bin/echo "$probe"
    /usr/bin/codesign --force --strip-disallowed-xattrs --sign "$IDENTITY" "$probe" >/dev/null 2>&1 && signed=0
    rm -f "$probe"
    return $signed
}

if identity_can_sign; then
    echo "✓ Signing identity '$IDENTITY' already installed."
    exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

openssl req -x509 -newkey rsa:2048 -keyout "$WORK/key.pem" -out "$WORK/cert.pem" -days 3650 -nodes \
    -subj "/CN=$IDENTITY/O=Almost" \
    -addext "keyUsage=critical,digitalSignature" \
    -addext "extendedKeyUsage=critical,codeSigning" \
    -addext "basicConstraints=critical,CA:false" 2>/dev/null

openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
    -out "$WORK/id.p12" -passout pass:"$KCPASS" -name "$IDENTITY" \
    -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 || {
    echo "✗ openssl pkcs12 could not export the identity." >&2
    exit 1
}

security delete-keychain "$KC" 2>/dev/null || true
security create-keychain -p "$KCPASS" "$KC"
security set-keychain-settings "$KC"
security unlock-keychain -p "$KCPASS" "$KC"
security import "$WORK/id.p12" -k "$KC" -P "$KCPASS" -T /usr/bin/codesign
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KCPASS" "$KC" >/dev/null 2>&1
EXISTING=$(security list-keychains -d user | sed 's/"//g' | xargs)
security list-keychains -d user -s "$KC" ${=EXISTING}

identity_can_sign || {
    echo "✗ Identity imported but codesign cannot sign with it." >&2
    exit 1
}
echo "✓ Created stable signing identity '$IDENTITY'."
