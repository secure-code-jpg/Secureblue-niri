#!/usr/bin/bash
# Shared by the publisher and the bootc timer. Trust only this repository's
# main build and the pinned SLSA attester, independent of the image signer.
set -euo pipefail
repo=ghcr.io/secure-code-jpg/niri-main-hardened
source_repo=https://github.com/secure-code-jpg/Secureblue-niri
digest=${1:?Missing UKI digest}
[[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]]

# Fetch one bounded envelope by digest. Never extract registry-supplied paths.
blob=$(oras manifest fetch "$repo:${digest/:/-}-provenance" |
    jq -er --arg digest "$digest" '
        select(.subject.digest == $digest and .artifactType == "application/vnd.in-toto.provenance+dsse")
        | .layers | select(length == 1) | .[0]
        | select(.mediaType == "application/vnd.dsse.envelope.v1+json" and .size > 0 and .size <= 1048576)
        | .digest')
[[ "$blob" =~ ^sha256:[0-9a-f]{64}$ ]]
tmp=$(mktemp -d)
trap 'rm -f -- "$tmp/provenance.intoto.json"; rmdir -- "$tmp"' EXIT
oras blob fetch --output - "$repo@$blob" | head -c 1048577 > "$tmp/provenance.intoto.json"
[[ $(stat -c %s "$tmp/provenance.intoto.json") -le 1048576 ]]
slsa-verifier build "$tmp/provenance.intoto.json" \
    --level 3 --require-signatures \
    --signer 'sigstore::https://token.actions.githubusercontent.com::https://github.com/slsa-framework/actions/.github/workflows/attest_actions.yml@319b4deaa17afa912337a6f797b78fbe611eaf0a' \
    --subject "$digest" \
    --param "expected_source:$source_repo" \
    --param 'expected_branch:main' \
    --param "trusted_builders:[$source_repo/.github/workflows/build.yml@refs/heads/main]"
