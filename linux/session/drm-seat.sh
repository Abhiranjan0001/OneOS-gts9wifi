#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# OneOS Linux: seat setup shared by the direct-DRM compositors that enumerate devices through libudev
# (gnome.sh for Mutter, dux.sh for niri): udev database for the GPU, touch panel and pen, a rules-less udevd,
# the Turnip Vulkan ICD and switcheroo-control. Sourced with DRM_DEV set.
# shellcheck disable=SC2154

# udev database + rules-less udevd, as kde.sh does for KWin --drm: Mutter enumerates the seat through libudev/GUdev
# (ID_SEAT, ID_INPUT_*), and libinput takes the touch calibration from LIBINPUT_CALIBRATION_MATRIX.
# libudev looks tags up in the index /run/udev/tags/<tag>/<device id>, not in the data file: without
# /run/udev/tags/seat/c226:0 Mutter's seat enumeration finds no card and stops with "No GPUs found".
mkdir -p /run/udev/data /run/udev/tags/seat /run/udev/rules.d /run/oneos-empty-udev
printf 'I:1\nE:ID_SEAT=seat0\nG:seat\nQ:seat\nV:1\n' > /run/udev/data/c226:0
: > /run/udev/tags/seat/c226:0
printf 'I:1\nE:ID_SEAT=seat0\n' > /run/udev/data/c226:128
# GNOME Settings (About -> Graphics) asks switcheroo-control for the GPUs and, finding none, shows
# "Software Rendering". switcheroo-control lists render nodes that carry ID_PATH_TAG; it then hands
# DRI_PRIME=<tag> to the renderer helper, which reports the real driver (zink on Turnip).
# The tag also goes in the udev rule below: udevd's trigger rewrites this db entry and would drop it, and
# switcheroo-control starts only after that (see after udevadm settle).
_rdev=$(basename "$(readlink -f /sys/class/drm/renderD128/device 2>/dev/null)" 2>/dev/null)
_ptag=""
[ -n "$_rdev" ] && _ptag="platform-$(echo "$_rdev" | tr .: __)"
[ -n "$_ptag" ] && printf 'E:ID_PATH_TAG=%s\n' "$_ptag" >> /run/udev/data/c226:128
PTAG_RULE=""
[ -n "$_ptag" ] && PTAG_RULE="SUBSYSTEM==\"drm\", KERNEL==\"renderD128\", ENV{ID_PATH_TAG}=\"$_ptag\""
for _dev in "$TOUCH_DEV" "${PEN_DEV:-}"; do
  [ -n "$_dev" ] && [ -c "$_dev" ] || continue
  grant_guest_dev "$_dev"
  _mn=$(stat -c '%t:%T' "$_dev" 2>/dev/null || true)
  [ -n "$_mn" ] || continue
  _kind=ID_INPUT_TOUCHSCREEN; [ "$_dev" = "${PEN_DEV:-}" ] && _kind=ID_INPUT_TABLET
  _id="c$((0x${_mn%%:*})):$((0x${_mn##*:}))"
  # libinput reads the calibration from the udev data too (rules are not applied by our udevd): the touch panel
  # and the pen report the panel's portrait frame, the matrix maps them to the landscape output.
  _mat=${INPUT_TOUCH_LIBINPUT_MATRIX:-}
  [ "$_dev" = "${PEN_DEV:-}" ] && _mat=${INPUT_PEN_LIBINPUT_MATRIX:-${INPUT_TOUCH_LIBINPUT_MATRIX:-}}
  {
    printf 'I:1\nE:ID_INPUT=1\nE:%s=1\nE:ID_SEAT=seat0\n' "$_kind"
    [ -n "$_mat" ] && printf 'E:LIBINPUT_CALIBRATION_MATRIX=%s\n' "$_mat"
    printf 'G:seat\nQ:seat\nV:1\n'
  } > "/run/udev/data/$_id"
  : > "/run/udev/tags/seat/$_id"
done
if [ -x /usr/lib/systemd/systemd-udevd ] && ! pidof systemd-udevd >/dev/null 2>&1; then
  [ -d /usr/lib/udev/rules.d ] && mount --bind /run/oneos-empty-udev /usr/lib/udev/rules.d 2>/dev/null || true
  [ -d /etc/udev/rules.d ] && mount --bind /run/oneos-empty-udev /etc/udev/rules.d 2>/dev/null || true
  TOUCH_MAT_RULE=""
  [ -n "${INPUT_TOUCH_LIBINPUT_MATRIX:-}" ] && TOUCH_MAT_RULE=", ENV{LIBINPUT_CALIBRATION_MATRIX}=\"${INPUT_TOUCH_LIBINPUT_MATRIX}\""
  cat > /run/udev/rules.d/10-oneos-seat.rules <<UDEVR
