#!/usr/bin/bash
# Fail the build on a securecore that is too old for niri and oo7,
# and refuse an NVIDIA base. amd64 only; the recipe does not build other arches.
set -euo pipefail

. /usr/lib/os-release
case "${VERSION_ID}" in
  45|46|47|48) ;;
  *)
    echo "This image needs Fedora 45+ (niri and the oo7 secret service). VERSION_ID=${VERSION_ID}." >&2
    exit 1
    ;;
esac

if [[ "$(uname -m)" != "x86_64" ]]; then
  echo "This image is Intel x86_64 only, not $(uname -m)." >&2
  exit 1
fi

if rpm -qa | grep -E '^(akmod-nvidia|kmod-nvidia|nvidia-driver|xorg-x11-drv-nvidia)' >/dev/null; then
  echo "NVIDIA driver packages are present. Refusing to build an Intel-only image on this base." >&2
  exit 1
fi
