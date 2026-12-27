#!/bin/bash
# Creates a signing certificate for Undertone, once. macOS ties permissions to an app's signature, so builds signed with
# the same certificate keep Accessibility and the microphone. It proves nothing to Gatekeeper; that takes a Developer ID.
# The private key stays in its own keychain on this Mac, and that keychain's password in the login keychain.
set -euo pipefail
umask 077
KEYS="$HOME/Library/Application Support/Undertone Signing"
KEYCHAIN="$KEYS/signing.keychain-db"
if [ -e "$KEYCHAIN" ]; then echo "There is a key already: $KEYCHAIN"; exit 0; fi
mkdir -p "$KEYS"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
cat > "$WORK/cert.cnf" <<'EOF'
[req]
distinguished_name = name
x509_extensions = usage
prompt = no
[name]
CN = Undertone
[usage]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF
/usr/bin/openssl rand -hex 32 | tr -d '\n' > "$WORK/password"
/usr/bin/openssl req -x509 -newkey rsa:3072 -sha256 -days 7300 -nodes -config "$WORK/cert.cnf" -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -name Undertone -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -out "$WORK/key.p12" -passout "file:$WORK/password"
PASSWORD=$(cat "$WORK/password")
# Read from standard input, so that the password never shows up in the list of running programs.
/usr/bin/security -i > /dev/null <<EOF
create-keychain -p $PASSWORD "$KEYCHAIN"
set-keychain-settings "$KEYCHAIN"
unlock-keychain -p $PASSWORD "$KEYCHAIN"
import "$WORK/key.p12" -k "$KEYCHAIN" -P $PASSWORD -T /usr/bin/codesign
set-key-partition-list -S apple-tool:,apple:,codesign: -s -k $PASSWORD "$KEYCHAIN"
add-generic-password -U -a signing -s "Undertone Signing" -w $PASSWORD -T /usr/bin/security
EOF
echo "Created $KEYCHAIN"
echo "Back it up. Without it, the next update has to ask for permissions again."
