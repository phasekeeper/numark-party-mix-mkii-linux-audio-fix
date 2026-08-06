#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -Eeuo pipefail

kernel="$(uname -r)"
module="/lib/modules/$kernel/updates/mk2/snd-usb-audio.ko"

if [[ ! -e "$module" ]]; then
  echo "Kein MK2-Spezialtreiber für $kernel gefunden."
  exit 0
fi

sudo rm -f "$module"
sudo rmdir "/lib/modules/$kernel/updates/mk2" 2>/dev/null || true
sudo depmod -a "$kernel"

echo "MK2-Spezialtreiber entfernt."
echo "Jetzt neu starten: sudo reboot"
