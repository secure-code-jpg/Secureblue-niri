#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright 2026 The Secureblue Authors
# SPDX-FileCopyrightText: Timothée Ravier <tim@siosm.fr>
#
# SPDX-License-Identifier: Apache-2.0 AND CC0-1.0

set -euxo pipefail

target="/run/target"
output="/boot/EFI/Linux"
secrets="/run/secrets"

kver=$(cd "${target}/usr/lib/modules" && echo *)

mkdir -p "${output}"
ukifyargs=(
    --measure
    --json pretty
    --output "${output}/${kver}.efi"
    --signtool sbsign
    --secureboot-private-key "${secrets}/secureboot_key"
    --secureboot-certificate "${secrets}/secureboot_crt"
    --pcr-private-key "${secrets}/pcr_key"
    --pcr-public-key "${target}/usr/share/niri-hardened/uki/keys/PCR.pem"
    --pcr-banks sha256
    --phases enter-initrd
)

# bootc container ukify still needs the kernel inside the image, which would
# change the composefs digest if removed afterwards. Do it by hand.
# https://github.com/bootc-dev/bootc/issues/2185
digest="$(bootc container compute-composefs-digest "${target}")"

kargs_d=$(
    grep -rh '"' "${target}/usr/lib/bootc/kargs.d" |
        grep -v '^#' | sed 's/,$//' | tr -d ' "' | tr '\n' ' '
)
printf "composefs=%s %s\n" "${digest}" "${kargs_d}" >/etc/kernel/cmdline

ukify build \
    --linux "/vmlinuz" \
    --initrd "/initramfs" \
    --uname="${kver}" \
    --cmdline "@/etc/kernel/cmdline" \
    --os-release "@${target}/usr/lib/os-release" \
    "${ukifyargs[@]}"
