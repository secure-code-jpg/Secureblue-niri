#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright 2026 The Secureblue Authors
#
# SPDX-License-Identifier: Apache-2.0
#
# The hardening command line is inside the signed UKI, not an addon that can
# be left off. Addons here are the keyboard map, plus page_table_check for
# kernels that were built with it.

set -euxo pipefail

addons=(
    "page_table_check=on"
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
