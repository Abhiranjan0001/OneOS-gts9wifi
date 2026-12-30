#!/bin/sh
# OneOS Linux: reproducible Arch Linux ARM (aarch64) + GNOME (gnome-shell/Mutter on KMS) + stock Mesa (Zink/Turnip)
# rootfs builder for direct DRM/KMS devices (DISPLAY_BACKEND=drm: Galaxy Tab S9, Galaxy S25).
# Made from linux/distros/plasma-mobile/build-rootfs.sh: same base, Mesa, PipeWire and Knox KDP fixes, GNOME instead
# of Plasma. The guest binaries, Turnip and FFmpeg of the Plasma Mobile stage work unchanged (same Arch userland).
# Outputs a standalone direct-RW ext4 image: out/gnome-rootfs.ext4 + out/gnome-packages.lock.
# Usage: sh linux/distros/gnome/build-rootfs.sh [--no-image] [--erofs|--ext4] [--gzip]
set -eu

ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
PMDIR="$ROOT/linux/distros/gnome"
# shellcheck disable=SC1091
. "$PMDIR/VERSIONS.env"

NO_IMAGE=0
USE_EROFS=0
DO_GZIP=0
while [ $# -gt 0 ]; do
    case "$1" in
        --no-image) NO_IMAGE=1 ;;
        --erofs)    USE_EROFS=1 ;;
        --ext4)     USE_EROFS=0 ;;
        --gzip)     DO_GZIP=1 ;;
        *) echo "unknown option: $1" >&2; exit 2 ;;
    esac
    shift
done

OUT="$ROOT/out"
CACHE="$OUT/arch-cache"
R="$OUT/gnome-rootfs"
IMG_EXT4="$OUT/gnome-rootfs.ext4"
IMG_EROFS="$OUT/gnome-rootfs.erofs"
TAR="$CACHE/ArchLinuxARM-aarch64-latest.tar.gz"
mkdir -p "$OUT" "$CACHE"

command -v qemu-aarch64-static >/dev/null || { echo "ERROR: install qemu-user-static" >&2; exit 1; }
command -v mkfs.ext4 >/dev/null || { echo "ERROR: install e2fsprogs" >&2; exit 1; }

if [ ! -f "$TAR" ]; then
    echo "== Downloading Arch Linux ARM aarch64 tarball..."
    curl -fL --retry 3 -o "$TAR.tmp" "$ALARM_URL"
    mv "$TAR.tmp" "$TAR"
fi

umnt() {
    for m in dev/pts dev sys proc; do
        mountpoint -q "$R/$m" 2>/dev/null && { sudo umount -l "$R/$m" 2>/dev/null || true; }
    done
    return 0
}
trap umnt EXIT

echo "== Extracting fresh base into $R"
umnt
sudo rm -rf "$R"
sudo mkdir -p "$R"
if command -v bsdtar >/dev/null; then
    sudo bsdtar -xpf "$TAR" -C "$R"
else
    sudo tar --numeric-owner -xpf "$TAR" -C "$R"
fi

sudo cp -L "$(command -v qemu-aarch64-static)" "$R/usr/bin/qemu-aarch64-static"
sudo rm -f "$R/etc/resolv.conf"
sudo cp /etc/resolv.conf "$R/etc/resolv.conf"
for m in proc sys dev; do sudo mount --bind "/$m" "$R/$m"; done
sudo mount --bind /dev/pts "$R/dev/pts"

