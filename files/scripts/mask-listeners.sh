#!/usr/bin/bash
# Mask listeners in /etc so `systemctl unmask` can turn one back on.
# The unit files in /usr are left in place.
set -euo pipefail

units=(
  bluetooth.service
  bluetooth.target
  cups.service
  cups.socket
  cups.path
  avahi-daemon.service
  avahi-daemon.socket
  geoclue.service
  sshd.service
  sshd.socket
  rpcbind.service
  rpcbind.socket
  nfs-server.service
  kdump.service
  debug-shell.service
)

mkdir -p /etc/systemd/system
for unit in "${units[@]}"; do
  ln -sfn /dev/null "/etc/systemd/system/${unit}"
done

# oo7 is dbus-activated. Enable it too when the unit ships an [Install] section.
for unit in oo7-daemon.service oo7-portal.service; do
  path="/usr/lib/systemd/user/${unit}"
  if [[ -f "${path}" ]] && grep -q '^\[Install\]' "${path}"; then
    systemctl --global enable "${unit}"
  fi
done
