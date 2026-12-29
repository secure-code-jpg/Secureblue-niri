#!/usr/bin/bash
set -euo pipefail
export PATH=/usr/bin
export HOME=${HOME:-/root}

repo=ghcr.io/secure-code-jpg/niri-main-hardened
status=$(bootc status --json)
if jq -e '.status.staged != null or .spec.bootOrder == "rollback"' <<<"$status" >/dev/null; then
    echo "Keeping the pending deployment."
    exit 0
fi

# A fresh installation tracks :uki. Subsequent deployments record the
# verified digest. Never switch a machine following a different channel.
current=$(jq -er --arg repo "$repo" '
    .status.booted.image
    | select(.image.image == ($repo + ":uki") or .image.image == ($repo + "@" + .imageDigest))
    | .imageDigest' <<<"$status")
[[ "$current" =~ ^sha256:[0-9a-f]{64}$ ]]
digest=$(oras resolve "$repo:uki")
if [[ "$digest" == "$current" ]]; then
    echo "The signed UKI is current."
    exit 0
fi

bash "$(dirname "$0")/verify-uki.sh" "$digest"
exec bootc switch --quiet --enforce-container-sigpolicy "$repo@$digest"
