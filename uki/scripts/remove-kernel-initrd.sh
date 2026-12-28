#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright 2026 The Secureblue Authors
# SPDX-FileCopyrightText: Timothée Ravier <tim@siosm.fr>
#
# SPDX-License-Identifier: Apache-2.0 AND CC0-1.0

set -euxo pipefail

kver=$(cd "/usr/lib/modules" && echo *)

# The UKI is the only kernel payload. Leaving vmlinuz in the image would
# let a later boot path bypass the signed EFI binary.
rm "/usr/lib/modules/${kver}/initramfs.img"
rm "/usr/lib/modules/${kver}/vmlinuz"
