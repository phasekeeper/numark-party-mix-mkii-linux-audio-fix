#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -u

expected_suffix="/updates/mk2/snd-usb-audio.ko"
failed=0

echo "Kernel: $(uname -r)"

module_path="$(modinfo -n snd_usb_audio 2>/dev/null || true)"
echo "snd_usb_audio: ${module_path:-NICHT GEFUNDEN}"

if [[ "$module_path" != *"$expected_suffix" ]]; then
  echo "FEHLER: Der MK2-Spezialtreiber ist nicht ausgewählt."
  failed=1
fi

echo
echo "ALSA-Wiedergabegeräte:"
aplay -l || failed=1

if ! aplay -l 2>/dev/null | grep -qi "Party Mix MKII"; then
  echo "FEHLER: Party Mix MKII fehlt in aplay -l."
  failed=1
fi

echo
echo "Relevante Kernelmeldungen:"
journalctl -k -b 2>/dev/null |
  grep -iE '15e4|003d|party mix|snd-usb-audio|bTerminalLink' || true

if journalctl -k -b 2>/dev/null | grep -q "bogus bTerminalLink"; then
  echo "FEHLER: bogus bTerminalLink ist weiterhin vorhanden."
  failed=1
fi

if (( failed )); then
  echo
  echo "ERGEBNIS: FEHLER"
  exit 1
fi

echo
echo "ERGEBNIS: OK"
