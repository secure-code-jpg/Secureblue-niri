#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright 2026 The Secureblue Authors
#
# SPDX-License-Identifier: Apache-2.0
#
# Adapted from secureblue's UKI installer. Installs only the sealed tag.
# The unsealed :latest image still has a separate vmlinuz and is refused.

set +x
set -euo pipefail
shopt -s nullglob
cd "$(dirname "$0")"

image_name="niri-main-hardened"
ghcr_tag="uki"

if [[ $(id -u) -ne 0 ]]; then
    echo "The installer must be run as root."
    exit 1
fi
if [[ ! -d /sys/firmware/efi ]]; then
    echo "This image boots only as a UKI. This machine is not UEFI."
    exit 1
fi
total_ram_kb=$(awk '/MemTotal/ {print $2}' /proc/meminfo)
if [[ "${total_ram_kb}" -lt 3800000 ]]; then
    echo "The installer requires at least 4 GB of RAM."
    exit 1
fi

owner="${IMAGE_OWNER:-}"
if [[ -z "${owner}" ]]; then
    read -r -p "GHCR owner (the account that published the image): " owner
fi
owner="${owner,,}"
if [[ ! "${owner}" =~ ^[a-z0-9]([a-z0-9-]{0,37}[a-z0-9])?$ ]]; then
    echo "Invalid GHCR owner."
    exit 1
fi

pub="${COSIGN_PUB:-$(cd .. && pwd)/cosign.pub}"
if [[ ! -f "${pub}" || ! -s "${pub}" ]]; then
    echo "Missing cosign public key at ${pub}."
    exit 1
fi
repository="ghcr.io/${owner}/${image_name}"
image_ref="${repository}:${ghcr_tag}"

# Release only resources acquired by this invocation, in reverse order.
stage=
mapping_open=0
root_mounted=0
boot_mounted=0
scratch_created=0
storage_mounted=0
swap_active=0
cleanup() {
    local failed=0
    if (( swap_active )); then
        swapoff /mnt/tmp/swap/swapfile || failed=1
    fi
    if (( storage_mounted )); then
        umount /var/lib/containers/storage || failed=1
    fi
    if (( scratch_created && !failed )); then
        rm -rf --one-file-system -- /mnt/tmp || failed=1
    fi
    if (( boot_mounted )); then
        umount /mnt/boot || failed=1
    fi
    if (( root_mounted && !failed )); then
        umount /mnt || failed=1
    fi
    if (( mapping_open && !failed )); then
        cryptsetup close root || failed=1
    fi
    if [[ -n "${stage}" ]]; then
        rm -rf --one-file-system -- "${stage}" || failed=1
    fi
    rm -rf -- "${runtime}" || failed=1
    return "${failed}"
}

