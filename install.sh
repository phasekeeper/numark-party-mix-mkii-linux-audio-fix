#!/usr/bin/env bash
set -Eeuo pipefail

KERNEL="$(uname -r)"
BASE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
SRC="$BASE/src"
PATCHFILE="$BASE/patches/upstream-multiple-control-interfaces.patch"
BUILD_DIR="/lib/modules/$KERNEL/build"
DEST="/lib/modules/$KERNEL/updates/mk2"
LOG="$BASE/build-${KERNEL}-$(date +%Y%m%d-%H%M%S).log"

mkdir -p "$BASE"
exec > >(tee "$LOG") 2>&1

trap '
rc=$?
echo
echo "FEHLER: Installation abgebrochen, Code $rc"
echo "Protokoll: '"$LOG"'"
exit $rc
' ERR

echo "=== Numark Party Mix MKII – Treiber-Backport ==="
echo "Kernel: $KERNEL"

[[ "$KERNEL" == 5.15.0-187-generic ]] || {
    echo "Abbruch: Erwartet wurde Kernel 5.15.0-187-generic."
    exit 10
}

lsusb -d 15e4:003d >/dev/null || {
    echo "Abbruch: Numark Party Mix MKII nicht gefunden."
    exit 11
}

[[ -d "$BUILD_DIR" ]] || {
    echo "Abbruch: Kernel-Header fehlen: $BUILD_DIR"
    exit 12
}

[[ -f /usr/src/linux-source-5.15.0.tar.bz2 ]] || {
    echo "Abbruch: Linux-Quellpaket fehlt."
    exit 13
}

[[ -s "$PATCHFILE" ]] || {
    echo "Abbruch: Originalpatch fehlt: $PATCHFILE"
    exit 14
}

# Unsigned custom modules funktionieren bei aktivem Secure Boot nicht.
if compgen -G '/sys/firmware/efi/efivars/SecureBoot-*' >/dev/null; then
    SBFILE="$(compgen -G '/sys/firmware/efi/efivars/SecureBoot-*' | head -n1)"
    SBSTATE="$(od -An -j4 -N1 -t u1 "$SBFILE" 2>/dev/null | tr -d ' ')"
    if [[ "$SBSTATE" == "1" ]]; then
        echo "Abbruch: Secure Boot ist aktiv."
        exit 15
    fi
fi

echo
echo "1/5 – Sauberen Kernel-Quellbaum erzeugen"
rm -rf "$SRC"
mkdir -p "$SRC"
tar -xf /usr/src/linux-source-5.15.0.tar.bz2 \
    -C "$SRC" --strip-components=1

cd "$SRC"

echo
echo "2/5 – Offiziellen Patch anwenden"
PATCH_RC=0
patch -p1 --batch < "$PATCHFILE" || PATCH_RC=$?

mapfile -t REJECTS < <(
    find sound/usb -type f -name '*.rej' -printf '%p\n' | sort
)

EXPECTED=(
    "sound/usb/clock.c.rej"
    "sound/usb/mixer_quirks.c.rej"
)

if [[ "${REJECTS[*]-}" != "${EXPECTED[*]}" ]]; then
    echo "Abbruch: Unerwartete Patch-Konflikte:"
    printf '  %s\n' "${REJECTS[@]-keine}"
    exit 20
fi

echo
echo "3/5 – Ubuntu-5.15-Abweichungen automatisch anpassen"
python3 <<'PY'
from pathlib import Path

def replace_once(text: str, old: str, new: str, label: str) -> str:
    count = text.count(old)
    if count != 1:
        raise SystemExit(
            f"{label}: Erwartete Fundstellenzahl 1, gefunden {count}"
        )
    return text.replace(old, new, 1)

# Konflikt 1: clock.c – lediglich abweichender Kommentar-Kontext.
path = Path("sound/usb/clock.c")
text = path.read_text()
text = replace_once(
    text,
    "source = snd_usb_find_clock_source(chip, entity_id, proto);",
    "source = snd_usb_find_clock_source(chip, entity_id, fmt);",
    "clock.c",
)
path.write_text(text)

# Konflikt 2: ältere Ubuntu-Fassung des Dell-Dock-Helfers.
path = Path("sound/usb/mixer_quirks.c")
text = path.read_text()