SUBSYSTEM=="drm", ENV{ID_SEAT}="seat0", TAG+="seat"
${PTAG_RULE}
SUBSYSTEM=="input", KERNEL=="event*", ENV{ID_SEAT}="seat0", TAG+="seat", IMPORT{builtin}="input_id"
SUBSYSTEM=="input", ATTRS{name}=="${INPUT_TOUCH_NAME:-sec_touchscreen}", ENV{ID_SEAT}="seat0", ENV{ID_INPUT}="1", ENV{ID_INPUT_TOUCHSCREEN}="1"${TOUCH_MAT_RULE}
SUBSYSTEM=="input", ATTRS{name}=="${INPUT_PEN_NAME:-sec_e-pen}", ENV{ID_SEAT}="seat0", ENV{ID_INPUT}="1", ENV{ID_INPUT_TABLET}="1"
# The DeX virtual pointer and touchpad (oneos-hwd) go on their own seat, so Mutter stays in touch mode:
# with a pointer on seat0 it turns off auto-rotation and the on-screen keyboard auto-show. ONEOS_DEX_SEAT=seat0 keeps them.
SUBSYSTEM=="input", ATTRS{name}=="OneOS DeX *", ENV{ID_SEAT}="${ONEOS_DEX_SEAT:-oneos-dex}", ENV{ID_INPUT}="1"
SUBSYSTEM=="input", ATTRS{name}=="OneOS DeX Touchpad", ENV{ID_INPUT_TOUCHPAD}="1"
UDEVR
  /usr/lib/systemd/systemd-udevd --daemon > /tmp/udevd.log 2>&1 || true
  udevadm trigger --action=add --subsystem-match=drm --subsystem-match=input 2>/dev/null || true
  udevadm settle --timeout=3 2>/dev/null || true
fi
# The session's Vulkan driver (Turnip) lives outside the loader's search path and is found only through
# VK_DRIVER_FILES. GNOME Settings runs its renderer helper with just DISPLAY, WAYLAND_DISPLAY and
# XDG_RUNTIME_DIR, so there Zink finds no Vulkan driver, Mesa falls back to llvmpipe and About says
# "Software Rendering". Any program started with a cleaned environment hits the same. Register the
# driver where the loader looks by default; Mesa then picks Zink on its own.
mkdir -p /etc/vulkan/icd.d
case "${VK_DRIVER_FILES:-}" in
  /opt/turnip/*.json)
    [ -f "$VK_DRIVER_FILES" ] && ln -sfn "$VK_DRIVER_FILES" /etc/vulkan/icd.d/oneos-turnip.json ;;
  *) rm -f /etc/vulkan/icd.d/oneos-turnip.json ;;
esac
# After udevd's rewrite: put the GPU tag back if it is gone, then start switcheroo-control.
if [ -n "$_ptag" ] && ! grep -q '^E:ID_PATH_TAG=' /run/udev/data/c226:128 2>/dev/null; then
  printf 'E:ID_PATH_TAG=%s\n' "$_ptag" >> /run/udev/data/c226:128
fi
if [ -x /usr/lib/switcheroo-control ] && ! pidof switcheroo-control >/dev/null 2>&1; then
  ( n=0; while [ $n -lt 50 ] && [ ! -S /run/dbus/system_bus_socket ]; do n=$((n + 1)); sleep 0.2; done
    echo "GPU tag: $(grep ID_PATH_TAG /run/udev/data/c226:128 2>/dev/null)"
    exec /usr/lib/switcheroo-control ) </dev/null > /tmp/switcheroo.log 2>&1 &
fi
# Auto-brightness (oneos-hwd follows the light sensor; it reads ~/.config/oneos-autobrightness, 0 = off,
# when it starts). ONEOS_AUTOBRIGHTNESS=0 or 1 in user.env sets it from One UI, where the image is not
# reachable; unset leaves the toggle in OneOS Settings as it is.
case "${ONEOS_AUTOBRIGHTNESS:-}" in
  0|1)
    _abh=/home/${ONEOS_USER:-x400}
    if [ -d "$_abh" ]; then
      mkdir -p "$_abh/.config"
      echo "$ONEOS_AUTOBRIGHTNESS" > "$_abh/.config/oneos-autobrightness"
      chown "$(stat -c %u:%g "$_abh")" "$_abh/.config/oneos-autobrightness" 2>/dev/null || true
    fi ;;
esac
