#!/usr/bin/env bash
# Resolve and verify the exact sealed image before touching the target disk.
# stdout contains only the verified digest reference; progress goes to stderr.
set -euo pipefail

image_ref="${1:?Missing image reference}"
policy="${2:?Missing signature policy}"
scratch="${PREFLIGHT_TMPDIR:-/var/tmp}"

if ! command -v skopeo >/dev/null; then
    echo "skopeo is required for the signed-image preflight." >&2
    exit 1
fi

digest=$(skopeo inspect --format '{{.Digest}}' "docker://${image_ref}")
if [[ ! "${digest}" =~ ^sha256:[0-9a-f]{64}$ ]]; then
    echo "Invalid image digest; refusing to install." >&2
    exit 1
fi
full_ref="${image_ref%:*}@${digest}"

# Unlike inspect, copy enforces the signature policy. Keep the compressed
# layers in a temporary directory outside the target disk. In particular,
# do not create /mnt/tmp/storage until preflight has succeeded.
stage=$(mktemp -d -- "${scratch}/niri-preflight.XXXXXXXX")
trap 'rm -rf -- "${stage}"' EXIT
mkdir "${stage}/image"
skopeo --policy "${policy}" copy --preserve-digests \
    --digestfile "${stage}/digest" \
    "docker://${full_ref}" "dir:${stage}/image" >&2

if [[ $(cat "${stage}/digest") != "${digest}" ]]; then
    echo "Verified image digest does not match the requested digest." >&2
    exit 1
fi
# Make sure temporary storage is released before authorizing disk erasure.
rm -rf -- "${stage}"
trap - EXIT
printf '%s\n' "${full_ref}"