# Remove kernel/firmware packages we don't use inside Android chroot
sudo chroot "$R" /usr/bin/env LC_ALL=C sh -c '
    set -eu
    pacman-key --init
    pacman-key --populate archlinuxarm
    sed -i "s/^CheckSpace/#CheckSpace/" /etc/pacman.conf
    # The GeoIP mirror alone times out on big packages (firefox, llvm-libs, webkitgtk): add fixed mirrors after it
    grep -q "^Server = http://eu.mirror.archlinuxarm.org" /etc/pacman.d/mirrorlist || printf "%s\n" \
        "Server = http://eu.mirror.archlinuxarm.org/\$arch/\$repo" \
        "Server = http://de.mirror.archlinuxarm.org/\$arch/\$repo" \
        "Server = http://dk.mirror.archlinuxarm.org/\$arch/\$repo" \
        "Server = http://fl.us.mirror.archlinuxarm.org/\$arch/\$repo" >> /etc/pacman.d/mirrorlist
    sed -i "s/^#\?ParallelDownloads.*/ParallelDownloads = 3/" /etc/pacman.conf
    grep -q "^DisableSandbox" /etc/pacman.conf || sed -i "/^\[options\]/a DisableSandbox" /etc/pacman.conf
    for p in $(pacman -Qq | grep -E "^(linux-aarch64|linux-firmware)" || true); do
        pacman -Rdd --noconfirm "$p" || true
    done
    n=0; until pacman -Syu --noconfirm --disable-download-timeout; do n=$((n + 1)); [ $n -lt 3 ] || exit 1; echo "== pacman -Syu failed, retry $n"; sleep 5; done
'

PKGS=$(grep -v -E '^\s*(#|$)' "$PMDIR/PACKAGES" | tr '\n' ' ')
echo "== Installing GNOME packages..."
sudo chroot "$R" /usr/bin/env LC_ALL=C sh -c "
    set -eu
    n=0; until pacman -S --noconfirm --needed --disable-download-timeout $PKGS; do n=\$((n + 1)); [ \$n -lt 3 ] || exit 1; echo \"== pacman -S failed, retry \$n\"; sleep 5; done
    # Strip SUID/SGID from helper binaries (Samsung Knox KDP panics the hypervisor with WPON
    # if an unprivileged UID executes any SUID/SGID binary such as utempter or chrome-sandbox)
    # and write the O(1) runtime stamp so first boot does not walk the filesystem again.
    find /usr/bin /usr/lib /opt -xdev -type f \( -perm -4000 -o -perm -2000 \) -exec chmod a-s {} + 2>/dev/null || true
    : > /var/lib/oneos-kdp-nosuid.stamp
"

# niri for the Dux Shell session, with the Samsung SDE plane-alpha fix (linux/niri/smithay-plane-alpha.patch):
# Arch's niri cannot light the panel on the Tab S9. Cross-compiled on this host against the rootfs
# (about 15 minutes on 4 cores; cached in out/niri-build), installed as /usr/local/bin/niri, ahead of
# /usr/bin/niri in PATH. NIRI_PATCHED=0 skips it (the session then fails on SDE panels).
if [ "${NIRI_PATCHED:-1}" != 0 ] && [ -x "$R/usr/bin/niri" ]; then
    echo "== Building patched niri..."
    sh "$ROOT/linux/niri/cross-build-niri.sh" "$R" "$OUT/niri"
    sudo install -D -m755 "$OUT/niri/niri" "$R/usr/local/bin/niri"
fi

