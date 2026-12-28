#!/usr/bin/bash
# First boot allows the devices already plugged in. After that, USBGuard
# blocks anything new until someone allows it. If this script fails, the
# daemon is not started, so a bad policy cannot lock out the keyboard.
set -euo pipefail

if [[ ! -x /usr/bin/usbguard ]]; then
  exit 0
fi

install -d -m 0750 /etc/usbguard
if [[ -s /etc/usbguard/rules.conf ]] && grep -q '^allow ' /etc/usbguard/rules.conf; then
  exit 0
fi

tmp="$(mktemp)"
usbguard generate-policy > "${tmp}"
install -m 0600 "${tmp}" /etc/usbguard/rules.conf
rm -f "${tmp}"
