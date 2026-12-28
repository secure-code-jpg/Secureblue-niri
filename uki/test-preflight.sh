#!/usr/bin/env bash
# No network, root privileges, block devices or installer execution required.
set -euo pipefail
cd "$(dirname "$0")"

tmp=$(mktemp -d)
trap 'rm -rf -- "${tmp}"' EXIT
mkdir "${tmp}/bin" "${tmp}/scratch"
export PATH="${tmp}/bin:${PATH}"
export PREFLIGHT_TMPDIR="${tmp}/scratch"
export TEST_LOG="${tmp}/calls"
export TEST_POLICY="${tmp}/policy.json"
export TEST_REF=ghcr.io/example/niri-main-hardened:uki
export TEST_DIGEST=sha256:$(printf '%064d' 1)
touch "${TEST_POLICY}"
cat > "${tmp}/bin/skopeo" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
if [[ "${1}" == inspect ]]; then
    [[ "$*" == "inspect --format {{.Digest}} docker://${TEST_REF}" ]]
    echo inspect >> "${TEST_LOG}"
    case "${TEST_CASE}" in
        missing) exit 1 ;;
        malformed) echo invalid; exit 0 ;;
    esac
    echo "${TEST_DIGEST}"
else
    [[ $# == 8 && "${1}" == --policy && "${2}" == "${TEST_POLICY}" ]]
    [[ "${3}" == copy && "${4}" == --preserve-digests && "${5}" == --digestfile ]]
    [[ "${7}" == "docker://${TEST_REF%:*}@${TEST_DIGEST}" && "${8}" == "dir:${6%/*}/image" ]]
    echo copy >> "${TEST_LOG}"
    echo "stub transfer progress"
    case "${TEST_CASE}" in
        rejected|no-space) exit 1 ;;
        no-digest) exit 0 ;;
        mismatch) printf 'sha256:%064d\n' 2 > "${6}"; exit 0 ;;
    esac
    printf '%s\n' "${TEST_DIGEST}" > "${6}"
fi
STUB
chmod +x "${tmp}/bin/skopeo"

assert_clean() {
    [[ -z "$(ls -A "${PREFLIGHT_TMPDIR}")" ]]
}

for TEST_CASE in missing malformed rejected no-space no-digest mismatch; do
    export TEST_CASE
    : > "${TEST_LOG}"
    if result=$(bash preflight-image.sh "${TEST_REF}" "${TEST_POLICY}" 2>"${tmp}/stderr"); then
        echo "Unexpected preflight success: ${TEST_CASE}" >&2
        exit 1
    fi
    [[ -z "${result}" ]]
    case "${TEST_CASE}" in
        missing|malformed) [[ $(cat "${TEST_LOG}") == inspect ]] ;;
        *) [[ $(cat "${TEST_LOG}") == $'inspect\ncopy' ]] ;;
    esac
    assert_clean
    echo "PASS: ${TEST_CASE} fails without emitting an install reference"
done

export TEST_CASE=success
: > "${TEST_LOG}"
result=$(bash preflight-image.sh "${TEST_REF}" "${TEST_POLICY}" 2>"${tmp}/stderr")
[[ "${result}" == "${TEST_REF%:*}@${TEST_DIGEST}" ]]
[[ $(cat "${TEST_LOG}") == $'inspect\ncopy' ]]
assert_clean
echo "PASS: successful preflight emits only the verified digest reference"

# Assert that the production entry point gates disk selection and all writes
# on the helper, and downstream consumers cannot re-resolve the mutable tag.
python3 - <<'PY'
from pathlib import Path
text = Path("install.sh").read_text()
gate = '''if ! full_ref=$(bash ./preflight-image.sh "${image_ref}" /etc/containers/policy.json); then
    echo "Image preflight failed. No target disk has been erased."
    echo "Check the signed image, network and temporary storage, then retry."
    exit 1
fi'''
assert text.count(gate) == 1
for marker in ('read -r -p "Enter disk:', 'wipefs -a', 'sgdisk --zap-all',
               'cryptsetup luksFormat', 'mkfs.btrfs', 'mkfs.vfat'):
    assert text.index(gate) < text.index(marker), marker
assert text.count('podman pull --signature-policy /etc/containers/policy.json "${full_ref}"') == 1
assert text.count('podman pull ') == 1
assert 'podman run --pull=never ' in text
assert '"--source-imgref=registry:${full_ref}"' in text
assert text.count('full_ref=') == 1
print("PASS: installer gate precedes disk selection and writes; digest stays pinned")
PY
