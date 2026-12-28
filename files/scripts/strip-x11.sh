#!/usr/bin/bash
# Drop X11, the GNOME shell pieces a portal can drag in, and services that
# listen or parse untrusted device data. A missing package is not an error.
set -euo pipefail

remove=(
  xwayland-satellite
  xorg-x11-server-Xwayland
  xorg-x11-server-Xorg
  xdg-desktop-portal-wlr
  firefox
  firefox-langpacks
  gnome-keyring
  gnome-keyring-pam
  nautilus
  orca
  yelp
  gnome-shell
  gnome-control-center
  gnome-software
  gnome-classic-session
  gnome-session
  cups
  cups-client
  cups-filters
  bluez
  bluez-obexd
  avahi
  avahi-autoipd
  geoclue2
  pam_yubico
  yubikey-manager
  setools
  setools-console
  fzf
  libmtp
  gvfs-mtp
  libva-utils
  usbguard-notifier
)

present=()
for pkg in "${remove[@]}"; do
  if rpm -q "${pkg}" >/dev/null 2>&1; then
    present+=("${pkg}")
  fi
done

if ((${#present[@]} > 0)); then
  dnf5 remove -y --setopt=install_weak_deps=False "${present[@]}"
fi

if rpm -q xwayland-satellite >/dev/null 2>&1; then
  echo "xwayland-satellite is still installed." >&2
  exit 1
fi
if rpm -q gnome-keyring >/dev/null 2>&1; then
  echo "gnome-keyring is still installed. oo7 owns the secret service." >&2
  exit 1
fi
