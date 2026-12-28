#!/usr/bin/env bash
# Turn the unsealed niri-main-hardened image into the UKI image.
# Install ref: ghcr.io/<owner>/niri-main-hardened:latest-uki
# Do not install the unsealed :latest tag. It still has a separate vmlinuz.
set -euo pipefail

owner="${IMAGE_OWNER:-${GITHUB_REPOSITORY_OWNER:-}}"
image="${IMAGE:-niri-main-hardened}"
base_tag="${BASE_TAG:-latest}"
if [[ -z "${owner}" ]]; then
  echo "Set IMAGE_OWNER or GITHUB_REPOSITORY_OWNER." >&2
  exit 1
fi

base="ghcr.io/${owner}/${image}:${base_tag}"
repo="ghcr.io/${owner}/${image}"
secret_args=(
  --secret "id=secureboot_key,src=${PWD}/uki/keys/db/db.key"
  --secret "id=secureboot_crt,src=${PWD}/uki/keys/db/db.pem"
  --secret "id=pcr_key,src=${PWD}/uki/keys/PCR/PCR.key"
)
common=(--skip-unused-stages=false --security-opt=label=disable)

# Mount the build context (repo root) as /run/src so chunkah's oci:/run/src/out
# lands in the context directory as ./out and FROM oci:out can see it.
# Matches secureblue's sealed-image workflow.
volume_arg=(--volume "${PWD}:/run/src")

buildah bud "${common[@]}" \
  --build-arg "BASE=${base}" \
  --tag "${image}-kernel:${base_tag}-uki" \
  --file uki/Containerfile.kernel .

buildah bud "${common[@]}" "${secret_args[@]}" \
  --tag "${image}-systemd-boot:${base_tag}-uki" \
  --file uki/Containerfile.systemd-boot .

buildah bud "${common[@]}" "${secret_args[@]}" \
  "${volume_arg[@]}" \
  --tag "${image}-addons:${base_tag}-uki" \
  --file uki/Containerfile.addons .

buildah bud "${common[@]}" \
  --build-arg "BASE=${base}" \
  --build-arg "SYSTEMDBOOT=${image}-systemd-boot:${base_tag}-uki" \
  --build-arg "UKIADDONS=${image}-addons:${base_tag}-uki" \
  "${volume_arg[@]}" \
  --tag "${image}-base:${base_tag}-uki" \
  --file uki/Containerfile.base .

buildah bud "${common[@]}" "${secret_args[@]}" \
  --build-arg "BASE=${image}-base:${base_tag}-uki" \
  --build-arg "KERNEL=${image}-kernel:${base_tag}-uki" \
  "${volume_arg[@]}" \
  --tag "${repo}:${base_tag}-uki" \
  --tag "${repo}:uki" \
  --file uki/Containerfile.uki .

buildah push "${repo}:${base_tag}-uki"
buildah push "${repo}:uki"
