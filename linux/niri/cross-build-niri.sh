#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# OneOS Linux: cross-compile niri (with smithay-plane-alpha.patch, see build-niri.sh) on an x86_64 build host
# for an aarch64 Arch Linux ARM rootfs, using that rootfs as the sysroot. Called by
# linux/distros/gnome/build-rootfs.sh once niri's runtime packages are installed in the rootfs; also runs on
# its own: sh linux/niri/cross-build-niri.sh <rootfs> [out_dir]   ->   <out_dir>/niri
#
# Needs: rustup (target aarch64-unknown-linux-gnu, added if missing), aarch64-linux-gnu-gcc, pkg-config,
# git, and libclang for bindgen (LIBCLANG_PATH, or a libclang.so found below).
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
R=${1:?usage: cross-build-niri.sh <aarch64 rootfs> [out_dir]}
R=$(cd "$R" && pwd)
OUTD=${2:-$ROOT/out/niri}; mkdir -p "$OUTD"; OUTD=$(cd "$OUTD" && pwd)
NIRI_REF=${NIRI_REF:-v26.12}
SMITHAY_REV=${SMITHAY_REV:-907cdaa774f9d7d62a2767a4de98bd4c6780df12}
W=${NIRI_BUILD_DIR:-$ROOT/out/niri-build}
TARGET=aarch64-unknown-linux-gnu
CC_A64=${CC_AARCH64:-aarch64-linux-gnu-gcc}

[ -f "$R/usr/lib/pkgconfig/libseat.pc" ] || { echo "ERROR: $R has no niri build deps (install niri/seatd first)" >&2; exit 1; }
[ -x "$HOME/.cargo/bin/cargo" ] && PATH="$HOME/.cargo/bin:$PATH"
command -v cargo >/dev/null || { echo "ERROR: cargo not found (install rustup)" >&2; exit 1; }
command -v "$CC_A64" >/dev/null || { echo "ERROR: $CC_A64 not found" >&2; exit 1; }
rustup target list --installed 2>/dev/null | grep -qx "$TARGET" || rustup target add "$TARGET"

if [ -z "${LIBCLANG_PATH:-}" ]; then
  for c in /usr/lib/llvm-*/lib /usr/lib/x86_64-linux-gnu "$HOME"/llvm*/usr/lib/x86_64-linux-gnu /usr/lib; do
    for f in "$c"/libclang.so "$c"/libclang-*.so*; do
      [ -e "$f" ] && { LIBCLANG_PATH=$c; break 2; }
    done
  done
fi
[ -n "${LIBCLANG_PATH:-}" ] || { echo "ERROR: libclang not found (set LIBCLANG_PATH)" >&2; exit 1; }
export LIBCLANG_PATH

mkdir -p "$W" "$OUTD"
cd "$W"
[ -d niri ] || git clone -q --depth 1 --branch "$NIRI_REF" https://github.com/YaLTeR/niri.git niri
[ -d smithay ] || git clone -q --filter=blob:none https://github.com/Smithay/smithay.git smithay
sh "$HERE/apply-niri-tablet.sh" "$W/niri" "$W"
git -C smithay checkout -q -f "$SMITHAY_REV"
git -C smithay apply "$HERE/smithay-plane-alpha.patch"
if ! grep -q 'oneos: patched smithay' niri/Cargo.toml; then
  cat >> niri/Cargo.toml <<'EOT'

# oneos: patched smithay (plane alpha range, linux/niri/smithay-plane-alpha.patch)
[patch."https://github.com/Smithay/smithay.git"]
smithay = { path = "../smithay" }
smithay-drm-extras = { path = "../smithay/smithay-drm-extras" }
EOT
fi

# Link and find C libraries in the target rootfs
export PKG_CONFIG_ALLOW_CROSS=1 PKG_CONFIG_SYSROOT_DIR="$R"
export PKG_CONFIG_LIBDIR="$R/usr/lib/pkgconfig:$R/usr/share/pkgconfig"
export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_LINKER="$CC_A64"
export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_RUSTFLAGS="-C link-arg=--sysroot=$R -C link-arg=-Wl,-rpath-link,$R/usr/lib -C link-arg=-Wl,--unresolved-symbols=ignore-in-shared-libs"
export CC_aarch64_unknown_linux_gnu="$CC_A64" CFLAGS_aarch64_unknown_linux_gnu="--sysroot=$R"
export BINDGEN_EXTRA_CLANG_ARGS_aarch64_unknown_linux_gnu="--target=aarch64-linux-gnu --sysroot=$R -I$R/usr/include"
# niri's release profile keeps debuginfo; the image does not need it
export CARGO_PROFILE_RELEASE_DEBUG=false CARGO_PROFILE_RELEASE_STRIP=true

cd niri
CARGO_HOME="$W/cargo" cargo build --release --target "$TARGET" -j "${JOBS:-$(nproc)}"
install -m755 "target/$TARGET/release/niri" "$OUTD/niri"
ls -la "$OUTD/niri"
