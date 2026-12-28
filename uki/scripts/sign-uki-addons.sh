#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright 2026 The Secureblue Authors
#
# SPDX-License-Identifier: Apache-2.0
#
# Optional signed cmdline addons. NVIDIA and Nouveau are already denied by
# the measured UKI command line, so there is no addon that turns them back on.

set -euxo pipefail

addons=(
    "lockdown=confidentiality"
    "ia32_emulation=0"
    "nosmt=force"
    "intel_iommu=on"
    "bdev_allow_write_mounted=0"
    "debugfs=off"
    "efi=disable_early_pci_dma"
    "gather_data_sampling=force"
    "mem_encrypt=on"
    "oops=panic"
    "page_table_check=on"
    "module_blacklist=nouveau"
)
keymaps=(
    ara be bg_bds-utf8 br-abnt2 ch ch-fr cz de dk ee es fa "fi" fr gb gr hr hu
    il it jp106 kr lt lv nl no pl pt ro rs-latin ru se si sk tr ua-utf us
)
addons+=("${keymaps[@]/#/vconsole.keymap=}")

mkdir /addons
for addon in "${addons[@]}"; do
    filename="${addon//=/__}"
    ukify build \
        --cmdline "${addon}" \
        --signtool sbsign \
        --secureboot-private-key /run/secrets/secureboot_key \
        --secureboot-certificate /run/secrets/secureboot_crt \
        --output "/addons/${filename}.addon.efi"
done