# WirePlumber & on-screen keyboard config
sudo mkdir -p "$R/etc/wireplumber/wireplumber.conf.d" "$R/etc/xdg" "$R/etc/pacman.d/hooks"
for d in "$ROOT"/linux/services/*/image-conf; do
    [ -d "$d" ] || continue
    sudo cp "$d"/*.conf "$R/etc/wireplumber/wireplumber.conf.d/"
done
for hk in "$ROOT"/linux/distros/arch/hooks/*.hook; do
    [ -f "$hk" ] && sudo cp "$hk" "$R/etc/pacman.d/hooks/"
done
# Firefox: hardware video decoding through the patched FFmpeg (V4L2-M2M), desktop UI
if [ -d "$R/usr/lib/firefox" ]; then
    sudo mkdir -p "$R/usr/lib/firefox/defaults/pref"
    printf '%s\n' \
        'pref("media.hardware-video-decoding.enabled", true);' \
        'pref("media.hardware-video-decoding.force-enabled", true);' \
        'pref("media.ffmpeg.vaapi.enabled", false);' \
        'pref("media.rdd-ffmpeg.enabled", true);' \
        'pref("widget.dmabuf.force-enabled", true);' \
        'pref("gfx.webrender.all", true);' | sudo tee "$R/usr/lib/firefox/defaults/pref/oneos-video.js" >/dev/null
fi

# Disable PipeWire module.rt so xdg-desktop-portal RTTimeUSecMax=0 never sets RLIMIT_RTTIME=0
# (which causes Android GKI kernels to SIGKILL PipeWire clients like plasma-camera via posix_cpu_timers_work).
for _pw_dir in client.conf.d client-rt.conf.d pipewire.conf.d pipewire-pulse.conf.d minimal.conf.d filter-chain.conf.d; do
    sudo mkdir -p "$R/etc/pipewire/$_pw_dir"
    printf '%s\n' \
        '# OneOS Linux: disable module.rt so xdg-desktop-portal RTTimeUSecMax=0 never sets RLIMIT_RTTIME=0' \
        'context.properties = {' \
        '    module.rt = false' \
        '}' | sudo tee "$R/etc/pipewire/$_pw_dir/99-oneos-no-rt-rlimit.conf" >/dev/null
    sudo chmod 644 "$R/etc/pipewire/$_pw_dir/99-oneos-no-rt-rlimit.conf"
done

# GJS OSK: a fuller on-screen keyboard than GNOME's (number row, arrows, modifiers, resizable)
if [ -n "${GJSOSK_URL:-}" ]; then
    _osk_zip="$OUT/gjsosk.zip"
    [ -f "$_osk_zip" ] && echo "$GJSOSK_SHA256  $_osk_zip" | sha256sum -c --quiet - 2>/dev/null || curl -fL --retry 3 -o "$_osk_zip" "$GJSOSK_URL"
    echo "$GJSOSK_SHA256  $_osk_zip" | sha256sum -c --quiet - || { echo "ERROR: GJS OSK checksum mismatch" >&2; exit 1; }
    _osk_dir="$R/usr/share/gnome-shell/extensions/gjsosk@vishram1123.com"
    sudo rm -rf "$_osk_dir" && sudo mkdir -p "$_osk_dir"
    sudo bsdtar -xf "$_osk_zip" -C "$_osk_dir"
    sudo chroot "$R" /usr/bin/env LC_ALL=C glib-compile-schemas /usr/share/gnome-shell/extensions/gjsosk@vishram1123.com/schemas
    sudo chmod -R a+rX "$_osk_dir"
fi

# fakeroot over TCP in /usr/local (ahead of /usr/bin in PATH; pacman's fakeroot package stays as it is), so
# makepkg and yay work: the Android kernel has no SysV IPC, which the stock fakeroot needs.
if [ -n "${FAKEROOT_TCP_URL:-}" ]; then
    _fr_tar="$OUT/$(basename "$FAKEROOT_TCP_URL")"
    [ -f "$_fr_tar" ] && echo "$FAKEROOT_TCP_SHA256  $_fr_tar" | sha256sum -c --quiet - 2>/dev/null || curl -fL --retry 3 -o "$_fr_tar" "$FAKEROOT_TCP_URL"
    echo "$FAKEROOT_TCP_SHA256  $_fr_tar" | sha256sum -c --quiet - || { echo "ERROR: fakeroot checksum mismatch" >&2; exit 1; }
    sudo rm -rf "$R/tmp/fakeroot-build" && sudo mkdir -p "$R/tmp/fakeroot-build"
    sudo tar -xf "$_fr_tar" -C "$R/tmp/fakeroot-build" --strip-components=1
    sudo chroot "$R" /usr/bin/env LC_ALL=C sh -ec '
        cd /tmp/fakeroot-build
        [ -x configure ] || ./bootstrap
        ./configure --prefix=/usr/local --libdir=/usr/local/lib/libfakeroot --disable-static --with-ipc=tcp
        make -j"$(nproc)"
        make install
        [ "$(/usr/local/bin/fakeroot -- id -u)" = 0 ]'
    sudo rm -rf "$R/tmp/fakeroot-build"
fi

# GNOME system defaults (dconf): touch-first tablet, no suspend (OneOS returns to One UI instead)
sudo mkdir -p "$R/etc/dconf/profile" "$R/etc/dconf/db/local.d"
printf 'user-db:user\nsystem-db:local\n' | sudo tee "$R/etc/dconf/profile/user" >/dev/null
printf '%s\n' \
    '[org/gnome/desktop/a11y/applications]' 'screen-keyboard-enabled=true' '' \
    '[org/gnome/mutter]' "experimental-features=['scale-monitor-framebuffer', 'xwayland-native-scaling']" '' \
    '[org/gnome/settings-daemon/plugins/power]' "sleep-inactive-ac-type='nothing'" "sleep-inactive-battery-type='nothing'" '' \
    '[org/gnome/shell]' "enabled-extensions=['gjsosk@vishram1123.com']" '' \
    '[org/gnome/desktop/interface]' 'show-battery-percentage=true' | sudo tee "$R/etc/dconf/db/local.d/00-oneos" >/dev/null
sudo chroot "$R" /usr/bin/env LC_ALL=C dconf update

# Locale & hostname
sudo sed -i 's/^# *en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' "$R/etc/locale.gen"
printf 'LANG=en_US.UTF-8\n' | sudo tee "$R/etc/locale.conf" >/dev/null
printf 'gnome\n' | sudo tee "$R/etc/hostname" >/dev/null
sudo chroot "$R" /usr/bin/env LC_ALL=C locale-gen

# Lockfile
sudo chroot "$R" /usr/bin/env LC_ALL=C pacman -Q | tee "$OUT/gnome-packages.lock" >/dev/null
echo "== Recorded $(wc -l < "$OUT/gnome-packages.lock") packages in $OUT/gnome-packages.lock"

# Clean caches
sudo chroot "$R" /usr/bin/env LC_ALL=C sh -c 'rm -rf /var/cache/pacman/pkg/* /tmp/* /var/tmp/*'
umnt
sudo rm -f "$R/usr/bin/qemu-aarch64-static" "$R/etc/resolv.conf"
sudo ln -s /run/NetworkManager/resolv.conf "$R/etc/resolv.conf"

[ "$NO_IMAGE" = 1 ] && exit 0

if [ "$USE_EROFS" = 1 ]; then
    echo "== Packing EROFS image $IMG_EROFS"
    sudo rm -f "$IMG_EROFS"
    sudo mkfs.erofs -zlz4hc,6 -C65536 -b4096 -T"${SOURCE_DATE_EPOCH}" -L gnmroot "$IMG_EROFS" "$R"
    sudo chown "$(id -u):$(id -g)" "$IMG_EROFS"
    IMG_OUT="$IMG_EROFS"
else
    echo "== Packing direct-RW ext4 image $IMG_EXT4 ($SIZE)"
    sudo rm -f "$IMG_EXT4"
    sudo truncate -s "$SIZE" "$IMG_EXT4"
    sudo E2FSPROGS_FAKE_TIME="${SOURCE_DATE_EPOCH}" mkfs.ext4 -q -F -L gnmroot -U "${EXT4_UUID:-6f6e656f-7370-4d00-8000-000000000002}" -d "$R" "$IMG_EXT4"
    sudo chown "$(id -u):$(id -g)" "$IMG_EXT4"
    IMG_OUT="$IMG_EXT4"
fi
(cd "$OUT" && sha256sum "$(basename "$IMG_OUT")") > "${IMG_OUT}.sha256"
ls -lh "$IMG_OUT" "${IMG_OUT}.sha256"
if [ "$DO_GZIP" = 1 ]; then
    echo "== Compressing release image ${IMG_OUT}.gz (deterministic gzip -n) ..."
    gzip -n -c "$IMG_OUT" > "${IMG_OUT}.gz.tmp"
    mv -f "${IMG_OUT}.gz.tmp" "${IMG_OUT}.gz"
    (cd "$OUT" && sha256sum "$(basename "$IMG_OUT").gz") > "${IMG_OUT}.gz.sha256"
    ls -lh "${IMG_OUT}.gz" "${IMG_OUT}.gz.sha256"
fi
