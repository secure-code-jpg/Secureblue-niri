#!/usr/bin/bash
# No-op. Previously masked many services. Left in place so existing
# references do not break. The image now leaves services as the base image
# and normal package installs provide them.
set -euo pipefail

# Still enable oo7 if the units exist and have an [Install] section.
for unit in oo7-daemon.service oo7-portal.service; do
  path="/usr/lib/systemd/user/${unit}"
  if [[ -f "${path}" ]] && grep -q '^\[Install\]' "${path}"; then
    systemctl --global enable "${unit}" || true
  fi
done

echo "mask-listeners: no services masked"
