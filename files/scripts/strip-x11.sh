#!/usr/bin/bash
# niri starts xwayland-satellite on demand when the binary exists.
# Removing the packages is what keeps the X11 socket from being created.
set -euo pipefail

for pkg in xwayland-satellite xorg-x11-server-Xwayland xdg-desktop-portal-wlr firefox firefox-langpacks; do
  if rpm -q "${pkg}" >/dev/null 2>&1; then
    dnf5 remove -y --setopt=install_weak_deps=False "${pkg}"
  fi
done

if rpm -q xwayland-satellite >/dev/null 2>&1; then
  echo "xwayland-satellite is still installed." >&2
  exit 1
fi