scratch=$(realpath -e -- "${PREFLIGHT_TMPDIR:-/var/tmp}")
case "${scratch}/" in
    /mnt/*|/var/lib/containers/storage/*)
        echo "Choose scratch storage outside the installer mount points."
        exit 1
        ;;
esac
runtime=$(mktemp -d /run/niri-install.XXXXXXXX)
trap cleanup EXIT
stage=$(mktemp -d -- "${scratch}/niri-preflight.XXXXXXXX")
policy="${runtime}/policy.json"
mkdir "${runtime}/registries.d"
cp -- "${pub}" "${runtime}/cosign.pub"
# Use a private policy for both the registry and the staged directory.
# Directory transports have no Docker identity, so require the exact repository.
cat >"${policy}" <<EOF
{
    "default": [{"type": "reject"}],
    "transports": {
        "docker": {
            "${repository}": [{
                "type": "sigstoreSigned",
                "keyPath": "${runtime}/cosign.pub",
                "signedIdentity": {"type": "matchRepository"}
            }]
        },
        "dir": {
            "": [{
                "type": "sigstoreSigned",
                "keyPath": "${runtime}/cosign.pub",
                "signedIdentity": {"type": "exactRepository", "dockerRepository": "${repository}"}
            }]
        }
    }
}
EOF
cat >"${runtime}/registries.d/niri-hardened.yaml" <<EOF
docker:
  ${repository}:
    use-sigstore-attachments: true
EOF

echo "Checking the signature and UKI for ${image_ref} before selecting a disk..."
if ! full_ref=$(bash ./preflight-image.sh "${image_ref}" "${policy}" "${stage}"); then
    echo "Image preflight failed. No target disk has been erased."
    echo "Check the signed image, network and temporary storage, then retry."
    exit 1
fi

clear
lsblk -o name,size,fstype,model,label,mountpoints
echo "Choose a disk to erase, e.g. /dev/vda, /dev/sda or /dev/nvme0n1."
echo "Verified image: ${full_ref}"
read -r -p "Enter disk: " disk
disk=$(realpath -e -- "${disk}")
if [[ "${disk}" != /dev/* || ! -b "${disk}" || $(lsblk -ndo TYPE -- "${disk}") != disk ]]; then
    echo "Invalid disk."
    exit 1
fi
size=$(lsblk -bndo SIZE -- "${disk}")
if [[ ! "${size}" =~ ^[0-9]+$ || "${size}" -lt 32000000000 ]]; then
    echo "Disk must have a size of at least 32 GB."
    exit 1
fi

read_secret() {
    local confirmation
    IFS= read -r -s -p "$1: " password
    echo
    IFS= read -r -s -p "Confirm: " confirmation
    echo
    if [[ ! "${password}" =~ [^[:space:]] || "${password}" != "${confirmation}" ]]; then
        echo "Passwords must be nonempty and match."
        exit 1
    fi
}

echo "The login account will be added to wheel for run0."
read -r -p "Username: " username
if [[ "${username}" == root || ! "${username}" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] ||
    getent passwd "${username}" >/dev/null || getent group "${username}" >/dev/null; then
    echo "Invalid or reserved username."
    exit 1
fi

# Generate a yescrypt shadow entry before erasure, without putting a
# password in a command argument or changing the live system's accounts.
mkdir "${runtime}/etc"
echo "${username}:x:1000:1000:${username}:/var/home/${username}:/bin/bash" >"${runtime}/etc/passwd"
echo "${username}:!:0:0:99999:7:::" >"${runtime}/etc/shadow"
unset password
read_secret "Login password"
printf '%s:%s\n' "${username}" "${password}" | chpasswd --prefix "${runtime}" --crypt-method YESCRYPT
unset password
if ! grep -Fq ':$y$' "${runtime}/etc/shadow"; then
    echo "Could not create a yescrypt login password."
    exit 1
fi

read -r -p "Would you like to configure disk encryption? [Y/n] " luks
if [[ ! "${luks}" =~ ^[Nn]$ ]]; then
    read_secret "LUKS passphrase"
fi

read -r -p "Erase all data on ${disk}? [y/N] " confirm_wipe
if [[ ! "${confirm_wipe}" =~ ^[Yy]$ ]]; then
    echo "Wipe of ${disk} not confirmed."
    exit 1
fi

# Also catches a live USB, mounted scratch storage and active swap.
mounts=$(lsblk -nr -o MOUNTPOINTS -- "${disk}")
types=$(lsblk -nr -o TYPE -- "${disk}")
if [[ -z "${types}" || -n "${mounts//[[:space:]]/}" ]] || grep -Ev '^(disk|part)$' <<<"${types}" >/dev/null ||
    mountpoint -q /mnt || mountpoint -q /var/lib/containers/storage || [[ -e /dev/mapper/root ]]; then
    echo "The selected disk or an installer mount point is in use."
    exit 1
fi

mkdir -p /mnt /var/lib/containers/storage
wipefs -a "${disk}"
sgdisk --zap-all "${disk}"

esp_uuid=$(systemd-id128 new --uuid)
root_uuid=$(systemd-id128 new --uuid)
# https://wiki.archlinux.org/title/GPT_fdisk#Partition_type
esp_typecode="ef00"
root_typecode="8304"

sgdisk --new=1:2048:+2G \
    --typecode=1:"${esp_typecode}" \
    --change-name=1:esp \
    --partition-guid=1:"${esp_uuid}" \
    "${disk}"
sgdisk --largest-new=2 \
    --typecode=2:"${root_typecode}" \
    --change-name=2:root-x86-64 \
    --partition-guid=2:"${root_uuid}" \
    "${disk}"
blockdev --rereadpt "${disk}"
udevadm settle

wipefs -a "/dev/disk/by-partuuid/${root_uuid}"
wipefs -a "/dev/disk/by-partuuid/${esp_uuid}"

root_device="/dev/disk/by-partuuid/${root_uuid}"
if [[ ! "${luks}" =~ ^[Nn]$ ]]; then
    printf '%s' "${password}" | cryptsetup luksFormat --batch-mode --key-file=- "${root_device}"
    printf '%s' "${password}" | cryptsetup open --key-file=- "${root_device}" root
    mapping_open=1
    unset password
    root_device=/dev/mapper/root
fi
mkfs.btrfs "${root_device}"
mkfs.vfat -F 32 "/dev/disk/by-partuuid/${esp_uuid}"
udevadm settle

mount -o compress=zstd:1 "${root_device}" /mnt/
root_mounted=1
mkdir /mnt/boot
mount "/dev/disk/by-partuuid/${esp_uuid}" /mnt/boot/
boot_mounted=1

mkdir -m 0700 /mnt/tmp
scratch_created=1
mkdir /mnt/tmp/{storage,tmp,swap,empty}
mount --bind /mnt/tmp/storage /var/lib/containers/storage
storage_mounted=1
chcon "system_u:object_r:container_var_lib_t:s0" /var/lib/containers/storage
export TMPDIR=/mnt/tmp/tmp
chattr +C /mnt/tmp/swap
fallocate -l 4G /mnt/tmp/swap/swapfile
chmod 0600 /mnt/tmp/swap/swapfile
mkswap /mnt/tmp/swap/swapfile
swapon /mnt/tmp/swap/swapfile
swap_active=1

echo "Importing the verified image into Podman..."
skopeo --policy "${policy}" copy --preserve-digests \
    --digestfile "${stage}/imported" \
    "dir:${stage}/image" "containers-storage:${full_ref}"
if [[ $(<"${stage}/imported") != "${full_ref##*@}" ]]; then
    echo "Imported digest does not match the verified image."
    exit 1
fi
rm -rf --one-file-system -- "${stage}"
stage=

clear
echo "Installing the UKI image..."
podman run --pull=never --rm --privileged --pid=host --ipc=host \
    --security-opt label=type:unconfined_t \
    --tmpfs /tmp:rw,nosuid,nodev,size=4G \
    -v /:/run/host \
    -v /dev:/dev \
    -v /mnt/tmp/empty:/run/host/mnt/tmp \
    -v /var/lib/containers:/var/lib/containers \
    -v "${runtime}/cosign.pub:${runtime}/cosign.pub:ro" \
    -v "${policy}:/etc/containers/policy.json:ro" \
    -v "${runtime}/registries.d:/etc/containers/registries.d:ro" \
    "${full_ref}" \
    bootc install to-filesystem \
    "--source-imgref=registry:${full_ref}" \
    "--target-imgref=${image_ref}" \
    --enforce-container-sigpolicy \
    --bootloader=systemd --composefs-backend --skip-finalize \
    /run/host/mnt/

ukis=(/mnt/boot/EFI/Linux/*.efi)
if [[ ${#ukis[@]} -eq 0 ]]; then
    echo "No UKI was written to the EFI system partition."
    echo "Refusing to finish. :latest is not a bootable image."
    exit 1
fi

if [[ -f /mnt/boot/loader/loader.conf ]]; then
    sed -i 's/#timeout 3/timeout 3/' /mnt/boot/loader/loader.conf
fi

etc_dirs=(/mnt/state/deploy/*/etc)
if [[ ${#etc_dirs[@]} -ne 1 ]]; then
    echo "Expected one deployment, found ${#etc_dirs[@]}."
    exit 1
fi
etc_dir=${etc_dirs[0]}
escaped_esp="$(systemd-escape -p "/dev/disk/by-partuuid/${esp_uuid}")"
cat >"${etc_dir}/systemd/system/boot.mount" <<EOF
[Unit]
Description=EFI System Partition
Requires=systemd-fsck@${escaped_esp}.service
After=systemd-fsck@${escaped_esp}.service
After=blockdev@${escaped_esp}.target

[Mount]
What=/dev/disk/by-partuuid/${esp_uuid}
Where=/boot
Type=vfat
Options=fmask=0177,dmask=0077,rw,nodev,nosuid,noexec

[Install]
WantedBy=local-fs.target
EOF
mkdir -p "${etc_dir}/systemd/system/local-fs.target.wants"
ln -s /etc/systemd/system/boot.mount "${etc_dir}/systemd/system/local-fs.target.wants/boot.mount"

if grep -Eq "^${username}:|^[^:]+:[^:]*:1000:" "${etc_dir}/passwd" "${etc_dir}/group"; then
    echo "The login name or ID is already in use by the image."
    exit 1
fi
cat "${runtime}/etc/passwd" >>"${etc_dir}/passwd"
cat "${runtime}/etc/shadow" >>"${etc_dir}/shadow"
echo "${username}:x:1000:" >>"${etc_dir}/group"
sed -i -E "/^wheel:/{s/([^:])$/\1,/;s/$/${username}/;}" "${etc_dir}/group"
grep -Eq "^wheel:[^:]*:[0-9]+:([^:]*,)?${username}$" "${etc_dir}/group"
var_dir="/mnt/state/os/default/var"
mkdir -p "${var_dir}/home/${username}/"
cp -a "${etc_dir}/skel/." "${var_dir}/home/${username}/"
chown -R 1000:1000 "${var_dir}/home/${username}"
chmod 0700 "${var_dir}/home/${username}"
chcon -R "unconfined_u:object_r:user_home_t:s0" "${var_dir}/home/${username}"
chcon "unconfined_u:object_r:user_home_dir_t:s0" "${var_dir}/home/${username}"
chcon -R "unconfined_u:object_r:config_home_t:s0" "${var_dir}/home/${username}/.config" || true

uki_names=()
for uki in "${ukis[@]}"; do
    uki_names+=("$(basename "${uki}")")
done

trap - EXIT
cleanup

clear
cat <<EOF
Installed ${image_ref}
UKI on the ESP:
$(printf '  %s\n' "${uki_names[@]}")

Bootloader is signed systemd-boot. GRUB is not installed.
Do not rebase onto :latest. That tag is not a UKI.

Firmware must be in Secure Boot setup mode for the first boot.
This UKI is signed with this image's db key, not Microsoft's third-party CA
and not secureblue's Platform Key. After login, enroll
/usr/share/niri-hardened/uki/keys/db.der into the firmware db and set a
Platform Key you control before turning Secure Boot enforcement on.

Username: ${username}

EOF
read -r -p "Press enter to reboot, or Ctrl+C to stay in this shell."
systemctl reboot
