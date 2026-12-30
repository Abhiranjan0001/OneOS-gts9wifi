#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# OneOS Linux: build stevia (Phosh's on-screen keyboard, GPL-3.0-or-later) with stevia-non-phoc.patch, which
# makes phoc's zphoc_device_state_v1 and the clipboard protocol optional so it runs on niri (Dux). Builds
# natively for aarch64 inside an Arch Linux ARM rootfs through qemu-user (x86_64 host, as root), or directly
# on the device in the guest. Output: <out_dir>/phosh-osk-stevia, staged at linux/stevia/phosh-osk-stevia and
# installed by guest_start.sh as /usr/local/bin/phosh-osk-stevia. Dux uses it with ONEOS_DUX_OSK=stevia.
# Usage: sudo bash linux/stevia/build-stevia.sh <rootfs> [out_dir]
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
R=$(cd "${1:?usage: build-stevia.sh <aarch64 rootfs> [out_dir]}" && pwd)
OUT=${2:-$ROOT/out/stevia}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
STEVIA_REF=${STEVIA_REF:-v0.59.0}
W="$R/tmp/stevia-build"
QEMU=""
if [ "$(uname -m)" != aarch64 ]; then
  QEMU=$(command -v qemu-aarch64-static) || { echo "ERROR: qemu-aarch64-static needed on a non-arm64 host" >&2; exit 1; }
  cp -L "$QEMU" "$R/usr/bin/qemu-aarch64-static"
fi
mv "$R/etc/resolv.conf" "$R/etc/resolv.conf.oneos-keep" 2>/dev/null || true
cp /etc/resolv.conf "$R/etc/resolv.conf"
for m in proc sys dev dev/pts; do mount --bind "/$m" "$R/$m"; done
cleanup() {
  for m in dev/pts dev sys proc; do umount -l "$R/$m" 2>/dev/null || true; done
  rm -f "$R/etc/resolv.conf"; mv "$R/etc/resolv.conf.oneos-keep" "$R/etc/resolv.conf" 2>/dev/null || true
  [ -n "$QEMU" ] && rm -f "$R/usr/bin/qemu-aarch64-static"
  rm -rf "$W"
}
trap cleanup EXIT
rm -rf "$W"
git -c advice.detachedHead=false clone -q --depth 1 --branch "$STEVIA_REF" https://gitlab.gnome.org/World/Phosh/stevia.git "$W"
patch -d "$W" -Np1 < "$HERE/stevia-non-phoc.patch"
# Arch Linux ARM has no gmobile package: let meson build it as a subproject
mkdir -p "$W/subprojects"
printf '%s\n' '[wrap-git]' 'url = https://gitlab.gnome.org/World/Phosh/gmobile.git' "revision = ${GMOBILE_REF:-v0.7.5}" \
  'depth = 1' '' '[provide]' 'gmobile = gmobile_dep' > "$W/subprojects/gmobile.wrap"
chroot "$R" /usr/bin/env LC_ALL=C PATH=/usr/bin:/usr/sbin sh -ec '
  pgrep -x pacman >/dev/null 2>&1 || rm -f /var/lib/pacman/db.lck
  pacman -S --noconfirm --needed --disable-download-timeout base-devel git meson ninja glib2-devel gnome-desktop feedbackd \
      libhandy hunspell json-glib gst-plugins-base-libs libsoup3 wayland-protocols gsettings-desktop-schemas dconf
  cd /tmp/stevia-build
  meson setup build --prefix=/usr --buildtype=release -Dtests=false -Dgtk_doc=false -Dman=false \
      -Duim=disabled -Dgovarnam=disabled -Dgmobile:examples=false -Dgmobile:tests=false \
      -Dgmobile:introspection=false -Dgmobile:vapi=false -Dgmobile:gtk_doc=false -Dgmobile:man=false
  ninja -C build src/phosh-osk-stevia
'
install -m755 "$W/build/src/phosh-osk-stevia" "$OUT/phosh-osk-stevia"
ls -la "$OUT/phosh-osk-stevia"
