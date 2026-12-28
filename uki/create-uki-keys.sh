#!/usr/bin/env bash
# Keep all key material outside the checkout. Only the public files are
# copied into the temporary Buildah context by seal.sh.
#
# CI must pass UKI_DB_KEY, UKI_DB_CRT, and UKI_PCR_KEY so the db key stays
# stable across builds. UKI_KEYS_GENERATE=1 is only for a first local keypair.
set +x
set -euo pipefail
umask 077

keys="${UKI_KEY_DIR:-${XDG_DATA_HOME:-${HOME}/.local/share}/niri-hardened/uki}"
repo=$(realpath -- "$(dirname "$0")/..")
keys=$(realpath -m -- "${keys}")
if [[ "${keys}/" == "${repo}/"* ]]; then
  echo "Choose a key directory outside the repository." >&2
  exit 1
fi
db="${keys}/db"
pcr="${keys}/PCR"

if [[ -n "${UKI_DB_KEY:-}" && -n "${UKI_DB_CRT:-}" && -n "${UKI_PCR_KEY:-}" ]]; then
  mkdir -p "${keys}"
  mkdir "${db}" "${pcr}"
  printf '%s\n' "${UKI_DB_KEY}" >"${db}/db.key"
  printf '%s\n' "${UKI_DB_CRT}" >"${db}/db.pem"
  printf '%s\n' "${UKI_PCR_KEY}" >"${pcr}/PCR.key"
elif [[ "${UKI_KEYS_GENERATE:-}" == "1" && -z "${CI:-}" ]]; then
  mkdir -p "${keys}"
  mkdir "${db}" "${pcr}"
  openssl req -new -x509 -newkey rsa:3072 -nodes \
    -subj "/CN=niri-main-hardened UKI db/" \
    -days 3650 \
    -keyout "${db}/db.key" \
    -out "${db}/db.pem"
  openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:3072 -out "${pcr}/PCR.key"
else
  echo "Missing UKI_DB_KEY, UKI_DB_CRT, or UKI_PCR_KEY." >&2
  echo "Refusing to mint a new Secure Boot key inside CI." >&2
  echo "For a first local keypair only, run UKI_KEYS_GENERATE=1 bash $0" >&2
  exit 1
fi

openssl x509 -in "${db}/db.pem" -outform DER -out "${db}/db.der"
openssl pkey -in "${pcr}/PCR.key" -pubout -out "${pcr}/PCR.pem"
chmod 600 "${db}/db.key" "${pcr}/PCR.key"

echo "Public cert: ${db}/db.pem"
echo "Public DER:  ${db}/db.der"
echo "PCR public:  ${pcr}/PCR.pem"
echo "Do not commit ${db}/db.key or ${pcr}/PCR.key."
