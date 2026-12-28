#!/usr/bin/bash
# The Niri config is stored in order as parts so the image build can
# reassemble it after the files module copies them in.
set -euo pipefail

dir=/usr/share/niri-hardened/config.kdl.d
out=/etc/niri/config.kdl
mkdir -p /etc/niri
cat "${dir}"/*.kdl > "${out}"
grep -q 'xwayland-satellite' "${out}"
grep -q 'before-sleep" "swaylock -f"' "${out}"
grep -q 'block-out-from' "${out}"
rm -rf "${dir}"
