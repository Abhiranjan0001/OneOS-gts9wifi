#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# OneOS Linux: GNOME Shell (Mutter native KMS backend) launcher, direct DRM devices only (DISPLAY_BACKEND=drm).
# Sourced by linux/common/session-inner.sh after linux/session/common.sh.
#
# Mutter, unlike KWin, only runs on KMS through logind: it looks its session up in /run/systemd (sd-login), then calls
# org.freedesktop.login1 TakeControl/TakeDevice for /dev/dri/card0 and every evdev node. oneos-hwd --system serves
# that login1 API, and this script writes the sd-login state files for session c1 of the desktop user.
# shellcheck disable=SC2154

echo "x400: desktop environment = GNOME (gnome-shell, Mutter native KMS on ${DISPLAY_DRM_DEV:-/dev/dri/card0})" >> /tmp/gpu-choice.txt
if [ "${DISPLAY_BACKEND:-wlhost}" != drm ]; then
  echo "oneos-linux: GNOME needs DISPLAY_BACKEND=drm (this device profile uses ${DISPLAY_BACKEND:-wlhost})" >&2
  exit 1
fi
command -v gnome-shell >/dev/null 2>&1 || { echo "oneos-linux: gnome-shell is not installed in this image (build linux/distros/gnome)" >&2; exit 1; }

grp radio

DRM_OUT=${DISPLAY_DRM_OUTPUT:-DSI-1}
DRM_DEV=${DISPLAY_DRM_DEV:-/dev/dri/card0}
grant_guest_dev "$DRM_DEV"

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

# login1 (TakeControl/TakeDevice) from oneos-hwd, before gnome-shell starts
if [ -x /tmp/x400/sensors/oneos-hwd ] && [ -S /run/dbus/system_bus_socket ] && ! pgrep -f 'oneos-hwd --system' >/dev/null 2>&1; then
  n=0; while [ $n -lt 20 ] && [ ! -S /run/x400-hw/hw.sock ]; do sleep 0.1; n=$((n + 1)); done
  if [ -S /run/x400-hw/hw.sock ]; then
    /tmp/x400/sensors/oneos-hwd --system --socket /run/x400-hw/hw.sock </dev/null > /tmp/oneos-hwd-sys.log 2>&1 &
    sleep 0.3
  fi
fi

# sd-login state for session c1 (what systemd-logind would write); Mutter finds its session through sd_uid_get_display
mkdir -p /run/systemd/sessions /run/systemd/users /run/systemd/seats
printf 'UID=%s\nUSER=%s\nACTIVE=1\nIS_DISPLAY=1\nSTATE=active\nREMOTE=0\nTYPE=wayland\nORIGINAL_TYPE=wayland\nCLASS=user\nSEAT=seat0\nVTNR=1\nSERVICE=oneos\nDESKTOP=GNOME\n' \
  "$UIDN" "$U" > /run/systemd/sessions/c1
printf 'NAME=%s\nSTATE=active\nRUNTIME=%s\nDISPLAY=c1\nSESSIONS=c1\nSEATS=seat0\nACTIVE_SESSIONS=c1\nACTIVE_SEATS=seat0\nONLINE_SESSIONS=c1\nONLINE_SEATS=seat0\n' \
  "$U" "$XDG_RUNTIME_DIR" > "/run/systemd/users/$UIDN"
printf 'IS_SEAT0=1\nCAN_MULTI_SESSION=1\nCAN_TTY=0\nCAN_GRAPHICAL=1\nACTIVE=c1\nACTIVE_UID=%s\nSESSIONS=c1\nUIDS=%s\n' \
  "$UIDN" "$UIDN" > /run/systemd/seats/seat0
export XDG_SESSION_ID=c1 XDG_SEAT=seat0 XDG_VTNR=1 XDG_SESSION_CLASS=user

