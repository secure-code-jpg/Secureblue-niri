#!/usr/bin/bash
# agreety cannot change an expired password, so the first session asks here.
# The window comes back on every login until passwd succeeds.
set -euo pipefail

marker="${XDG_STATE_HOME:-${HOME}/.local/state}/niri-hardened/password-rotated"
if [[ -f "${marker}" ]]; then
  exit 0
fi

exec alacritty -e bash -c \
  'printf "%s\n" "The installed password is niri. Change it now." "This window comes back until passwd succeeds."
   passwd && mkdir -p -- "$(dirname "$1")" && touch -- "$1"' \
  _ "${marker}"
