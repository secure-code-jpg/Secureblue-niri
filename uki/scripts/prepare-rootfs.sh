#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright 2026 The Secureblue Authors
# SPDX-FileCopyrightText: Timothée Ravier <tim@siosm.fr>
#
# SPDX-License-Identifier: Apache-2.0 AND CC0-1.0
#
# Adapted for niri-main-hardened. Package removal is conditional so a
# securecore base that never had GRUB or GNOME Software still seals.

set -euxo pipefail

remove_if_installed() {
    local present=()
    local pkg
    for pkg in "$@"; do
        if rpm -q "${pkg}" >/dev/null 2>&1; then
            present+=("${pkg}")
        fi
    done
    if ((${#present[@]} > 0)); then
        dnf remove -y "${present[@]}"
    fi
}

# Install composefs/UKI-specific packages.
# We replace systemd-boot with a signed version at a later stage.
dnf install -y fsverity-utils systemd-boot-unsigned efitools
# bootc >1.16.0 needed.
dnf upgrade -y --refresh bootc

remove_if_installed bootupd gnome-software-rpm-ostree plasma-discover-rpm-ostree
dnf clean all

# --nodeps is used because tuned currently depends on `(rpm-ostree if bootc)`.
if rpm -q rpm-ostree >/dev/null 2>&1; then
    rpm -e --nodeps rpm-ostree || true
fi
if rpm -q rpm-ostree-libs >/dev/null 2>&1; then
    rpm -e --nodeps rpm-ostree-libs || true
fi

rm -vrf "/usr/lib/bootupd"
rm -vrf "/usr/lib/ostree-boot"
rm -vrf "/usr/etc"
# shellcheck disable=SC2114
rm -vrf "/boot"

grub_packages=()
for pkg in grub2-common grub2-efi-x64 grub2-efi-ia32 grub2-pc grub2-pc-modules grub2-tools grub2-tools-minimal; do
    if rpm -q "${pkg}" >/dev/null 2>&1; then
        grub_packages+=("${pkg}")
    fi
done
if ((${#grub_packages[@]} > 0)); then
    rpm -e --nodeps "${grub_packages[@]}"
fi

# Add kargs to bootc kargs.d; see uki.sh where we parse these for the UKI.
# Intel blacklist kargs are already in the image (30-intel-only.toml) and
# are picked up by the same parser.
cat >"/usr/lib/bootc/kargs.d/10-rootfs.toml" <<'EOF'
kargs = [
    "rw",
    "rootflags=compress=zstd:1",
]
EOF
cat >"/usr/lib/bootc/kargs.d/10-plymouth.toml" <<'EOF'
kargs = [
    "quiet",
    "rhgb",
    "systemd.default_device_timeout_sec=0",
]
EOF
# Temporary. See: https://github.com/systemd/systemd/issues/40159 and
# https://github.com/systemd/systemd/issues/40485.
cat >"/usr/lib/bootc/kargs.d/20-tpm2-workaround.toml" <<'EOF'
kargs = [
    "rd.systemd.mask=systemd-tpm2-setup-early.service",
    "systemd.mask=systemd-tpm2-setup-early.service",
    "systemd.mask=systemd-tpm2-setup.service",
    "systemd.mask=systemd-pcrphase.service",
    "systemd.mask=systemd-pcrproduct.service",
]
EOF

# systemd-gpt-auto-generator must not mount a partition an attacker added.
# root=encrypted+unprotected: encrypted or not
# esp=ignore: mounted by boot.mount instead
# =absent: log an error if any other GPT type is present
cat >"/usr/lib/bootc/kargs.d/10-image-policy.toml" <<'EOF'
kargs = [
    "systemd.image_policy=root=encrypted+unprotected:esp=ignore:=absent",
]
EOF

cat >"/usr/lib/bootc/install/80-rootfs.toml" <<'EOF'
[install.filesystem.root]
type = "btrfs"
EOF
cat >"/usr/lib/bootc/install/90-install.toml" <<'EOF'
[install]
bootloader = "systemd"
EOF

cat >"/usr/lib/dracut/dracut.conf.d/20-secureblue.conf" <<'EOF'
install_items+=" /usr/lib64/libhardened_malloc.so /usr/lib64/libno_rlimit_as.so "
EOF
cat >"/usr/lib/dracut/dracut.conf.d/20-bootc-composefs.conf" <<'EOF'
# Dracut will always fail to set security.selinux xattrs at build time
# https://github.com/dracut-ng/dracut-ng/issues/1561
export DRACUT_NO_XATTR=1

add_dracutmodules+=" bootc "
install_items+=" /etc/udev/hwdb.bin "
EOF
cat >"/usr/lib/dracut/dracut.conf.d/20-omit-modules.conf" <<'EOF'
omit_dracutmodules+=" fips fips-crypto-policies lunmask lvm memstrack modsign nss-softokn "
EOF
cat >"/usr/lib/dracut/dracut.conf.d/59-altfiles.conf" <<'EOF'
install_items+=" /usr/lib/passwd /usr/lib/group "
EOF

cat >"/usr/lib/systemd/system-preset/30-niri-hardened-uki.preset" <<'EOF'
enable bootc-status.service
enable bootc-upgrade.timer
EOF
systemctl preset-all --preset-mode=enable-only
# CoreOS defaults to multi-user.target. graphical.target pulls in greetd
# through the display-manager.service alias enabled by the recipe.
systemctl set-default graphical.target

mkdir -p /boot/EFI/Linux
