#!/usr/bin/env bash
# Creates a stable local code-signing identity so Calendar TCC survives rebuilds.
# Ad-hoc (codesign -s -) binds TCC to CDHash; every rebuild gets a new hash and re-prompts.
set -euo pipefail

CERT_NAME="${1:-DayCue Local Signing}"
KEYCHAIN="${HOME}/Library/Keychains/login.keychain-db"

if security find-identity -v -p codesigning 2>/dev/null | grep -F "\"${CERT_NAME}\"" >/dev/null; then
  echo "${CERT_NAME}"
  exit 0
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

openssl req -x509 -newkey rsa:2048 -sha256 -days 3650 -nodes \
  -keyout "${TMP}/key.pem" \
  -out "${TMP}/cert.pem" \
  -subj "/CN=${CERT_NAME}/O=DayCue/C=US" \
  -addext "extendedKeyUsage=codeSigning" \
  -addext "keyUsage=digitalSignature" \
  >/dev/null 2>&1

openssl pkcs12 -export \
  -out "${TMP}/cert.p12" \
  -inkey "${TMP}/key.pem" \
  -in "${TMP}/cert.pem" \
  -name "${CERT_NAME}" \
  -passout pass:daycue \
  >/dev/null 2>&1

security import "${TMP}/cert.p12" \
  -k "${KEYCHAIN}" \
  -P daycue \
  -A \
  -T /usr/bin/codesign \
  -T /usr/bin/security \
  >/dev/null 2>&1 || true

# Prefer non-interactive codesign use of this key when possible.
security set-key-partition-list \
  -S apple-tool:,apple:,codesign: \
  -s \
  -k "" \
  "${KEYCHAIN}" >/dev/null 2>&1 || true

if ! security find-identity -v -p codesigning 2>/dev/null | grep -F "\"${CERT_NAME}\"" >/dev/null; then
  echo "Failed to create signing identity: ${CERT_NAME}" >&2
  exit 1
fi

echo "${CERT_NAME}"