# GNOME defaults for a touch tablet, set once per user (gsettings over the session bus)
GS_STAMP="$UH/.config/oneos-gnome-defaults"
if [ ! -f "$GS_STAMP" ] && command -v gsettings >/dev/null 2>&1; then
  {
    as_user gsettings set org.gnome.desktop.a11y.applications screen-keyboard-enabled true
    as_user gsettings set org.gnome.mutter experimental-features "['scale-monitor-framebuffer', 'xwayland-native-scaling']"
    as_user gsettings set org.gnome.desktop.interface show-battery-percentage true
    as_user gsettings set org.gnome.desktop.input-sources sources "[('xkb', '${XKB_DEFAULT_LAYOUT:-us}')]"
    as_user gsettings set org.gnome.desktop.peripherals.touchpad tap-to-click true
    # Power: the screen blanks after 5 min idle; no suspend (OneOS returns to One UI instead)
    as_user gsettings set org.gnome.desktop.session idle-delay 300
    as_user gsettings set org.gnome.settings-daemon.plugins.power sleep-inactive-ac-type nothing
    as_user gsettings set org.gnome.settings-daemon.plugins.power sleep-inactive-battery-type nothing
    if [ "${ONEOS_LOCKSCREEN:-1}" = 0 ]; then
      as_user gsettings set org.gnome.desktop.screensaver lock-enabled false
    fi
  } > /tmp/gnome-defaults.log 2>&1 && : > "$GS_STAMP"
  [ "$U" != root ] && chown "$UIDN:$UIDN" "$GS_STAMP" 2>/dev/null || true
fi

# Backlight: GNOME keeps the level it finds, and One UI at night leaves it near the bottom (5 of 456 on the
# Tab S9): lift anything below an eighth of the range to a third.
for _bl in /sys/class/backlight/*; do
  [ -f "$_bl/max_brightness" ] && [ -w "$_bl/brightness" ] || continue
  _max=$(cat "$_bl/max_brightness" 2>/dev/null); _cur=$(cat "$_bl/brightness" 2>/dev/null)
  case "$_max$_cur" in ''|*[!0-9]*) continue ;; esac
  [ "$_cur" -lt $((_max / 8)) ] && echo $((_max / 3)) > "$_bl/brightness" 2>/dev/null || true
done

# Qualcomm msm_drm reports its writeback Virtual-1/Virtual-2 connectors as connected; hide them (same shim as KWin)
SHELL_PRELOAD=""
[ -f /tmp/drm_filter_virtual.so ] && SHELL_PRELOAD=/tmp/drm_filter_virtual.so
GNOME_LOG=/tmp/gnome-shell.log
: > "$GNOME_LOG"
[ -e /tmp/x400-debug ] && export MUTTER_DEBUG=kms,input,backend G_MESSAGES_DEBUG=all
# ONEOS_GNOME_UNSAFE=1 (testing only): Mutter's hidden --unsafe-mode, so Shell Eval/Screenshot answer any caller
SHELL_UNSAFE=""; [ "${ONEOS_GNOME_UNSAFE:-0}" = 1 ] && SHELL_UNSAFE=--unsafe-mode
# shellcheck disable=SC2086
# GJS OSK on-screen keyboard. Images built before it was added get it from the stage
# (/tmp/oneos-session/gjsosk.zip) into the user's extensions; ONEOS_GJSOSK=0 turns it off.
_osk=gjsosk@vishram1123.com
if [ "${ONEOS_GJSOSK:-1}" = 1 ]; then
  if [ ! -d "/usr/share/gnome-shell/extensions/$_osk" ] && [ -f /tmp/oneos-session/gjsosk.zip ]; then
    _od="$UH/.local/share/gnome-shell/extensions/$_osk"
    if [ ! -f "$_od/metadata.json" ] || [ /tmp/oneos-session/gjsosk.zip -nt "$_od/metadata.json" ]; then
      rm -rf "$_od" && mkdir -p "$_od" && bsdtar -xf /tmp/oneos-session/gjsosk.zip -C "$_od" && \
        glib-compile-schemas "$_od/schemas" 2>/dev/null && touch "$_od/metadata.json"
      [ "$U" != root ] && chown -R "$UIDN:$UIDN" "$UH/.local" 2>/dev/null || true
    fi
  fi
  if [ -d "/usr/share/gnome-shell/extensions/$_osk" ] || [ -d "$UH/.local/share/gnome-shell/extensions/$_osk" ]; then
    _en=$(as_user gsettings get org.gnome.shell enabled-extensions 2>/dev/null)
    case "$_en" in
      *"$_osk"*) ;;
      "@as []"|"[]"|"") as_user gsettings set org.gnome.shell enabled-extensions "['$_osk']" 2>/dev/null ;;
      *) as_user gsettings set org.gnome.shell enabled-extensions "${_en%]}, '$_osk']" 2>/dev/null ;;
    esac
    echo "x400: GJS OSK on-screen keyboard enabled" >> /tmp/gpu-choice.txt
  fi
fi

# Firefox: with IBus, text typed in the address bar is erased as it is typed (IBus and the bar's
# autocomplete overwrite each other). Start Firefox from the menu with GTK's built-in input method;
# a per-user .desktop override, so the package's own entry is untouched. ONEOS_FIREFOX_IBUS=1 keeps IBus.
for _ff in /usr/share/applications/firefox.desktop /usr/share/applications/org.mozilla.firefox.desktop; do
  [ -f "$_ff" ] || continue
  _ffo="$UH/.local/share/applications/${_ff##*/}"
  if [ "${ONEOS_FIREFOX_IBUS:-0}" = 1 ]; then
    grep -q "^X-OneOS-Override=1" "$_ffo" 2>/dev/null && rm -f "$_ffo"
  else
    mkdir -p "${_ffo%/*}"
    sed -e "s|^Exec=|Exec=env GTK_IM_MODULE=gtk-im-context-simple |" "$_ff" > "$_ffo" && echo "X-OneOS-Override=1" >> "$_ffo"
    [ "$U" != root ] && chown -R "$UIDN:$UIDN" "$UH/.local" 2>/dev/null || true
  fi
