#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# OneOS Linux: build niri with a Smithay patch for Qualcomm's downstream SDE display driver, natively on an
# aarch64 Arch Linux ARM guest (or any aarch64 Arch). Installs /usr/local/bin/niri, which the Dux session
# (linux/session/dux.sh) finds before the distro's /usr/bin/niri.
#
# Why: the SDE driver gives the plane "alpha" property a 0..255 range; Smithay writes 0..0xffff, the kernel
# rejects the value (EINVAL) and niri never lights the panel. smithay-plane-alpha.patch scales alpha to the
# range the driver reports.
#
# Usage (as root in the guest): sh build-niri.sh [workdir]
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
NIRI_REF=${NIRI_REF:-v26.12}
# The Smithay revision niri $NIRI_REF pins in its Cargo.lock
SMITHAY_REV=${SMITHAY_REV:-907cdaa774f9d7d62a2767a4de98bd4c6780df12}
W=${1:-/var/cache/oneos-niri-build}
JOBS=${JOBS:-$(nproc)}

pacman -S --noconfirm --needed rust clang pkgconf git base-devel \
  libinput libxkbcommon mesa libdisplay-info libpipewire seatd pango cairo systemd-libs >/dev/null

mkdir -p "$W"
cd "$W"
if [ ! -d niri ]; then
  git clone -q --depth 1 --branch "$NIRI_REF" https://github.com/YaLTeR/niri.git niri
fi
if [ ! -d smithay ]; then
  git clone -q --filter=blob:none https://github.com/Smithay/smithay.git smithay
fi
sh "$HERE/apply-niri-tablet.sh" "$W/niri" "$W"
git -C smithay checkout -q -f "$SMITHAY_REV"
git -C smithay apply "$HERE/smithay-plane-alpha.patch"

cd niri
if ! grep -q 'oneos: patched smithay' Cargo.toml; then
  cat >> Cargo.toml <<'EOT'

# oneos: patched smithay (plane alpha range, linux/niri/smithay-plane-alpha.patch)
[patch."https://github.com/Smithay/smithay.git"]
smithay = { path = "../smithay" }
smithay-drm-extras = { path = "../smithay/smithay-drm-extras" }
EOT
fi
CARGO_HOME="$W/cargo" cargo build --release -j "$JOBS"
install -Dm755 target/release/niri /usr/local/bin/niri
/usr/local/bin/niri --version
