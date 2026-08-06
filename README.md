# Numark Party Mix MKII Linux Audio Fix

Backport of the Linux ALSA multiple-control-interface fix for the Numark Party Mix MKII USB audio interface.

> [!WARNING]
> This is an unofficial community fix. It is not provided or supported by Numark, Mixxx, Linux Mint, Ubuntu, or the Linux kernel project.

## Problem

On affected Linux 5.15 systems, the MIDI controls work, but the integrated four-channel USB audio interface is not registered.

Typical kernel message:

```text
3:1 : bogus bTerminalLink 1
```

The controller is then missing from:

```bash
aplay -l
```

USB device:

```text
15e4:003d Numark Party Mix MKII
```

## Confirmed test system

- Linux Mint 21.3 Virginia
- Ubuntu 22.04 Jammy base
- Kernel `5.15.0-187-generic`
- Architecture `amd64`
- Mixxx 2.5.x
- Secure Boot disabled

The current installer intentionally accepts only the exact tested kernel version.

## What the installer does

The installer:

1. extracts the Ubuntu Linux 5.15 source package;
2. applies the upstream ALSA multiple-control-interface patch;
3. adapts two conflicting sections for the Ubuntu 5.15 source tree;
4. builds only `snd-usb-audio`;
5. installs the custom module under:

```text
/lib/modules/5.15.0-187-generic/updates/mk2/
```

The distribution's original module is not overwritten.

## Requirements

Connect the Numark Party Mix MKII, then install the build requirements:

```bash
sudo apt update
sudo apt install -y \
  build-essential bc bison flex libelf-dev libssl-dev \
  linux-source-5.15.0 wget patch \
  linux-headers-$(uname -r)
```

## Installation

```bash
git clone https://github.com/phasekeeper/numark-party-mix-mkii-linux-audio-fix.git
cd numark-party-mix-mkii-linux-audio-fix
chmod +x install.sh verify.sh uninstall.sh
./install.sh
sudo reboot
```

## Verification

After reboot:

```bash
./verify.sh
```

Manual checks:

```bash
modinfo -n snd_usb_audio
aplay -l
journalctl -k -b | grep -iE \
  '15e4|003d|party mix|snd-usb-audio|bTerminalLink'
```

Expected module path:

```text
/lib/modules/5.15.0-187-generic/updates/mk2/snd-usb-audio.ko
```

Expected ALSA device:

```text
Party Mix MKII
```

The message `bogus bTerminalLink 1` should no longer appear.

## Mixxx configuration

Use:

- Sample rate: `48000 Hz`
- Main device: `Party Mix MKII: USB Audio`
- Main channels: `1-2`
- Headphones device: `Party Mix MKII: USB Audio`
- Headphones channels: `3-4`

The ALSA card number, such as `hw:1,0`, can differ between systems.

## Uninstall

```bash
./uninstall.sh
sudo reboot
```

The installer also creates a kernel-specific `ROLLBACK_MK2.sh`.

## Kernel updates

The compiled module is valid only for the exact kernel for which it was built.

After changing kernels, rebuild the module for the new kernel. Never copy the compiled `.ko` file between different kernel versions.

## Upstream basis

This repository backports Linux kernel commit:

```text
6aa8700150f7dc62f60b4cf5b1624e2e3d9ed78e
ALSA: usb-audio: Support multiple control interfaces
```

## Confirmed working

- MIDI controls
- Main stereo output
- Headphone cue output
- Four-channel USB audio detection

## License

GPL-2.0-only. See `LICENSE`.
