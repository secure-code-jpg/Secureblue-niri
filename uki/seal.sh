#!/usr/bin/env bash
# Build the signed UKI. The workflow signs the pushed digest before promoting :uki.
set -euo pipefail

owner="${IMAGE_OWNER:-${GITHUB_REPOSITORY_OWNER:-}}"
image="${IMAGE:-niri-main-hardened}"
base_tag="${BASE_TAG:-latest}"
if [[ ! "${owner}" =~ ^[a-zA-Z0-9-]+$ || "${image}" != niri-main-hardened ||
      ! "${base_tag}" =~ ^[a-zA-Z0-9_][a-zA-Z0-9_.-]{0,123}$ ]]; then
  echo "Invalid owner, image or base tag." >&2
  exit 1
fi

repo="ghcr.io/${owner,,}/${image}"
digest=${BASE_DIGEST:-}
if [[ -z "$digest" && -z "${CI:-}" ]]; then
  digest=$(skopeo inspect --no-tags --format '{{.Digest}}' "docker://${repo}:${base_tag}")
fi
[[ "${digest}" =~ ^sha256:[0-9a-f]{64}$ ]] || exit 1
base="${repo}@${digest}"
cosign verify --new-bundle-format=false --key cosign.pub "${base}"

keys=$(realpath -e -- "${UKI_KEY_DIR:-${XDG_DATA_HOME:-${HOME}/.local/share}/niri-hardened/uki}")
db_secrets=(
  --secret "id=secureboot_key,src=${keys}/db/db.key"
  --secret "id=secureboot_crt,src=${keys}/db/db.pem"
)
common=(--skip-unused-stages=false --security-opt=label=disable)

# Only public material and build instructions enter the context. Keep
# chunkah's writable output separate from the checkout and signing scripts.
context=$(mktemp -d "${RUNNER_TEMP:-/var/tmp}/niri-build.XXXXXXXX")
trap 'rm -rf -- "${context}"' EXIT
mkdir -p "${context}"/uki/keys/{db,PCR} "${context}/out"
cp -R uki/scripts uki/Containerfile.* "${context}/uki/"
install -m 0644 "${keys}"/db/db.{der,pem} "${context}/uki/keys/db/"
install -m 0644 "${keys}/PCR/PCR.pem" "${context}/uki/keys/PCR/"
cd "${context}"

buildah bud "${common[@]}" \
  --build-arg "BASE=${base}" \
  --tag "${image}-kernel:${base_tag}-uki" \
  --file uki/Containerfile.kernel .

buildah bud "${common[@]}" "${db_secrets[@]}" \
  --tag "${image}-systemd-boot:${base_tag}-uki" \
  --file uki/Containerfile.systemd-boot .

buildah bud "${common[@]}" "${db_secrets[@]}" \
  --tag "${image}-addons:${base_tag}-uki" \
  --file uki/Containerfile.addons .

buildah bud "${common[@]}" \
  --build-arg "BASE=${base}" \
  --build-arg "SYSTEMDBOOT=${image}-systemd-boot:${base_tag}-uki" \
  --build-arg "UKIADDONS=${image}-addons:${base_tag}-uki" \
  --volume "${context}/out:/run/src/out" \
  --tag "${image}-base:${base_tag}-uki" \
  --file uki/Containerfile.base .

buildah bud "${common[@]}" "${db_secrets[@]}" \
  --secret "id=pcr_key,src=${keys}/PCR/PCR.key" \
  --build-arg "BASE=${image}-base:${base_tag}-uki" \
  --build-arg "KERNEL=${image}-kernel:${base_tag}-uki" \
  --tag "${repo}:${base_tag}-uki" \
  --file uki/Containerfile.uki .

buildah push --digestfile "${context}/digest" "${repo}:${base_tag}-uki"
sealed_digest=$(<"${context}/digest")
[[ "${sealed_digest}" =~ ^sha256:[0-9a-f]{64}$ ]] || exit 1
printf 'sealed=%s@%s\n' "${repo}" "${sealed_digest}" >>"${GITHUB_OUTPUT:-/dev/stdout}"
