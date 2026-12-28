#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright 2026 The Secureblue Authors
#
# SPDX-License-Identifier: Apache-2.0
#
# Adapted from secureblue's UKI installer. Installs only the sealed tag.
# The unsealed :latest image still has a separate vmlinuz and is refused.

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
if [[ -z "${owner}" || "${owner}" == */* ]]; then
    echo "Invalid GHCR owner."
    exit 1
fi
owner="${owner,,}"

pub="${COSIGN_PUB:-$(cd .. && pwd)/cosign.pub}"
if [[ ! -f "${pub}" ]]; then
    echo "Missing cosign public key at ${pub}."
    echo "The UKI tag is signed. Refusing to install an unverified image."
    exit 1
fi

image_ref="ghcr.io/${owner}/${image_name}:${ghcr_tag}"
echo "Install ref: ${image_ref}"
echo "The :latest tag is not a UKI and will not be used."

mkdir -p /etc/pki/containers /etc/containers/registries.d
cp "${pub}" /etc/pki/containers/niri-hardened.pub
cat >/etc/containers/policy.json <<EOF
{
    "default": [{"type": "reject"}],
    "transports": {
        "docker": {
            "ghcr.io/${owner}": [
                {
                    "type": "sigstoreSigned",
                    "keyPath": "/etc/pki/containers/niri-hardened.pub",
                    "signedIdentity": {"type": "matchRepository"}
                }
            ]
        }
    }
}
EOF
cat >/etc/containers/registries.d/niri-hardened.yaml <<EOF
docker:
  ghcr.io/${owner}:
    use-sigstore-attachments: true
EOF

echo "Checking availability and signature before selecting a disk..."
if ! full_ref=$(bash ./preflight-image.sh "${image_ref}" /etc/containers/policy.json); then
    echo "Image preflight failed. No target disk has been erased."
    echo "Check the signed image, network and temporary storage, then retry."
    exit 1
fi
echo "Verified install image: ${full_ref}"

clear
lsblk -o name,size,fstype,model,label
echo
echo "Choose a disk to install to, e.g. /dev/vda, /dev/sda or /dev/nvme0n1."
echo "This will erase the disk."
echo "Verified image: ${full_ref}"
read -r -p "Enter disk: " disk
if [[ ! -b "${disk}" ]] || [[ $(lsblk -ndo TYPE "${disk}") != "disk" ]]; then
    echo "Invalid disk."
    exit 1
fi
if [[ $(lsblk -o SIZE -bnd "${disk}") -lt 30000000000 ]]; then
    echo "Disk must have a size of at least 32 GB."
    exit 1
fi

read -r -p "This will wipe ${disk}, do you wish to proceed? [y/N] " confirm_wipe
if [[ ! "${confirm_wipe}" =~ ^[Yy] ]]; then
    echo "Wipe of ${disk} not confirmed."
    exit 1
fi

echo
read -r -p "Would you like to configure disk encryption? [Y/n] " luks
if [[ ! "${luks}" =~ ^[Nn] ]]; then
    echo "Choose a LUKS encryption password."
    read -r -s -p "Password: " password && echo
    read -r -s -p "Confirm: " password2 && echo
    if [[ "${password}" == "${password2}" ]]; then
        keyfile=$(mktemp)
        printf "%s" "${password}" >"${keyfile}"
        unset password password2
    else
        echo "Passwords do not match."
        exit 1
    fi
fi

cleanup() {
    rm -rf /tmp/*
    mount -o remount,size=1G /tmp || true
    swapoff /mnt/tmp/swap/swapfile || true
    umount /var/lib/containers/storage || true
    rm -rf /mnt/tmp
    sync
    umount /mnt/boot/ || true
    umount /mnt/ || true
    cryptsetup close root || true
}
trap cleanup EXIT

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

if [[ ! "${luks}" =~ ^[Nn] ]]; then
    cryptsetup luksFormat -q "/dev/disk/by-partuuid/${root_uuid}" "${keyfile}"
    cryptsetup open "--key-file=${keyfile}" "/dev/disk/by-partuuid/${root_uuid}" root
    mkfs.btrfs /dev/mapper/root
else
    mkfs.btrfs --force "/dev/disk/by-partuuid/${root_uuid}"
fi

mkfs.vfat -F 32 "/dev/disk/by-partuuid/${esp_uuid}"
udevadm settle

if [[ ! "${luks}" =~ ^[Nn] ]]; then
    mount -o compress=zstd:1 /dev/mapper/root /mnt/
else
    mount -o compress=zstd:1 "/dev/disk/by-partuuid/${root_uuid}" /mnt/
fi
mkdir /mnt/boot/
mount "/dev/disk/by-partuuid/${esp_uuid}" /mnt/boot/

mkdir -p /mnt/tmp/storage
mount --bind /mnt/tmp/storage /var/lib/containers/storage
chcon "system_u:object_r:container_var_lib_t:s0" /var/lib/containers/storage
mkdir /mnt/tmp/tmp
export TMPDIR=/mnt/tmp/tmp
mkdir /mnt/tmp/swap
chattr +C /mnt/tmp/swap
fallocate -l 4G /mnt/tmp/swap/swapfile
chmod 0600 /mnt/tmp/swap/swapfile
mkswap /mnt/tmp/swap/swapfile
swapon /mnt/tmp/swap/swapfile
mount -o remount,size=4G /tmp
mkdir /mnt/tmp/empty

clear
echo "Downloading verified image ${full_ref}..."
podman pull --signature-policy /etc/containers/policy.json "${full_ref}"

clear
echo "Installing the UKI image..."
podman run --pull=never --rm --privileged --pid=host --ipc=host \
    --security-opt label=type:unconfined_t \
    -v /:/run/host \
    -v /dev:/dev \
    -v /mnt/tmp/empty:/run/host/mnt/tmp \
    -v /var/lib/containers:/var/lib/containers \
    -v "/etc/pki/containers/niri-hardened.pub:/etc/pki/containers/niri-hardened.pub:ro" \
    -v /etc/containers/policy.json:/etc/containers/policy.json:ro \
    "${full_ref}" \
    bootc install to-filesystem \
    "--source-imgref=registry:${full_ref}" \
    "--target-imgref=${image_ref}" \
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

clear
cat <<EOF
Enter the login account. It is added to wheel (run0, not sudo).
Do not choose a system name such as root.
The first password is 'niri'. Change it after logging in.

EOF
read -r -p "Username: " username
if [[ ! "${username}" =~ ^[a-z_][a-z0-9_-]*$ ]] || [[ "${username}" == "root" ]]; then
    echo "Invalid username."
    exit 1
fi
password=$(openssl passwd -6 "niri")
last_changed=$(($(date +%s) / 86400))
echo "${username}:x:1000:1000:${username}:/var/home/${username}:/bin/bash" >>"${etc_dir}/passwd"
echo "${username}:${password}:${last_changed}:0:99999:7:::" >>"${etc_dir}/shadow"
echo "${username}:x:1000:" >>"${etc_dir}/group"
sed -i "s/^wheel:x:10:$/&${username}/" "${etc_dir}/group"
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

cleanup
trap - EXIT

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
Password: niri

EOF
read -r -p "Press enter to reboot, or Ctrl+C to stay in this shell."
systemctl reboot