start = text.index("static void dell_dock_init_vol(")
end = text.index("\nstatic int dell_dock_mixer_init", start)
block = text[start:end]

block = replace_once(
    block,
    "static void dell_dock_init_vol(struct snd_usb_audio *chip, int ch, int id)",
    "static void dell_dock_init_vol(struct usb_mixer_interface *mixer, int ch, int id)",
    "mixer_quirks.c Signatur",
)
block = replace_once(
    block,
    "{\n\tu16 buf = 0;",
    "{\n\tstruct snd_usb_audio *chip = mixer->chip;\n\tu16 buf = 0;",
    "mixer_quirks.c Chip-Zuweisung",
)
block = replace_once(
    block,
    "snd_usb_ctrl_intf(chip) | (id << 8)",
    "snd_usb_ctrl_intf(mixer->hostif) | (id << 8)",
    "mixer_quirks.c Control-Interface",
)

text = text[:start] + block + text[end:]

old_call = "dell_dock_init_vol(mixer->chip,"
new_call = "dell_dock_init_vol(mixer,"
if text.count(old_call) != 4:
    raise SystemExit(
        f"mixer_quirks.c Aufrufe: erwartet 4, gefunden {text.count(old_call)}"
    )
text = text.replace(old_call, new_call)

path.write_text(text)
PY

find sound/usb -type f \( -name '*.rej' -o -name '*.orig' \) -delete

# Sicherheitsprüfungen vor dem Bau.
grep -q 'snd_usb_add_ctrl_interface_link(chip, interface, ctrlif)' \
    sound/usb/card.c
grep -q 'struct snd_intf_to_ctrl' sound/usb/usbaudio.h
grep -q 'snd_usb_find_clock_source(chip, entity_id, fmt)' \
    sound/usb/clock.c

if grep -Rqs 'snd_usb_ctrl_intf(chip)' sound/usb; then
    echo "Abbruch: Nicht angepasster Control-Interface-Aufruf gefunden:"
    grep -Rns 'snd_usb_ctrl_intf(chip)' sound/usb
    exit 21
fi

echo
echo "4/5 – snd-usb-audio für $KERNEL bauen"
make -C "$BUILD_DIR" M="$SRC/sound/usb" clean
make -j"$(nproc)" -C "$BUILD_DIR" M="$SRC/sound/usb" modules

MODULE="$SRC/sound/usb/snd-usb-audio.ko"
[[ -s "$MODULE" ]] || {
    echo "Abbruch: snd-usb-audio.ko wurde nicht erzeugt."
    exit 30
}

VERMAGIC="$(modinfo -F vermagic "$MODULE")"
[[ "$VERMAGIC" == "$KERNEL "* ]] || {
    echo "Abbruch: Falsche Modulversion: $VERMAGIC"
    exit 31
}

echo
echo "5/5 – Modul parallel installieren"
sudo mkdir -p "$DEST"
sudo install -m 0644 "$MODULE" "$DEST/snd-usb-audio.ko"
sudo depmod -a "$KERNEL"

SELECTED="$(modinfo -k "$KERNEL" -n snd_usb_audio)"
echo "Ausgewähltes Modul: $SELECTED"

[[ "$SELECTED" == "$DEST/snd-usb-audio.ko" ]] || {
    echo "Abbruch: Das neue Modul hat keine Priorität."
    sudo rm -f "$DEST/snd-usb-audio.ko"
    sudo depmod -a "$KERNEL"
    exit 32
}

cat > "$BASE/ROLLBACK_MK2.sh" <<ROLLBACK
#!/usr/bin/env bash
set -Eeuo pipefail
sudo rm -f "$DEST/snd-usb-audio.ko"
sudo depmod -a "$KERNEL"
echo "MK2-Spezialtreiber entfernt. Neustart folgt."
sudo reboot
ROLLBACK
chmod +x "$BASE/ROLLBACK_MK2.sh"

echo
echo "ERFOLG: Spezialtreiber installiert."
echo "Rückrollskript: $BASE/ROLLBACK_MK2.sh"
echo "Bitte jetzt neu starten: sudo reboot"