done

as_user env ${SHELL_PRELOAD:+LD_PRELOAD=$SHELL_PRELOAD} XDG_SESSION_ID=c1 \
  gnome-shell --wayland --display-server --wayland-display wayland-x400 $SHELL_UNSAFE >> "$GNOME_LOG" 2>&1 &
SHELL_PID=$!
n=0; while [ $n -lt 75 ] && [ ! -S "$XDG_RUNTIME_DIR/wayland-x400" ] && kill -0 "$SHELL_PID" 2>/dev/null; do sleep 0.2; n=$((n + 1)); done
if [ ! -S "$XDG_RUNTIME_DIR/wayland-x400" ]; then
  echo "== gnome-shell did not come up"; tail -n 40 "$GNOME_LOG"
  exit 1
fi
: > /tmp/linux-drm-ready
export WAYLAND_DISPLAY=wayland-x400 QT_QPA_PLATFORM="wayland;xcb" GDK_BACKEND=wayland,x11
export ONEOS_ROTATE=${ONEOS_ROTATE:-${X400_ROTATE:-${DISPLAY_AUTO_ROTATE:-1}}}
export X400_ROTATE=$ONEOS_ROTATE

GNOME_EXPORT_VARS="WAYLAND_DISPLAY QT_QPA_PLATFORM GDK_BACKEND XDG_CURRENT_DESKTOP XDG_SESSION_DESKTOP XDG_SESSION_ID XDG_SEAT VK_DRIVER_FILES MESA_LOADER_DRIVER_OVERRIDE GALLIUM_DRIVER TU_DEBUG MOZ_ENABLE_WAYLAND"
if [ "$SD_USER" = 1 ]; then
  # shellcheck disable=SC2086
  as_user systemctl --user import-environment $GNOME_EXPORT_VARS 2>/dev/null || true
fi
DUAE_SD=""; [ "$SD_USER" = 1 ] && DUAE_SD=--systemd
# shellcheck disable=SC2086
command -v dbus-update-activation-environment >/dev/null && as_user dbus-update-activation-environment $DUAE_SD $GNOME_EXPORT_VARS 2>/dev/null || true

