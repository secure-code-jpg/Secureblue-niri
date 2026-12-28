#!/usr/bin/env bash
# Write the public Secure Boot db cert and the PCR public key the seal
# Containerfiles copy into the image. Private keys stay out of git.
#
# CI must pass UKI_DB_KEY, UKI_DB_CRT, and UKI_PCR_KEY so the db key stays
# stable across builds. UKI_KEYS_GENERATE=1 is only for a first local keypair.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
db="${here}/keys/db"
pcr="${here}/keys/PCR"
mkdir -p "${db}" "${pcr}"

if [[ -n "${UKI_DB_KEY:-}" && -n "${UKI_DB_CRT:-}" && -n "${UKI_PCR_KEY:-}" ]]; then
  printf '%s\n' "${UKI_DB_KEY}" >"${db}/db.key"
  printf '%s\n' "${UKI_DB_CRT}" >"${db}/db.pem"
  printf '%s\n' "${UKI_PCR_KEY}" >"${pcr}/PCR.key"
elif [[ "${UKI_KEYS_GENERATE:-}" == "1" ]]; then
  openssl req -new -x509 -newkey rsa:3072 -nodes \
    -subj "/CN=niri-main-hardened UKI db/" \
    -days 3650 \
    -keyout "${db}/db.key" \
    -out "${db}/db.pem"
  openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:3072 -out "${pcr}/PCR.key"
else
  echo "Missing UKI_DB_KEY, UKI_DB_CRT, or UKI_PCR_KEY." >&2
  echo "Refusing to mint a new Secure Boot key inside CI." >&2
  echo "For a first local keypair only: UKI_KEYS_GENERATE=1 $0" >&2
  exit 1
fi

openssl x509 -in "${db}/db.pem" -outform DER -out "${db}/db.der"
openssl pkey -in "${pcr}/PCR.key" -pubout -out "${pcr}/PCR.pem"
chmod 600 "${db}/db.key" "${pcr}/PCR.key"

echo "Public cert: ${db}/db.pem"
echo "Public DER:  ${db}/db.der"
echo "PCR public:  ${pcr}/PCR.pem"
echo "Do not commit ${db}/db.key or ${pcr}/PCR.key."
