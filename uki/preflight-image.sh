#!/usr/bin/env bash
# Only emit the pinned reference after verifying the image and its UKI.
# The installer owns the private staging directory and its EXIT cleanup.
set -euo pipefail

image_ref="${1:?Missing image reference}"
policy="${2:?Missing signature policy}"
stage="${3:?Missing staging directory}"
registries="${policy%/*}/registries.d"

digest=$(skopeo inspect --no-tags --format '{{.Digest}}' "docker://${image_ref}")
if [[ ! "${digest}" =~ ^sha256:[0-9a-f]{64}$ ]]; then
    echo "Invalid image digest. Refusing to install." >&2
    exit 1
fi
full_ref="${image_ref%:*}@${digest}"

# Unlike inspect, copy enforces the signature policy. Preserve the compressed
# layers and their signatures for a second, offline verification at import.
mkdir "${stage}/image"
skopeo --registries.d "${registries}" --policy "${policy}" copy --preserve-digests \
    --digestfile "${stage}/digest" \
    "docker://${full_ref}" "dir:${stage}/image" >&2

if [[ $(<"${stage}/digest") != "${digest}" ]]; then
    echo "Verified image digest does not match the requested digest." >&2
    exit 1
fi

# The same repository also signs :latest. Containerfile.uki puts the UKI
# in its final COPY layer. Read only that layer, without unpacking the OS.
layer=$(jq -er '.layers[-1].digest' "${stage}/image/manifest.json")
[[ "${layer}" =~ ^sha256:[0-9a-f]{64}$ ]] || exit 1
archive="${stage}/image/${layer#sha256:}"
member=$(tar -tf "${archive}" | grep -m 2 -E '^(\./)?boot/EFI/Linux/[^/]+\.efi$') || {
    echo "No UKI in the final image layer. Refusing to erase the disk." >&2
    exit 1
}
if [[ "${member}" == *$'\n'* ]]; then
    echo "Expected a single UKI in the final layer." >&2
    exit 1
fi
# Stream the selected member to a fixed path. Never extract archive paths as root.
tar -xOf "${archive}" -- "${member}" > "${stage}/kernel.efi"
if [[ $(bootctl kernel-identify "${stage}/kernel.efi") != uki ]]; then
    echo "The signed image does not contain a unified kernel image." >&2
    exit 1
fi
rm -f -- "${stage}/kernel.efi"
printf '%s\n' "${full_ref}"