# Output: rotation, scale and refresh through Mutter's D-Bus display config (gdctl, Mutter 48+)
if command -v gdctl >/dev/null 2>&1; then
  sleep 1
  case "$DISP_ROT" in 1) GT=90 ;; 2) GT=180 ;; 3) GT=270 ;; *) GT=normal ;; esac
  GSCALE=${ONEOS_SCALE:-${DISPLAY_SCALE_GNOME:-${DISPLAY_SCALE_PLASMA:-2}}}
  as_user gdctl show > /tmp/gdctl.log 2>&1 || true
  # Mutter names modes WxH@R with three decimals (2560x1600@120.000)
  GMODE="${DISP_W}x${DISP_H}@${DISP_HZ}"; case "$DISP_HZ" in *.*) ;; *) GMODE="$GMODE.000" ;; esac
  as_user gdctl set --logical-monitor --primary --monitor "$DRM_OUT" --mode "$GMODE" \
    --scale "$GSCALE" --transform "$GT" >> /tmp/gdctl.log 2>&1 ||
  as_user gdctl set --logical-monitor --primary --monitor "$DRM_OUT" --scale "$GSCALE" --transform "$GT" >> /tmp/gdctl.log 2>&1 || true
  # Samsung's panel driver switches its refresh only on a real mode change. Mutter already runs the
  # target mode, so the set above changes nothing and the panel stays at the rate One UI left it in
  # (30 Hz on the lock screen: everything stutters while Mutter draws for 120). Go through another
  # mode and back when the panel's rate (/sys/class/lcd/panel/vrr, "120 1") is not the target's.
  _want=${DISP_HZ%%.*}
  _vrr=$(cut -d' ' -f1 /sys/class/lcd/panel/vrr 2>/dev/null)
  if [ -n "$_vrr" ] && [ -n "$_want" ] && [ "$_vrr" != "$_want" ]; then
    _via=60; [ "$_want" = 60 ] && _via=120
    echo "panel at ${_vrr} Hz, want ${_want}: through ${_via} Hz and back" >> /tmp/gdctl.log
    as_user gdctl set --logical-monitor --primary --monitor "$DRM_OUT" --mode "${DISP_W}x${DISP_H}@${_via}.000" \
      --scale "$GSCALE" --transform "$GT" >> /tmp/gdctl.log 2>&1 && sleep 0.5 &&
    as_user gdctl set --logical-monitor --primary --monitor "$DRM_OUT" --mode "$GMODE" \
      --scale "$GSCALE" --transform "$GT" >> /tmp/gdctl.log 2>&1 || true
    echo "panel now: $(cat /sys/class/lcd/panel/vrr 2>/dev/null)" >> /tmp/gdctl.log
  fi
fi

# GNOME Settings Daemon plugins (gnome-session would start these; it needs a full systemd user session here).
# gsd-power is left out: oneos-hwd owns the backlight, auto-brightness and the power key.
GSD_DIR=/usr/lib
for g in gsd-xsettings gsd-a11y-settings gsd-color gsd-datetime gsd-housekeeping gsd-keyboard gsd-media-keys \
         gsd-print-notifications gsd-rfkill gsd-screensaver-proxy gsd-sharing gsd-sound gsd-wwan; do
  [ -x "$GSD_DIR/$g" ] && { as_user "$GSD_DIR/$g" > "/tmp/$g.log" 2>&1 & }
done
[ -x /usr/lib/xdg-desktop-portal-gnome ] && ! pidof xdg-desktop-portal-gnome >/dev/null 2>&1 && { as_user /usr/lib/xdg-desktop-portal-gnome > /tmp/xdp-gnome.log 2>&1 & }

grp sensors
grp shortcuts
grp input

if [ "${RUNSECS:-60}" = 0 ]; then
  while kill -0 "$SHELL_PID" 2>/dev/null; do sleep 5; done
  echo "== gnome-shell ended: the session ends"; tail -n 25 "$GNOME_LOG"
  exit 1
fi
sleep "${RUNSECS:-60}"
exit 0
