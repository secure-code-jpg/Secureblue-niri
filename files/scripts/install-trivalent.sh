#!/usr/bin/bash
# Trivalent is installed from the repo already configured inside securecore.
# That keeps secureblue's GPG check. We do not vendor their SLSA fetch script.
set -euo pipefail

if ! dnf5 repolist --all | grep -qi secureblue; then
  echo "secureblue RPM repo is not configured on this base; not skipping Trivalent." >&2
  exit 1
fi

dnf5 install -y --setopt=install_weak_deps=False trivalent
if dnf5 info trivalent-selinux >/dev/null 2>&1; then
  dnf5 install -y --setopt=install_weak_deps=False trivalent-selinux
fi
