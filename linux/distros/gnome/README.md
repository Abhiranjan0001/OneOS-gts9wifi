# OneOS Linux: GNOME image

Arch Linux ARM (aarch64) with GNOME Shell, the desktop the gts9wifi Fedora port uses, for devices that drive the
panel directly (`DISPLAY_BACKEND=drm`: Galaxy Tab S9, Galaxy S25). It still runs on One UI's kernel through the same
OneOS bridges as the Plasma image; only the desktop changes.

## Build (WSL or Linux, needs sudo and qemu-user-static with binfmt)

    sh linux/distros/gnome/build-rootfs.sh --gzip     # out/gnome-rootfs.ext4(.gz) + .sha256

The stage (guest binaries, Turnip, FFmpeg, host bridges) is the Plasma Mobile one: build it with
`linux/distros/plasma-mobile/build-all.sh --skip-rootfs` and `linux/common/pack-stage.sh` as usual.

## Install

Import `gnome-rootfs.ext4` in the OneOS Linux app (a file name containing "gnome" selects the GNOME distro), then pick
**GNOME** as the desktop. From a PC: `sh linux/common/set-de.sh gnome`.

## How the session works (linux/session/gnome.sh)

- Mutter only drives KMS through logind. `oneos-hwd --system` answers `org.freedesktop.login1` `TakeControl` and
  `TakeDevice` (DRM 226 and input 13 nodes only), and the session writes the sd-login files of session `c1` in
  `/run/systemd`, so `gnome-shell --wayland --display-server` finds its seat without systemd-logind.
- udev: the same rules-less udevd and seat rules as KWin's DRM mode; the touch calibration matrix reaches libinput
  through `LIBINPUT_CALIBRATION_MATRIX`.
- `drm_filter_virtual.so` hides Qualcomm's writeback Virtual-1/2 connectors, as for KWin.
- Output rotation, scale (`DISPLAY_SCALE_GNOME`) and refresh are set with `gdctl` once the shell is up.
- GNOME Settings Daemon plugins start directly (no gnome-session); gsd-power stays off because oneos-hwd owns the
  backlight, auto-brightness and the power key.

## Not tested on hardware yet

Things to look at first on the device: `/tmp/gnome-shell.log` (KMS and GBM on zink), `/tmp/oneos-hwd-sys.log`
(`login1: TakeDevice` lines), `/tmp/gdctl.log`, and whether touch lands where the finger is.
