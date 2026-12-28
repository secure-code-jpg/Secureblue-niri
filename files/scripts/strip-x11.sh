#!/usr/bin/bash
# No-op. Previously removed X11 and other packages; kept only so existing
# references do not break. The image now keeps whatever securecore + normal
# dnf dependencies provide.
set -euo pipefail
echo "strip-x11: no packages removed"
